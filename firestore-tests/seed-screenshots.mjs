// Seeds the RUNNING local emulators with a tidy, fictional account for Play
// Store screenshots (pets with real-looking photos, a balanced set of
// events and a weight history). Never touches production: it only talks to
// 127.0.0.1 and the demo- project.
//
//   firebase emulators:start --project demo-furrydiary --only auth,firestore,functions,storage
//   node firestore-tests/seed-screenshots.mjs <folder with pet photos>
//   flutter run --dart-define=USE_EMULATORS=true
//
// Account (password: secret123): kasia@example.com, plus marek@example.com
// as a co-owner of one pet (so the "shared care" badge shows up).
// Expected photo files: pies.png, pies2.jpeg, kot1a.jpg, kot2.jpeg,
// kot2a.jpg, kot3a.jpg.

import fs from "node:fs";
import path from "node:path";
import {initializeApp} from "firebase/app";
import {
  connectAuthEmulator, createUserWithEmailAndPassword, getAuth,
  signInWithEmailAndPassword,
} from "firebase/auth";
import {
  connectFirestoreEmulator, doc, getFirestore, setDoc, Timestamp,
} from "firebase/firestore";
import {
  connectStorageEmulator, getDownloadURL, getStorage, ref, uploadBytes,
} from "firebase/storage";

const PROJECT = "demo-furrydiary";
const AUTH = "127.0.0.1:9099";
// Same bucket name as the app (lib/firebase_options.dart), so the stored
// download URLs resolve in the app.
const BUCKET = "furry-diary.firebasestorage.app";

const photoDir = process.argv[2];
if (!photoDir || !fs.existsSync(photoDir)) {
  console.error("Usage: node seed-screenshots.mjs <photo folder>");
  process.exit(1);
}

async function verify(uid) {
  await fetch(`http://${AUTH}/identitytoolkit.googleapis.com/v1/projects/` +
      `${PROJECT}/accounts:update`, {
    method: "POST",
    headers: {"Content-Type": "application/json",
      "Authorization": "Bearer owner"},
    body: JSON.stringify({localId: uid, emailVerified: true}),
  });
}

async function user(name, email) {
  const app = initializeApp(
      {projectId: PROJECT, apiKey: "fake", storageBucket: BUCKET}, name);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${AUTH}`, {disableWarnings: true});
  const db = getFirestore(app);
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
  const storage = getStorage(app);
  connectStorageEmulator(storage, "127.0.0.1", 9199);
  // Re-running the script reuses the accounts it created before.
  const {user: u} = await createUserWithEmailAndPassword(auth, email,
      "secret123").catch((e) => e.code === "auth/email-already-in-use" ?
        signInWithEmailAndPassword(auth, email, "secret123") : Promise.reject(e));
  await verify(u.uid);
  await u.reload();
  await u.getIdToken(true);
  await setDoc(doc(db, "users", u.uid),
      {email, role: "user", locale: "pl", dataMigratedV2: true});
  return {db, storage, uid: u.uid};
}

const day = 24 * 3600 * 1000;
const at = (days, h = 9, m = 0) => {
  const d = new Date(Date.now() + days * day);
  d.setHours(h, m, 0, 0);
  return Timestamp.fromDate(d);
};

const kasia = await user("kasia", "kasia@example.com");
const marek = await user("marek", "marek@example.com");

// Uploads a photo under the owner's folder and returns a download URL that
// the Android emulator can reach (10.0.2.2 = this machine).
async function photo(owner, file) {
  const bytes = fs.readFileSync(path.join(photoDir, file));
  const type = file.endsWith(".png") ? "image/png" : "image/jpeg";
  const r = ref(owner.storage, `pet_photos/${owner.uid}/${file}`);
  await uploadBytes(r, bytes, {contentType: type});
  return (await getDownloadURL(r)).replace("127.0.0.1", "10.0.2.2");
}

// Ids are prefixed so they never collide with seed-emulator.mjs data.
const pet = async (id, owner, name, species, file, extra = {}) => setDoc(
    doc(owner.db, "pets", `shot-${id}`), {userId: owner.uid, ownerIds: [owner.uid],
      invitedIds: [], name, species, extraFields: {},
      photoUrl: file ? await photo(owner, file) : null, ...extra});

await pet("reksio", kasia, "Reksio", "dog", "pies.png", {
  breed: "Golden retriever", sex: "male", birthDate: at(-4 * 365 - 40),
  color: "złoty", coatType: "półdługi", chipNumber: "616093900765432"});
await pet("bari", kasia, "Bari", "dog", "pies2.jpeg", {
  breed: "Jamnik szorstkowłosy", sex: "male", birthDate: at(-6 * 365),
  color: "dzikowaty", coatType: "szorstki"});
await pet("luna", kasia, "Luna", "cat", "kot2.jpeg", {
  sex: "female", birthDate: at(-3 * 365 - 100), color: "czarno-biała",
  coatType: "krótki", chipNumber: "616093900123456"});
await pet("rudy", kasia, "Rudy", "cat", "kot3a.jpg", {
  sex: "male", birthDate: at(-150), color: "rudy", coatType: "krótki"});
await pet("tosia", kasia, "Tosia", "cat", "kot1a.jpg", {
  sex: "female", birthDate: at(-2 * 365), color: "bura pręgowana",
  coatType: "krótki"});
await pet("kicia", kasia, "Kicia", "cat", "kot2a.jpg", {
  sex: "female", birthDate: at(-7 * 365), color: "biało-bura",
  coatType: "półdługi", distinguishingMarks: "Zawinięte końcówki uszu"});
await pet("fistaszek", kasia, "Fistaszek", "hamster", null, {
  breed: "Syryjski", sex: "male", birthDate: at(-200), color: "złoty"});

// Reksio is cared for together with Marek (shared-care badge). Clients may
// only shrink ownerIds, so this goes through the emulator's REST API as
// "owner", which bypasses the rules.
await fetch(`http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/` +
    "(default)/documents/pets/shot-reksio?updateMask.fieldPaths=ownerIds", {
  method: "PATCH",
  headers: {"Content-Type": "application/json",
    "Authorization": "Bearer owner"},
  body: JSON.stringify({fields: {ownerIds: {arrayValue: {values: [
    {stringValue: kasia.uid}, {stringValue: marek.uid}]}}}}),
});

const ev = (id, petId, title, type, dateTime, extra = {}) => setDoc(
    doc(kasia.db, "events", `shot-${id}`), {userId: kasia.uid,
      petId: petId && `shot-${petId}`, title, type,
      dateTime, notes: null, reminderMinutes: 60, isDone: false,
      doneAt: null, notificationId: null, recurrence: null, product: null,
      disease: null, isTemplate: false, recurrenceExceptions: [],
      recurrenceCompletions: [], templateId: null,
      viewerIds: petId === "reksio" ? [kasia.uid, marek.uid] : [kasia.uid],
      ...extra});
const done = (d, h = 9) => ({isDone: true, doneAt: at(d, h)});
const daily = {type: "fixed", interval: 1, unit: "days", endDate: null};

// Today and overdue – a short, realistic to-do list on the home screen.
await ev("e1", "reksio", "Lek na stawy", "medication", at(-14, 8), {
  isTemplate: true, product: "Flexadin", recurrence: daily,
  recurrenceCompletions: Array.from({length: 14}, (_, i) => {
    const d = new Date(Date.now() - (14 - i) * day);
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}` +
      `-${String(d.getDate()).padStart(2, "0")}`;
  })});
