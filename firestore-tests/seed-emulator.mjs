// Seeds the RUNNING local emulators with demo data for manual/UX testing of
// the app in USE_EMULATORS mode (lib/main.dart). Never touches production:
// it only talks to 127.0.0.1 and refuses non-`demo-` projects.
//
//   firebase emulators:start --project demo-furrydiary --only auth,firestore,functions,storage
//   node firestore-tests/seed-emulator.mjs
//   flutter run --dart-define=USE_EMULATORS=true
//
// Accounts (password: secret123): ala@demo.pl (main user), bob@demo.pl
// (invites ala to his pet, so the invite dialog shows up).

import {initializeApp} from "firebase/app";
import {
  connectAuthEmulator, createUserWithEmailAndPassword, getAuth,
} from "firebase/auth";
import {
  connectFirestoreEmulator, doc, getFirestore, setDoc, Timestamp,
} from "firebase/firestore";
import {
  connectFunctionsEmulator, getFunctions, httpsCallable,
} from "firebase/functions";

const PROJECT = "demo-furrydiary";
const AUTH = "127.0.0.1:9099";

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
  const app = initializeApp({projectId: PROJECT, apiKey: "fake"}, name);
  const auth = getAuth(app);
  connectAuthEmulator(auth, `http://${AUTH}`, {disableWarnings: true});
  const db = getFirestore(app);
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
  const fns = getFunctions(app, "europe-west1");
  connectFunctionsEmulator(fns, "127.0.0.1", 5001);
  const {user: u} = await createUserWithEmailAndPassword(auth, email,
      "secret123");
  await verify(u.uid);
  await u.reload();
  await u.getIdToken(true);
  await setDoc(doc(db, "users", u.uid),
      {email, role: "user", locale: "pl", dataMigratedV2: true,
        createdAt: Timestamp.now()});
  return {db, uid: u.uid, fns};
}

const day = 24 * 3600 * 1000;
const at = (days, h = 9, m = 0) => {
  const d = new Date(Date.now() + days * day);
  d.setHours(h, m, 0, 0);
  return Timestamp.fromDate(d);
};

const ala = await user("ala", "ala@demo.pl");
const bob = await user("bob", "bob@demo.pl");

const pet = (id, owner, name, species, extra = {}) => setDoc(
    doc(owner.db, "pets", id), {userId: owner.uid, ownerIds: [owner.uid],
      invitedIds: [], name, species, extraFields: {}, ...extra});
// Six of ala's own pets (every species, mostly filled-in details), so the
// home grid, the pets tab and the pet details show a realistic layout.
await pet("reksio", ala, "Reksio", "dog", {breed: "Labrador", sex: "male",
  birthDate: at(-3 * 365), color: "biszkoptowy", coatType: "krótki",
  chipNumber: "616093900765432",
  registryLink: "https://www.identyfikacja.pl"});
await pet("mruczek", ala, "Mruczek", "cat", {sex: "female",
  birthDate: at(-2 * 365 - 60), color: "rudy", coatType: "krótki",
  distinguishingMarks: "Biała plamka na lewej łapce"});
await pet("luna", ala, "Luna", "cat", {breed: "Maine Coon", sex: "female",
  color: "srebrna pręgowana", coatType: "długi", birthDate: at(-5 * 365),
  chipNumber: "616093900123456"});
await pet("kropka", ala, "Kropka", "dog", {breed: "Dalmatyńczyk",
  sex: "female", birthDate: at(-8 * 365), color: "biała w czarne łaty",
  coatType: "krótki"});
await pet("puszek", ala, "Puszek", "rabbit", {breed: "Baranek miniaturka",
  sex: "male", birthDate: at(-400), color: "szary", coatType: "puszysty"});
await pet("fistaszek", ala, "Fistaszek", "hamster", {breed: "Syryjski",
  sex: "male", birthDate: at(-200), color: "złoty"});
await pet("burek", bob, "Burek", "dog");

const ev = (id, petId, title, type, dateTime, extra = {}) => setDoc(
    doc(ala.db, "events", id), {userId: ala.uid, petId, title, type, dateTime,
      notes: null, reminderMinutes: 60, isDone: false, doneAt: null,
      notificationId: null, recurrence: null, product: null, disease: null,
      isTemplate: false, recurrenceExceptions: [], recurrenceCompletions: [],
      templateId: null, viewerIds: [ala.uid], ...extra});
await ev("e1", "reksio", "Szczepienie na wściekliznę", "vaccination", at(3));
await ev("e2", "reksio", "Kontrola u weterynarza", "vet", at(-2),
    {notes: "Sprawdzić ucho"});
await ev("e3", "mruczek", "Odrobaczanie", "deworming", at(-20),
    {isDone: true, doneAt: at(-20)});
await ev("e4", "reksio", "Lek na stawy", "medication", at(-10, 8), {
  isTemplate: true, product: "Flexadin",
  recurrence: {type: "fixed", interval: 1, unit: "days", endDate: null}});
