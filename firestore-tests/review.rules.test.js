// Review findings for firestore.rules and the Cloud Functions (backend
// review). Each "Regression" test reproduced a defect that has been fixed.
//
//   firebase emulators:exec --project demo-furrydiary \
//     --only auth,firestore,functions,storage "npm --prefix firestore-tests test"

import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {dirname, join} from "node:path";
import {after, before, beforeEach, describe, test} from "node:test";
import {fileURLToPath} from "node:url";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {deleteApp, initializeApp} from "firebase/app";
import {
  connectAuthEmulator, createUserWithEmailAndPassword, getAuth, signOut,
} from "firebase/auth";
import {
  arrayRemove, arrayUnion, connectFirestoreEmulator, deleteDoc, doc, getDoc,
  getFirestore, setDoc, Timestamp, updateDoc,
} from "firebase/firestore";
import {
  connectFunctionsEmulator, getFunctions, httpsCallable,
} from "firebase/functions";
import {
  connectStorageEmulator, getDownloadURL, getStorage, ref, uploadBytes,
} from "firebase/storage";

const rulesPath =
  join(dirname(fileURLToPath(import.meta.url)), "..", "firestore.rules");

// ── Rules only (Firestore emulator) ─────────────────────────────────────────

describe("review: firestore rules", () => {
  let testEnv;

  before(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "furry-diary-review-test",
      firestore: {rules: readFileSync(rulesPath, "utf8")},
    });
  });

  after(async () => {
    if (testEnv) await testEnv.cleanup();
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
  });

  async function seed(path, data) {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), path), data);
    });
  }

  const db = (uid) => testEnv.authenticatedContext(uid).firestore();
  const soon = Timestamp.fromMillis(Date.now() + 24 * 3600 * 1000);

  // Regression (was a bug): tombstone only guards the profile and authLog, not other subcollections
  test("a deleted account's still-valid token cannot write under its " +
      "profile", async () => {
    await seed("deletedUsers/alice", {deletedAt: soon});
    await assertFails(setDoc(doc(db("alice"), "users/alice/notifications/n1"),
        {read: false, createdAt: soon}));
  });

  // Regression (was a bug): tombstone is not checked when creating pets/events
  test("a deleted account's still-valid token cannot create new pets",
      async () => {
        await seed("deletedUsers/alice", {deletedAt: soon});
        await assertFails(setDoc(doc(db("alice"), "pets/ghost"),
            {userId: "alice", ownerIds: ["alice"], invitedIds: [],
              name: "Ghost"}));
      });

  // Regression (was a bug): a former co-owner still in a stale viewerIds may delete pet events
  test("someone who left the pet cannot delete its events", async () => {
    await seed("pets/p1", {userId: "alice", ownerIds: ["alice"], name: "Rex"});
    await seed("events/e1", {userId: "alice", petId: "p1", title: "Vet",
      type: "vet", dateTime: soon, isTemplate: false, isDone: false,
      viewerIds: ["alice", "bob"]}); // bob left; resync not done yet / failed
    await assertFails(deleteDoc(doc(db("bob"), "events/e1")));
  });

  test("weights: NaN, a non-positive value or a missing date are rejected",
      async () => {
        await seed("pets/p1", {userId: "alice", ownerIds: ["alice"],
          name: "Rex"});
        const w = (over) => setDoc(doc(db("alice"), `weights/w${Math.random()}`),
            {petId: "p1", userId: "alice", weight: 4.2, date: soon, ...over});
        await assertSucceeds(w({}));
        await assertFails(w({weight: NaN}));
        await assertFails(w({weight: 0}));
        await assertFails(w({weight: "4"}));
        await assertFails(w({date: null}));
      });

  // Regression (was a bug): no schema validation – one malformed doc breaks co-owners' streams
  test("a co-owner cannot write an event the app cannot parse", async () => {
    await seed("pets/p1",
        {userId: "alice", ownerIds: ["alice", "bob"], name: "Rex"});
    // PetEvent.fromFirestore casts `title as String` and `dateTime as
    // Timestamp`; watchTemplates() would throw for every co-owner.
    await assertFails(setDoc(doc(db("bob"), "events/bad"), {
      userId: "bob", petId: "p1", isTemplate: true, dateTime: "tomorrow",
      viewerIds: ["alice", "bob"]}));
  });
});

