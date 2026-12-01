// Rules for /clinics – the vet clinic database: every signed-in user reads
// (suggestions, address and phone on a visit), only an admin writes.
//
//   firebase emulators:exec --only firestore "npm --prefix firestore-tests test"

import {readFileSync} from "node:fs";
import {dirname, join} from "node:path";
import {after, before, beforeEach, describe, test} from "node:test";
import {fileURLToPath} from "node:url";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {deleteDoc, doc, getDoc, setDoc, updateDoc} from "firebase/firestore";

const rulesPath =
  join(dirname(fileURLToPath(import.meta.url)), "..", "firestore.rules");

describe("rules /clinics", () => {
  let testEnv;

  before(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "furry-diary-clinics-test",
      firestore: {rules: readFileSync(rulesPath, "utf8")},
    });
  });

  after(async () => {
    if (testEnv) await testEnv.cleanup();
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, "users/admin"), {role: "admin"});
      await setDoc(doc(db, "users/alice"), {role: "user"});
      await setDoc(doc(db, "clinics/c1"), {name: "Vetka"});
    });
  });

  const db = (uid) => testEnv.authenticatedContext(uid).firestore();
  const clinic = {
    name: "Vetka", street: "ul. Zwycięstwa 10", postalCode: "44-100",
    city: "Gliwice", phone: "600 100 200",
  };

  test("a signed-in user reads, a signed-out one doesn't", async () => {
    await assertSucceeds(getDoc(doc(db("alice"), "clinics/c1")));
    await assertFails(
        getDoc(doc(testEnv.unauthenticatedContext().firestore(), "clinics/c1")));
  });

  test("only an admin adds, edits and deletes", async () => {
    await assertFails(setDoc(doc(db("alice"), "clinics/c2"), clinic));
    await assertFails(updateDoc(doc(db("alice"), "clinics/c1"), {city: "X"}));
    await assertFails(deleteDoc(doc(db("alice"), "clinics/c1")));

    await assertSucceeds(setDoc(doc(db("admin"), "clinics/c2"), clinic));
    await assertSucceeds(
        updateDoc(doc(db("admin"), "clinics/c1"), {phone: null}));
    await assertSucceeds(deleteDoc(doc(db("admin"), "clinics/c1")));
  });

  test("the fields the app reads must be text", async () => {
    await assertFails(setDoc(doc(db("admin"), "clinics/c2"), {name: 5}));
    await assertFails(
        setDoc(doc(db("admin"), "clinics/c2"), {name: "x".repeat(101)}));
    await assertSucceeds(
        setDoc(doc(db("admin"), "clinics/c3"), {name: "x".repeat(100)}));
    for (const field of ["street", "postalCode", "city", "phone"]) {
      await assertFails(
          setDoc(doc(db("admin"), "clinics/c2"), {...clinic, [field]: 44100}));
    }
  });
});
