// Storage security rules: pet photos (owner-only, images ≤ 5 MB).
//   firebase emulators:exec --project demo-furrydiary \
//     --only auth,firestore,functions,storage "npm --prefix firestore-tests test"

import {readFileSync} from "node:fs";
import {dirname, join} from "node:path";
import {after, before, describe, test} from "node:test";
import {fileURLToPath} from "node:url";
import {
  assertFails, assertSucceeds, initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {ref, uploadBytes} from "firebase/storage";

const rulesPath =
  join(dirname(fileURLToPath(import.meta.url)), "..", "storage.rules");
const enabled = !!process.env.FIREBASE_STORAGE_EMULATOR_HOST;

describe("storage rules – pet photos", {skip: !enabled &&
    "run with the storage emulator"}, () => {
  let testEnv;

  before(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "demo-furrydiary-storage",
      storage: {rules: readFileSync(rulesPath, "utf8")},
    });
  });

  after(async () => {
    if (testEnv) await testEnv.cleanup();
  });

  const storage = (uid) => testEnv.authenticatedContext(uid).storage();
  const jpeg = (bytes) => new Uint8Array(bytes);

  test("owner uploads a small image to their own folder", async () => {
    await assertSucceeds(uploadBytes(
        ref(storage("alice"), "pet_photos/alice/a.jpg"), jpeg(1024),
        {contentType: "image/jpeg"}));
  });

  test("cannot upload into someone else's folder", async () => {
    await assertFails(uploadBytes(
        ref(storage("mallory"), "pet_photos/alice/x.jpg"), jpeg(1024),
        {contentType: "image/jpeg"}));
  });

  test("rejects non-images and files over 5 MB", async () => {
    await assertFails(uploadBytes(
        ref(storage("alice"), "pet_photos/alice/x.html"), jpeg(10),
        {contentType: "text/html"}));
    await assertFails(uploadBytes(
        ref(storage("alice"), "pet_photos/alice/big.jpg"),
        jpeg(5 * 1024 * 1024 + 1), {contentType: "image/jpeg"}));
  });

  test("nothing outside pet_photos", async () => {
    await assertFails(uploadBytes(
        ref(storage("alice"), "other/alice.jpg"), jpeg(10),
        {contentType: "image/jpeg"}));
  });
});