// ── End to end (auth, firestore, functions, storage emulators) ──────────────

const PROJECT = process.env.GCLOUD_PROJECT || "demo-furrydiary";
const AUTH_HOST = "127.0.0.1:9099";
const e2e = !!process.env.FIREBASE_AUTH_EMULATOR_HOST &&
  !!process.env.FIREBASE_STORAGE_EMULATOR_HOST && PROJECT.startsWith("demo-");
const BUCKET = `${PROJECT}.appspot.com`;

async function verifyEmail(uid) {
  await fetch(`http://${AUTH_HOST}/identitytoolkit.googleapis.com/v1/projects/` +
      `${PROJECT}/accounts:update`, {
    method: "POST",
    headers: {"Content-Type": "application/json",
      "Authorization": "Bearer owner"},
    body: JSON.stringify({localId: uid, emailVerified: true}),
  });
}

async function client(name, email) {
  const app = initializeApp({projectId: PROJECT, apiKey: "fake-key",
    storageBucket: BUCKET}, `review-${name}`);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${AUTH_HOST}`, {disableWarnings: true});
  const db = getFirestore(app);
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
  const fns = getFunctions(app, "europe-west1");
  connectFunctionsEmulator(fns, "127.0.0.1", 5001);
  const storage = getStorage(app);
  connectStorageEmulator(storage, "127.0.0.1", 9199);
  const {user} = await createUserWithEmailAndPassword(auth, email, "secret123");
  await verifyEmail(user.uid);
  await user.reload();
  await user.getIdToken(true);
  await setDoc(doc(db, "users", user.uid), {email, role: "user"});
  return {app, auth, db, storage, uid: user.uid, email,
    call: (fn, data) => httpsCallable(fns, fn)(data)};
}

const stat = async (path) => (await fetch(
    `http://127.0.0.1:9199/v0/b/${BUCKET}/o/${encodeURIComponent(path)}`,
    {headers: {Authorization: "Bearer owner"}})).status;

/** Polls until the object is gone; false if it survives [ms]. */
async function deletedWithin(path, ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (await stat(path) === 404) return true;
    await new Promise((r) => setTimeout(r, 500));
  }
  return false;
}

describe("review: functions end-to-end", {skip: !e2e &&
    "run with auth, firestore, functions and storage emulators"}, () => {
  const clients = [];
  const tag = Date.now();

  after(async () => {
    for (const c of clients) {
      await signOut(c.auth).catch(() => {});
      await deleteApp(c.app);
    }
  });

  async function photo(c, file) {
    const r = ref(c.storage, `pet_photos/${c.uid}/${file}`);
    await uploadBytes(r, new Uint8Array(64), {contentType: "image/jpeg"});
    return {path: r.fullPath, url: await getDownloadURL(r)};
  }

  async function share(owner, invitee, petId) {
    await owner.call("invitePetCoOwner", {petId, email: invitee.email});
    await updateDoc(doc(invitee.db, "pets", petId), {
      ownerIds: arrayUnion(invitee.uid), invitedIds: arrayRemove(invitee.uid)});
  }

  // Regression (was a bug): deleteAccount deletes photos of pets the user left before
  test("deleting an account keeps the photo of a pet it left earlier",
      async () => {
        const ala = await client("ala1", `ala1-${tag}@x.pl`);
        const bob = await client("bob1", `bob1-${tag}@x.pl`);
        clients.push(ala, bob);
        const p = await photo(ala, "rex.jpg");
        await setDoc(doc(ala.db, "pets", `rex-${tag}`), {userId: ala.uid,
          ownerIds: [ala.uid], invitedIds: [], name: "Rex", photoUrl: p.url});
        await share(ala, bob, `rex-${tag}`);
        // ala leaves; Rex (and its photo) stays with bob
        await updateDoc(doc(ala.db, "pets", `rex-${tag}`),
            {ownerIds: arrayRemove(ala.uid)});
        await ala.call("deleteAccount");
        assert.equal(await stat(p.path), 200, "bob's Rex lost its photo");
      });

  // Regression (was a bug): a co-owner can make onPetPhotoChanged delete another owner's file
  test("a co-owner cannot get another owner's private photo deleted",
      async () => {
        const ala = await client("ala2", `ala2-${tag}@x.pl`);
        const bob = await client("bob2", `bob2-${tag}@x.pl`);
        clients.push(ala, bob);
        // ala's private pet with its photo (bob learnt the URL earlier, e.g.
        // while it was shared with him)
        const p = await photo(ala, "private.jpg");
        await setDoc(doc(ala.db, "pets", `priv-${tag}`), {userId: ala.uid,
          ownerIds: [ala.uid], invitedIds: [], name: "Mia", photoUrl: p.url});
        // a pet ala and bob share
        await setDoc(doc(ala.db, "pets", `shared-${tag}`), {userId: ala.uid,
          ownerIds: [ala.uid], invitedIds: [], name: "Rex"});
        await share(ala, bob, `shared-${tag}`);
        // bob points the shared pet at ala's file with a different token,
        // then removes it – the "still used" check compares whole URLs
        const crafted = p.url.replace(/token=[^&]+/, "token=forged");
        await updateDoc(doc(bob.db, "pets", `shared-${tag}`),
            {photoUrl: crafted});
        await updateDoc(doc(bob.db, "pets", `shared-${tag}`), {photoUrl: null});
        assert.equal(await deletedWithin(p.path, 30000), false,
            "ala's private pet photo was deleted by bob's edit");
      });
});

