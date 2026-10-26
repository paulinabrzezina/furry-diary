// End-to-end account deletion against the local emulators (real
// functions/index.js `deleteAccount`, firestore.rules, storage):
// alice owns a pet alone, shares another with bob, is invited to carol's pet,
// has a personal event and photos – then deletes her account.
//
//   firebase emulators:exec --project demo-furrydiary \
//     --only auth,firestore,functions,storage "npm --prefix firestore-tests test"

import assert from "node:assert/strict";
import {after, before, describe, test} from "node:test";
import {deleteApp, initializeApp} from "firebase/app";
import {
  connectAuthEmulator, createUserWithEmailAndPassword, getAuth,
  signInWithEmailAndPassword, signOut,
} from "firebase/auth";
import {
  arrayRemove, arrayUnion, collection, connectFirestoreEmulator, doc, getDoc,
  getDocs, getFirestore, query, setDoc, Timestamp, updateDoc, where,
} from "firebase/firestore";
import {
  connectFunctionsEmulator, getFunctions, httpsCallable,
} from "firebase/functions";
import {
  connectStorageEmulator, getDownloadURL, getStorage, ref, uploadBytes,
} from "firebase/storage";

const PROJECT = process.env.GCLOUD_PROJECT || "demo-furrydiary";
const AUTH_HOST = "127.0.0.1:9099";
const enabled = !!process.env.FIREBASE_AUTH_EMULATOR_HOST &&
  !!process.env.FIREBASE_STORAGE_EMULATOR_HOST &&
  PROJECT.startsWith("demo-");

async function verifyEmail(uid) {
  await fetch(`http://${AUTH_HOST}/identitytoolkit.googleapis.com/v1/projects/` +
      `${PROJECT}/accounts:update`, {
    method: "POST",
    headers: {"Content-Type": "application/json",
      "Authorization": "Bearer owner"},
    body: JSON.stringify({localId: uid, emailVerified: true}),
  });
}

/** Whether a document exists, read past the rules (emulator admin REST). */
async function exists(path) {
  const res = await fetch(`http://127.0.0.1:8080/v1/projects/${PROJECT}` +
      `/databases/(default)/documents/${path}`,
  {headers: {Authorization: "Bearer owner"}});
  return res.status === 200;
}

async function client(name, email) {
  const app = initializeApp({projectId: PROJECT, apiKey: "fake-key",
    storageBucket: `${PROJECT}.appspot.com`}, `del-${name}`);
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
  return {app, auth, db, fns, storage, uid: user.uid, email,
    call: (fn, data) => httpsCallable(fns, fn)(data)};
}

