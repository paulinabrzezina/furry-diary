// End-to-end pet-sharing scenario against the local emulators – real
// firestore.rules AND the real Cloud Functions code (functions/index.js):
// invite by e-mail (callable) → accept → server-side viewerIds sync →
// both co-owners see the pet and ALL its events (single, fixed series,
// after-done) and can work on them → leave. Plus the abuse cases.
//
// Writes mirror what the Flutter repositories write. Run from the repo root:
//   firebase emulators:exec --project demo-furrydiary \
//     --only auth,firestore,functions "npm --prefix firestore-tests test"
// (`demo-` project: nothing ever touches the real Firebase project.)

import assert from "node:assert/strict";
import {after, before, describe, test} from "node:test";
import {deleteApp, initializeApp} from "firebase/app";
import {
  connectAuthEmulator, createUserWithEmailAndPassword, getAuth, signOut,
} from "firebase/auth";
import {
  arrayRemove, arrayUnion, collection, connectFirestoreEmulator, doc, getDoc,
  getDocs, getFirestore, query, setDoc, Timestamp, updateDoc, where,
  writeBatch,
} from "firebase/firestore";
import {
  connectFunctionsEmulator, getFunctions, httpsCallable,
} from "firebase/functions";

const PROJECT = process.env.GCLOUD_PROJECT || "demo-furrydiary";
const AUTH_HOST = "127.0.0.1:9099";
const enabled = !!process.env.FIREBASE_AUTH_EMULATOR_HOST &&
  !!process.env.FIREBASE_EMULATOR_HUB && PROJECT.startsWith("demo-");

/** Marks an Auth-emulator account as e-mail-verified (admin REST endpoint). */
async function verifyEmail(uid) {
  const res = await fetch(`http://${AUTH_HOST}/identitytoolkit.googleapis.com` +
      `/v1/projects/${PROJECT}/accounts:update`, {
    method: "POST",
    headers: {"Content-Type": "application/json",
      "Authorization": "Bearer owner"},
    body: JSON.stringify({localId: uid, emailVerified: true}),
  });
  assert.equal(res.status, 200, await res.text());
}

/** Deletes a document bypassing the rules (emulator REST, owner token). */
async function adminDelete(path) {
  const res = await fetch("http://127.0.0.1:8080/v1/projects/" +
      `${PROJECT}/databases/(default)/documents/${path}`, {
    method: "DELETE",
    headers: {"Authorization": "Bearer owner"},
  });
  assert.equal(res.status, 200, await res.text());
}