describe("review: admin deletes a user", {skip: !e2e &&
    "run with auth, firestore, functions and storage emulators"}, () => {
  const clients = [];
  const tag = Date.now();

  after(async () => {
    for (const c of clients) {
      await signOut(c.auth).catch(() => {});
      await deleteApp(c.app);
    }
  });

  /** Grants the admin role (rules forbid it client side). */
  async function makeAdmin(uid) {
    const res = await fetch("http://127.0.0.1:8080/v1/projects/" +
        `${PROJECT}/databases/(default)/documents/users/${uid}` +
        "?updateMask.fieldPaths=role", {
      method: "PATCH",
      headers: {"Content-Type": "application/json",
        "Authorization": "Bearer owner"},
      body: JSON.stringify({fields: {role: {stringValue: "admin"}}}),
    });
    assert.equal(res.status, 200);
  }

  test("an admin deletes a user with their auth log and pets", async () => {
    const admin = await client("adm", `adm-${tag}@x.pl`);
    const ala = await client("ala3", `ala3-${tag}@x.pl`);
    clients.push(admin, ala);
    await makeAdmin(admin.uid);
    await setDoc(doc(ala.db, "users", ala.uid, "authLog", "l1"),
        {at: Timestamp.now()});
    await setDoc(doc(ala.db, "pets", `own-${tag}`), {userId: ala.uid,
      ownerIds: [ala.uid], invitedIds: [], name: "Rex"});

    await admin.call("adminDeleteUser", {uid: ala.uid});

    const exists = async (path) => (await fetch(
        "http://127.0.0.1:8080/v1/projects/" +
        `${PROJECT}/databases/(default)/documents/${path}`,
        {headers: {Authorization: "Bearer owner"}})).status === 200;
    assert.equal(await exists(`users/${ala.uid}`), false);
    assert.equal(await exists(`users/${ala.uid}/authLog/l1`), false);
    assert.equal(await exists(`pets/own-${tag}`), false);
    const user = await fetch(`http://${AUTH_HOST}/identitytoolkit.googleapis` +
        `.com/v1/projects/${PROJECT}/accounts:lookup`, {
      method: "POST",
      headers: {"Content-Type": "application/json",
        "Authorization": "Bearer owner"},
      body: JSON.stringify({localId: [ala.uid]}),
    });
    assert.equal((await user.json()).users, undefined, "auth user remains");
  });

  test("a non-admin cannot delete another user", async () => {
    const bob = await client("bob3", `bob3-${tag}@x.pl`);
    const eve = await client("eve3", `eve3-${tag}@x.pl`);
    clients.push(bob, eve);
    await assert.rejects(eve.call("adminDeleteUser", {uid: bob.uid}),
        {code: "functions/permission-denied"});
  });
});