await ev("e2", "luna", "Wyczesywanie", "grooming", at(0, 18));
await ev("e3", "rudy", "Odrobaczanie", "deworming", at(-1, 17),
    {product: "Milbemax"});
// Upcoming.
await ev("e4", "bari", "Szczepienie na wściekliznę", "vaccination", at(3, 10),
    {product: "Nobivac Rabies", disease: "Wścieklizna"});
await ev("e5", "tosia", "Wizyta kontrolna", "vet", at(5, 16),
    {notes: "Zabrać książeczkę zdrowia"});
await ev("e6", "kicia", "Krople na pchły", "medication", at(9, 19), {
  product: "Advocate", recurrence: {type: "afterDone", interval: 1,
    unit: "months", endDate: null}});
await ev("e7", "reksio", "Przegląd zębów", "procedure", at(12, 11));
await ev("e8", null, "Kupić karmę", "other", at(1, 18));
await ev("e9", "rudy", "Szczepienie podstawowe", "vaccination", at(16, 12),
    {product: "Purevax RCP", disease: "Katar koci"});
await ev("e10", "fistaszek", "Czyszczenie klatki", "other", at(2, 17));
// History.
await ev("e11", "reksio", "Odrobaczanie", "deworming", at(-30), done(-30));
await ev("e12", "reksio", "Szczepienie", "vaccination", at(-60, 10),
    {...done(-60, 10), product: "Nobivac DHPPi", disease: "Nosówka"});
await ev("e13", "reksio", "Kąpiel i obcięcie pazurów", "grooming", at(-20),
    done(-20));
await ev("e14", "luna", "Sterylizacja", "procedure", at(-200), done(-200));
await ev("e15", "bari", "Kontrola u weterynarza", "vet", at(-45, 15),
    done(-45, 15));

// Weight history (oldest first, every 30 days).
const series = {
  reksio: [30.4, 30.9, 31.3, 31.1, 31.8, 32.2, 32.0],
  bari: [9.8, 9.6, 9.7, 9.5, 9.4],
  luna: [3.9, 4.0, 4.1, 4.1, 4.2],
  rudy: [0.9, 1.4, 1.9, 2.3],
};
for (const [petId, kgs] of Object.entries(series)) {
  for (let i = 0; i < kgs.length; i++) {
    await setDoc(doc(kasia.db, "weights", `shot-${petId}-w${i}`), {
      petId: `shot-${petId}`,
      userId: kasia.uid, weight: kgs[i],
      date: at(-30 * (kgs.length - 1 - i) - 2), note: null});
  }
}

console.log("Seeded: kasia@example.com (password secret123)");
process.exit(0);