await ev("e5", "mruczek", "Krople na pchły", "medication", at(12), {
  recurrence: {type: "afterDone", interval: 1, unit: "months",
    endDate: null}});
await ev("e6", null, "Kupić karmę", "other", at(1, 18));
await ev("e7", "luna", "Strzyżenie", "grooming", at(-5));
await ev("e8", "puszek", "Szczepienie RHD", "vaccination", at(6, 10));

// History (done) and more upcoming events, spread over the pets and types.
const done = (d, h = 9) => ({isDone: true, doneAt: at(d, h)});
await ev("e9", "reksio", "Odrobaczanie", "deworming", at(-90), done(-90));
await ev("e10", "reksio", "Kąpiel i obcięcie pazurów", "grooming", at(-40),
    done(-40));
await ev("e11", "reksio", "Przegląd zębów", "procedure", at(20, 11));
await ev("e12", "mruczek", "Kontrola po sterylizacji", "vet", at(9, 16));
await ev("e13", "mruczek", "Szczepienie", "vaccination", at(-180),
    done(-180));
await ev("e14", "luna", "Szczepienie na katar koci", "vaccination", at(-60),
    done(-60));
await ev("e15", "luna", "Wyczesywanie", "grooming", at(-21, 19), {
  isTemplate: true,
  recurrence: {type: "fixed", interval: 1, unit: "weeks", endDate: null}});
await ev("e16", "kropka", "Lek na serce", "medication", at(-30, 20), {
  isTemplate: true, product: "Vetmedin",
  recurrence: {type: "fixed", interval: 1, unit: "days", endDate: null}});
await ev("e17", "kropka", "Badanie krwi", "vet", at(-1, 10),
    {notes: "Na czczo"});
await ev("e18", "kropka", "Usunięcie kamienia", "procedure", at(-120),
    done(-120));
await ev("e19", "puszek", "Przycięcie zębów", "procedure", at(-30),
    done(-30));
await ev("e20", "fistaszek", "Czyszczenie klatki", "other", at(2, 17));
await ev("e21", "fistaszek", "Wizyta kontrolna", "vet", at(14, 12));

// Weight history for several pets (oldest first, every 30 days).
const series = {
  reksio: [31.2, 31.8, 32.1, 32.0, 32.6, 33.1],
  mruczek: [4.1, 4.2, 4.2, 4.4, 4.3],
  luna: [5.8, 5.9, 6.1, 6.0],
  kropka: [24.5, 24.1, 23.8, 23.9, 23.4, 23.2],
  puszek: [1.6, 1.7, 1.85, 1.9],
};
for (const [petId, kgs] of Object.entries(series)) {
  for (let i = 0; i < kgs.length; i++) {
    await setDoc(doc(ala.db, "weights", `${petId}-w${i}`), {petId,
      userId: ala.uid, weight: kgs[i],
      date: at(-30 * (kgs.length - 1 - i) - 3), note: null});
  }
}

// App config (admin-only in the rules) – written through the emulator's REST
// API as "owner", which bypasses the rules. Without it Settings hides the
// privacy-policy link.
await fetch(`http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/` +
    "(default)/documents/config/app", {
  method: "PATCH",
  headers: {"Content-Type": "application/json",
    "Authorization": "Bearer owner"},
  body: JSON.stringify({fields: {
    privacyPolicyUrl: {stringValue: "https://example.com/polityka-prywatnosci"},
    minVersionCode: {integerValue: "0"},
  }}),
});

// Ala is an admin (admin panel: products, clinics) and the databases have a
// few entries, so the suggestions can be tried out. Written as "owner" too.
async function ownerWrite(path, fields) {
  await fetch(`http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/` +
      `(default)/documents/${path}?` +
      Object.keys(fields).map((f) => `updateMask.fieldPaths=${f}`).join("&"), {
    method: "PATCH",
    headers: {"Content-Type": "application/json",
      "Authorization": "Bearer owner"},
    body: JSON.stringify({fields}),
  });
}
const str = (s) => ({stringValue: s});
await ownerWrite(`users/${ala.uid}`, {role: str("admin")});
for (const [id, name, type] of [
  ["metacam", "Metacam", "medication"],
  ["bravecto", "Bravecto", "medication"],
  ["milbemax", "Milbemax", "deworming"],
]) {
  await ownerWrite(`products/${id}`, {name: str(name), type: str(type)});
}
await ownerWrite("clinics/animal-care", {
  name: str("Przychodnia Weterynaryjna Animal Care"),
  street: str("ul. Zwycięstwa 10"), postalCode: str("44-100"),
  city: str("Gliwice"), phone: str("32 230 10 20"),
});

await httpsCallable(bob.fns, "invitePetCoOwner")(
    {petId: "burek", email: "ala@demo.pl"});

console.log("Seeded: ala@demo.pl / bob@demo.pl (password secret123)");
process.exit(0);