/** A signed-in client: its own app instance, like a separate phone. */
async function client(name, email, {verified = true} = {}) {
  const app = initializeApp({projectId: PROJECT, apiKey: "fake-key"}, name);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${AUTH_HOST}`, {disableWarnings: true});
  const db = getFirestore(app);
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
  const fns = getFunctions(app, "europe-west1");
  connectFunctionsEmulator(fns, "127.0.0.1", 5001);
  const cred = await createUserWithEmailAndPassword(auth, email, "secret123");
  const uid = cred.user.uid;
  if (verified) {
    await verifyEmail(uid);
    await cred.user.reload();
    await cred.user.getIdToken(true);
  }
  // UserRepository.createProfile
  await setDoc(doc(db, "users", uid), {email, role: "user"});
  return {app, auth, db, uid, email,
    invite: (petId, mail) =>
      httpsCallable(fns, "invitePetCoOwner")({petId, email: mail}),
    refreshOwnerEmails: (petId) =>
      httpsCallable(fns, "refreshPetOwnerEmails")({petId})};
}

/**
 * Polls until [check] returns truthy (server triggers are asynchronous).
 * Generous timeout: the emulator delivers triggers with a delay that grows
 * with the backlog left by earlier test files (12+ s seen for one trigger).
 */
async function eventually(check, what, timeoutMs = 45000) {
  const end = Date.now() + timeoutMs;
  let last;
  while (Date.now() < end) {
    try {
      last = await check();
      if (last) return last;
    } catch (e) {
      last = e;
    }
    await new Promise((r) => setTimeout(r, 300));
  }
  assert.fail(`timed out waiting for: ${what} (last: ${last})`);
}

const myPets = (c) => getDocs(
    query(collection(c.db, "pets"), where("ownerIds", "array-contains", c.uid)));
const myEvents = (c) => getDocs(query(collection(c.db, "events"),
    where("viewerIds", "array-contains", c.uid)));
const petEvents = (c, petId) => getDocs(
    query(collection(c.db, "events"), where("petId", "==", petId)));

async function denied(promise) {
  await assert.rejects(promise, (e) =>
    /permission|PERMISSION_DENIED|insufficient/i.test(`${e.code} ${e.message}`));
}

describe("pet sharing end-to-end (emulators)", {skip: !enabled &&
    "run under `firebase emulators:exec --only auth,firestore,functions`"},
() => {
  let alice; let bob; let mallory; let unverified;
  const petId = "pet-rex";
  const day = 24 * 3600 * 1000;
  const inAWeek = Timestamp.fromMillis(Date.now() + 7 * day);

  before(async () => {
    const tag = Date.now();
    alice = await client("alice", `alice${tag}@x.pl`);
    bob = await client("bob", `bob${tag}@x.pl`);
    mallory = await client("mallory", `mallory${tag}@x.pl`);
    unverified =
      await client("unverified", `unv${tag}@x.pl`, {verified: false});

    // PetRepository.addPet
    await setDoc(doc(alice.db, "pets", petId), {
      userId: alice.uid, ownerIds: [alice.uid], invitedIds: [],
      name: "Rex", species: "dog",
    });
    // EventRepository.addEvent – one of each type, created before sharing
    const base = {userId: alice.uid, petId, type: "vet", isDone: false,
      viewerIds: [alice.uid], reminderMinutes: 30,
      recurrenceExceptions: [], recurrenceCompletions: []};
    await setDoc(doc(alice.db, "events", "single"), {...base,
      title: "Vet visit", dateTime: inAWeek, isTemplate: false});
    await setDoc(doc(alice.db, "events", "fixed"), {...base,
      title: "Pill", dateTime: Timestamp.fromMillis(Date.now() - 3 * day),
      isTemplate: true,
      recurrence: {type: "fixed", interval: 1, unit: "days", endDate: null}});
    await setDoc(doc(alice.db, "events", "afterDone"), {...base,
      title: "Flea drops", dateTime: inAWeek, isTemplate: false,
      recurrence: {type: "afterDone", interval: 1, unit: "months",
        endDate: null}});
  });

  after(async () => {
    for (const c of [alice, bob, mallory, unverified]) {
      if (!c) continue;
      await signOut(c.auth).catch(() => {});
      await deleteApp(c.app);
    }
  });

  test("before the invite bob sees nothing", async () => {
    assert.equal((await myPets(bob)).size, 0);
    await denied(getDoc(doc(bob.db, "pets", petId)));
    await denied(petEvents(bob, petId));
  });

  test("a stranger cannot invite to someone else's pet", async () => {
    await assert.rejects(mallory.invite(petId, bob.email),
        (e) => e.code === "functions/permission-denied");
  });

  test("profile e-mail spoofing does not hijack the invite", async () => {
    // mallory sets her profile e-mail to bob's address (client-writable)
    await updateDoc(doc(mallory.db, "users", mallory.uid),
        {email: bob.email});
    await alice.invite(petId, bob.email);
    const pet = (await getDoc(doc(alice.db, "pets", petId))).data();
    assert.deepEqual(pet.invitedIds, [bob.uid]);
    assert.ok(!pet.invitedIds.includes(mallory.uid));
    // the invitee is told who invited them
    assert.equal(pet.inviters[bob.uid], alice.email);
  });

  test("unknown and unverified e-mails: same response, no invite", async () => {
    const r1 = await alice.invite(petId, "nobody@nowhere.pl");
    const r2 = await alice.invite(petId, unverified.email);
    assert.deepEqual(r1.data, {ok: true});
    assert.deepEqual(r2.data, {ok: true});
    const pet = (await getDoc(doc(alice.db, "pets", petId))).data();
    assert.deepEqual(pet.invitedIds, [bob.uid]);
  });

  test("an unverified account cannot send invites", async () => {
    // Its (unproven) e-mail would be shown to the invitee as the inviter.
    await setDoc(doc(unverified.db, "pets", `${petId}-unv`), {
      userId: unverified.uid, ownerIds: [unverified.uid], invitedIds: [],
      name: "Fake", species: "dog",
    });
    await assert.rejects(unverified.invite(`${petId}-unv`, bob.email),
        (e) => e.code === "functions/failed-precondition");
  });

  test("re-inviting does not duplicate", async () => {
    await alice.invite(petId, bob.email.toUpperCase());
    const pet = (await getDoc(doc(alice.db, "pets", petId))).data();
    assert.deepEqual(pet.invitedIds, [bob.uid]);
  });

  test("invitee sees the pending invite, but not the pet's events yet",
      async () => {
        const pending = await getDocs(query(collection(bob.db, "pets"),
            where("invitedIds", "array-contains", bob.uid)));
        assert.deepEqual(pending.docs.map((d) => d.id), [petId]);
        assert.equal((await myPets(bob)).size, 0);
        await denied(petEvents(bob, petId));
      });

  test("accept → bob sees the pet and ALL its events (server sync)",
      async () => {
        // PetRepository.acceptInvite (the pet update; the client-side
        // viewerIds update is skipped here on purpose to prove that the
        // onPetOwnersChanged function alone makes the events visible)
        await updateDoc(doc(bob.db, "pets", petId), {
          ownerIds: arrayUnion(bob.uid), invitedIds: arrayRemove(bob.uid)});

        assert.deepEqual((await myPets(bob)).docs.map((d) => d.id), [petId]);
        // Via the pet doc the events are readable immediately …
        assert.equal((await petEvents(bob, petId)).size, 3);
        // … and the home/calendar query (viewerIds) once the trigger ran.
        const ids = await eventually(async () => {
          const s = await myEvents(bob);
          return s.size === 3 ? s.docs.map((d) => d.id).sort() : null;
        }, "viewerIds synced by onPetOwnersChanged");
        assert.deepEqual(ids, ["afterDone", "fixed", "single"]);
        // Templates query used by the app
        const templates = await getDocs(query(collection(bob.db, "events"),
            where("viewerIds", "array-contains", bob.uid),
            where("isTemplate", "==", true)));
        assert.deepEqual(templates.docs.map((d) => d.id), ["fixed"]);
      });

  test("inviting an existing co-owner again sends no invite", async () => {
    const r = await alice.invite(petId, bob.email);
    // Same answer as a real invite – doesn't reveal that bob has the pet.
    assert.deepEqual(r.data, {ok: true});
    const pet = (await getDoc(doc(alice.db, "pets", petId))).data();
    assert.deepEqual(pet.invitedIds, []);
  });

  test("co-owner's new event is visible to the other owner", async () => {
    const pet = (await getDoc(doc(bob.db, "pets", petId))).data();
    await setDoc(doc(bob.db, "events", "byBob"), {
      userId: bob.uid, petId, title: "Walk", type: "other",
      dateTime: inAWeek, isTemplate: false, isDone: false,
      viewerIds: pet.ownerIds, // EventRepository._viewerIdsFor
    });
    assert.ok((await myEvents(alice)).docs.some((d) => d.id === "byBob"));
  });

  test("both owners can complete/edit each other's events", async () => {
    // single: markAsDone (transaction update)
    await updateDoc(doc(bob.db, "events", "single"),
        {isDone: true, doneAt: Timestamp.now()});
    // fixed: complete a virtual occurrence on the template
    await updateDoc(doc(bob.db, "events", "fixed"),
        {recurrenceCompletions: arrayUnion("2026-01-01")});
    // afterDone: mark done + create the next occurrence (as markAsDone does)
    await updateDoc(doc(alice.db, "events", "afterDone"),
        {isDone: true, doneAt: Timestamp.now()});
    const pet = (await getDoc(doc(alice.db, "pets", petId))).data();
    await setDoc(doc(alice.db, "events", "afterDone-2"), {
      userId: alice.uid, petId, title: "Flea drops", type: "vet",
      dateTime: Timestamp.fromMillis(Date.now() + 30 * day),
      isTemplate: false, isDone: false, viewerIds: pet.ownerIds,
      recurrence: {type: "afterDone", interval: 1, unit: "months",
        endDate: null}});
    // alice edits bob's event (full update with recomputed viewerIds)
    await updateDoc(doc(alice.db, "events", "byBob"),
        {title: "Long walk", viewerIds: pet.ownerIds});

    const bobSees = (await myEvents(bob)).docs.map((d) => d.id).sort();
    assert.deepEqual(bobSees,
        ["afterDone", "afterDone-2", "byBob", "fixed", "single"]);
    const fixed = (await getDoc(doc(alice.db, "events", "fixed"))).data();
    assert.deepEqual(fixed.recurrenceCompletions, ["2026-01-01"]);
  });

  test("the server names the owners (pets/{id}/private/owners)",
      async () => {
        await eventually(async () => {
          const owners = await getDoc(
              doc(bob.db, "pets", petId, "private", "owners"));
          const emails = owners.exists() ? owners.data().emails : {};
          return emails[alice.uid] === alice.email &&
            emails[bob.uid] === bob.email;
        }, "e-mails of both owners");
      });

  test("an owner can have the e-mails re-read, a stranger can't",
      async () => {
        // A pet shared before the e-mails existed: the app asks for them.
        await adminDelete(`pets/${petId}/private/owners`);
        await bob.refreshOwnerEmails(petId);
        const owners =
          await getDoc(doc(bob.db, "pets", petId, "private", "owners"));
        assert.equal(owners.data().emails[alice.uid], alice.email);
        await assert.rejects(mallory.refreshOwnerEmails(petId),
            (e) => e.code === "functions/permission-denied");
      });

  test("an event can be assigned to a co-owner", async () => {
    // EventRepository.updateEvent with a new responsible person
    await updateDoc(doc(alice.db, "events", "afterDone-2"),
        {assigneeId: bob.uid, assignedBy: alice.uid});
    const ev = (await getDoc(doc(bob.db, "events", "afterDone-2"))).data();
    assert.equal(ev.assigneeId, bob.uid);
    await denied(updateDoc(doc(alice.db, "events", "afterDone-2"),
        {assigneeId: mallory.uid, assignedBy: alice.uid}));
  });

  test("co-owner sees and adds weights", async () => {
    await setDoc(doc(bob.db, "weights", "w1"),
        {petId, userId: bob.uid, weight: 12.5, date: Timestamp.now()});
    const w = await getDocs(query(collection(alice.db, "weights"),
        where("petId", "==", petId)));
    assert.equal(w.size, 1);
  });

  test("a stranger still sees nothing and cannot write", async () => {
    await denied(getDoc(doc(mallory.db, "pets", petId)));
    await denied(petEvents(mallory, petId));
    assert.equal((await myEvents(mallory)).size, 0);
    await denied(updateDoc(doc(mallory.db, "events", "single"),
        {title: "hacked"}));
    await denied(setDoc(doc(mallory.db, "events", "evil"), {
      userId: mallory.uid, petId, title: "x", type: "other",
      dateTime: inAWeek, isTemplate: false,
      viewerIds: [mallory.uid, alice.uid]}));
    // cannot add herself as an owner
    await denied(updateDoc(doc(mallory.db, "pets", petId),
        {ownerIds: arrayUnion(mallory.uid)}));
  });

  test("leave → bob loses access, alice keeps everything", async () => {
    // PetRepository.leavePet: viewerIds first, then ownerIds
    const evs = await petEvents(bob, petId);
    const batch = writeBatch(bob.db);
    evs.docs.forEach((d) =>
      batch.update(d.ref, {viewerIds: arrayRemove(bob.uid)}));
    await batch.commit();
    await updateDoc(doc(bob.db, "pets", petId),
        {ownerIds: arrayRemove(bob.uid)});

    assert.equal((await myPets(bob)).size, 0);
    assert.equal((await myEvents(bob)).size, 0);
    await denied(petEvents(bob, petId));
    assert.equal((await myEvents(alice)).size, 5);
    // bob's own event stays with the pet and editable by alice
    await updateDoc(doc(alice.db, "events", "byBob"), {isDone: true});
  });

  test("after leaving, bob's assignments go back to everyone", async () => {
    await eventually(async () => {
      const ev = (await getDoc(doc(alice.db, "events", "afterDone-2"))).data();
      return ev.assigneeId === null;
    }, "assigneeId cleared");
    // no longer shared – the owners' e-mails are removed
    await eventually(async () => !(await getDoc(
        doc(alice.db, "pets", petId, "private", "owners"))).exists(),
    "owners' e-mails removed");
  });
});