describe("account deletion end-to-end (emulators)", {skip: !enabled &&
    "run with auth, firestore, functions and storage emulators"}, () => {
  let alice; let bob; let carol;
  let soloPhotoPath; let sharedPhotoPath;
  const soon = Timestamp.fromMillis(Date.now() + 3 * 24 * 3600 * 1000);

  const pet = (c, id, extra = {}) => setDoc(doc(c.db, "pets", id), {
    userId: c.uid, ownerIds: [c.uid], invitedIds: [], name: id,
    species: "dog", ...extra});
  const event = (c, id, petId, viewerIds) => setDoc(doc(c.db, "events", id), {
    userId: c.uid, petId, title: id, type: "vet", dateTime: soon,
    isTemplate: false, isDone: false, viewerIds});
  async function photo(c, file) {
    const r = ref(c.storage, `pet_photos/${c.uid}/${file}`);
    await uploadBytes(r, new Uint8Array(64), {contentType: "image/jpeg"});
    return {path: r.fullPath, url: await getDownloadURL(r)};
  }

  before(async () => {
    const tag = Date.now();
    alice = await client("alice", `alice${tag}@x.pl`);
    bob = await client("bob", `bob${tag}@x.pl`);
    carol = await client("carol", `carol${tag}@x.pl`);

    const solo = await photo(alice, "solo.jpg");
    const shared = await photo(alice, "shared.jpg");
    soloPhotoPath = solo.path;
    sharedPhotoPath = shared.path;

    // alice alone
    await pet(alice, "solo", {photoUrl: solo.url});
    await event(alice, "solo-ev", "solo", [alice.uid]);
    await setDoc(doc(alice.db, "weights", "solo-w"),
        {petId: "solo", userId: alice.uid, weight: 4, date: soon});
    await event(alice, "personal", null, [alice.uid]);
    await setDoc(doc(alice.db, "users", alice.uid, "authLog", "l1"),
        {event: "login"});

    // shared with bob (invite → accept, as the app does)
    await pet(alice, "shared", {photoUrl: shared.url});
    await alice.call("invitePetCoOwner", {petId: "shared", email: bob.email});
    await updateDoc(doc(bob.db, "pets", "shared"),
        {ownerIds: arrayUnion(bob.uid), invitedIds: arrayRemove(bob.uid)});
    await event(alice, "shared-ev", "shared", [alice.uid, bob.uid]);

    // carol invites alice
    await pet(carol, "carols");
    await carol.call("invitePetCoOwner", {petId: "carols", email: alice.email});

    const r = await alice.call("deleteAccount");
    assert.deepEqual(r.data, {ok: true});
  });

  after(async () => {
    for (const c of [alice, bob, carol]) {
      if (!c) continue;
      await signOut(c.auth).catch(() => {});
      await deleteApp(c.app);
    }
  });

  test("the account can no longer sign in", async () => {
    await assert.rejects(
        signInWithEmailAndPassword(alice.auth, alice.email, "secret123"),
        (e) => /user-not-found|invalid-credential/.test(e.code));
  });

  test("profile, auth log and personal event are gone", async () => {
    assert.equal(await exists(`users/${alice.uid}`), false);
    assert.equal(await exists(`users/${alice.uid}/authLog/l1`), false);
    assert.equal(await exists("events/personal"), false);
  });

  test("the sole-owned pet is deleted with its events and weights",
      async () => {
        assert.equal(await exists("pets/solo"), false);
        assert.equal(await exists("events/solo-ev"), false);
        assert.equal(await exists("weights/solo-w"), false);
      });

  test("the shared pet stays with bob, with all its events", async () => {
    const shared = (await getDoc(doc(bob.db, "pets", "shared"))).data();
    assert.deepEqual(shared.ownerIds, [bob.uid]);
    const evs = await getDocs(query(collection(bob.db, "events"),
        where("petId", "==", "shared")));
    assert.deepEqual(evs.docs.map((d) => d.id), ["shared-ev"]);
    // bob can still complete it (alice's uid lingering in viewerIds or as the
    // author must not block him)
    await updateDoc(doc(bob.db, "events", "shared-ev"), {isDone: true});
  });

  test("the still-open session cannot recreate the profile", async () => {
    // alice's app still holds a valid ID token for a while after deletion
    await assert.rejects(setDoc(doc(alice.db, "users", alice.uid),
        {email: alice.email, role: "user"}));
    assert.equal(await exists(`users/${alice.uid}`), false);
  });

  test("invitations alice sent no longer carry her e-mail", async () => {
    const shared = (await getDoc(doc(bob.db, "pets", "shared"))).data();
    assert.equal((shared.inviters || {})[bob.uid], undefined);
  });

  test("the pending invite to carol's pet is withdrawn", async () => {
    const carols = (await getDoc(doc(carol.db, "pets", "carols"))).data();
    assert.deepEqual(carols.invitedIds, []);
    assert.equal((carols.inviters || {})[alice.uid], undefined);
  });

  test("only photos no remaining pet uses are deleted", async () => {
    const bucket = `${PROJECT}.appspot.com`;
    const stat = async (path) => (await fetch(
        `http://127.0.0.1:9199/v0/b/${bucket}/o/${encodeURIComponent(path)}`,
        {headers: {Authorization: "Bearer owner"}})).status;
    assert.equal(await stat(soloPhotoPath), 404);
    assert.equal(await stat(sharedPhotoPath), 200);
  });
});
