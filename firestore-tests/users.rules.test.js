// Testy reguł bezpieczeństwa dla kolekcji /users – w szczególności ochrony
// pola `role` przed eskalacją uprawnień do admina (finding #1 z przeglądu).
//
// Uruchamianie (z katalogu repo): wymaga emulatora Firestore (Java).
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
import {doc, getDoc, setDoc, updateDoc} from "firebase/firestore";

// Ścieżka liczona względem pliku testu – niezależna od katalogu roboczego.
const rulesPath =
  join(dirname(fileURLToPath(import.meta.url)), "..", "firestore.rules");

describe("reguły /users – ochrona pola role", () => {
  let testEnv;

  before(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "furry-diary-rules-test",
      firestore: {rules: readFileSync(rulesPath, "utf8")},
    });
  });

  after(async () => {
    if (testEnv) await testEnv.cleanup();
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
  });

  /// Zapis dokumentu z pominięciem reguł – do przygotowania stanu początkowego.
  async function seed(path, data) {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), path), data);
    });
  }

  const db = (uid) => testEnv.authenticatedContext(uid).firestore();

  test("właściciel może utworzyć profil z rolą 'user'", async () => {
    await assertSucceeds(
      setDoc(doc(db("alice"), "users/alice"), {email: "a@x.pl", role: "user"}),
    );
  });

  test("właściciel NIE może utworzyć profilu z rolą 'admin' (eskalacja)",
      async () => {
        await assertFails(
          setDoc(doc(db("mallory"), "users/mallory"),
              {email: "m@x.pl", role: "admin"}),
        );
      });

  test("właściciel może aktualizować własny profil bez zmiany roli (fcmTokens)",
      async () => {
        await seed("users/alice", {email: "a@x.pl", role: "user"});
        await assertSucceeds(
          setDoc(doc(db("alice"), "users/alice"), {fcmTokens: ["t1"]},
              {merge: true}),
        );
      });

  test("właściciel NIE może podnieść sobie roli do 'admin'", async () => {
    await seed("users/alice", {email: "a@x.pl", role: "user"});
    await assertFails(
      updateDoc(doc(db("alice"), "users/alice"), {role: "admin"}),
    );
  });

  test("zwykły użytkownik nie czyta cudzego profilu", async () => {
    await seed("users/bob", {email: "b@x.pl", role: "user"});
    await assertFails(getDoc(doc(db("alice"), "users/bob")));
  });

  test("admin czyta cudzy profil", async () => {
    await seed("users/admin", {email: "ad@x.pl", role: "admin"});
    await seed("users/bob", {email: "b@x.pl", role: "user"});
    await assertSucceeds(getDoc(doc(db("admin"), "users/bob")));
  });

  test("admin może zmienić rolę innego użytkownika", async () => {
    await seed("users/admin", {email: "ad@x.pl", role: "admin"});
    await seed("users/bob", {email: "b@x.pl", role: "user"});
    await assertSucceeds(
      updateDoc(doc(db("admin"), "users/bob"), {role: "admin"}),
    );
  });

  test("admin NIE może zmienić innego pola niż role", async () => {
    await seed("users/admin", {email: "ad@x.pl", role: "admin"});
    await seed("users/bob", {email: "b@x.pl", role: "user"});
    await assertFails(
      updateDoc(doc(db("admin"), "users/bob"), {email: "hacked@x.pl"}),
    );
  });
});
