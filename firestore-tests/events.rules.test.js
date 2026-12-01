// Testy reguł bezpieczeństwa dla kolekcji /events i /weights (finding #3):
// walidacja autorstwa (userId), własności zwierzaka oraz viewerIds ⊆ ownerIds.
// Pokrywają też realne przepływy klienta, które NIE mogą zostać zablokowane:
// markAsDone (update isDone), leavePet i acceptInvite (zmiana viewerIds),
// edycja z przeniesieniem między własnymi zwierzakami.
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
import {
  doc, deleteDoc, getDoc, setDoc, Timestamp, updateDoc,
} from "firebase/firestore";

const rulesPath =
  join(dirname(fileURLToPath(import.meta.url)), "..", "firestore.rules");

describe("reguły /events i /weights – walidacja pól", () => {
  let testEnv;

  before(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "furry-diary-events-test",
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

  // Stałe stany początkowe
  const petSolo = {ownerIds: ["alice"], name: "Reksio"};
  const petShared = {ownerIds: ["alice", "bob"], name: "Mruczek"};

  function eventDoc(over) {
    return {
      userId: "alice", petId: "p1", title: "Szczepienie",
      dateTime: Timestamp.fromMillis(Date.now() + 86400000),
      viewerIds: ["alice"], isTemplate: false, ...over,
    };
  }

  // ── tworzenie wydarzeń ──────────────────────────────────────────────────
  test("właściciel tworzy wydarzenie zwierzaka (userId=self, viewerIds⊆owners)",
      async () => {
        await seed("pets/p1", petSolo);
        await assertSucceeds(
          setDoc(doc(db("alice"), "events/e1"), eventDoc()),
        );
      });

  test("vet visit fields: strings or null OK, other types rejected",
      async () => {
        await seed("pets/p1", petSolo);
        const visit = {
          clinic: "Vet Clinic", visitReason: "Limping",
          recommendations: "Rest", medicationsGiven: null,
          proceduresPerformed: "Dental cleaning",
        };
        await assertSucceeds(
          setDoc(doc(db("alice"), "events/e1"), eventDoc(visit)),
        );
        for (const field of Object.keys(visit)) {
          await assertFails(
            setDoc(doc(db("alice"), "events/e2"), eventDoc({[field]: 5})),
          );
          await assertFails(updateDoc(doc(db("alice"), "events/e1"), {
            [field]: ["x"],
          }));
        }
      });

  test("współwłaściciel tworzy wydarzenie wspólnego zwierzaka", async () => {
    await seed("pets/p1", petShared);
    await assertSucceeds(
      setDoc(doc(db("bob"), "events/e1"),
          eventDoc({userId: "bob", viewerIds: ["alice", "bob"]})),
    );
  });

  test("NIE można sfałszować autorstwa (userId ≠ zalogowany)", async () => {
    await seed("pets/p1", petShared);
    await assertFails(
      setDoc(doc(db("alice"), "events/e1"),
          eventDoc({userId: "bob", viewerIds: ["alice", "bob"]})),
    );
  });

  test("NIE można utworzyć wydarzenia dla cudzego zwierzaka", async () => {
    await seed("pets/p1", petSolo);
    await assertFails(
      setDoc(doc(db("mallory"), "events/e1"),
          eventDoc({userId: "mallory"})),
    );
  });

  test("NIE można wstawić nie-właściciela do viewerIds", async () => {
    await seed("pets/p1", petSolo);
    await assertFails(
      setDoc(doc(db("alice"), "events/e1"),
          eventDoc({viewerIds: ["alice", "mallory"]})),
    );
  });

  test("wydarzenie prywatne: viewerIds=[autor] OK, inne wartości odrzucone",
      async () => {
        await assertSucceeds(
          setDoc(doc(db("alice"), "events/e1"),
              eventDoc({petId: null, viewerIds: ["alice"]})),
        );
        await assertFails(
          setDoc(doc(db("alice"), "events/e2"),
              eventDoc({petId: null, viewerIds: ["alice", "bob"]})),
        );
      });

  // ── odczyt ──────────────────────────────────────────────────────────────
  test("współwłaściciel czyta wydarzenie, obcy nie", async () => {
    await seed("pets/p1", petShared);
    await seed("events/e1", eventDoc({viewerIds: ["alice", "bob"]}));
    await assertSucceeds(getDoc(doc(db("bob"), "events/e1")));
    await assertFails(getDoc(doc(db("mallory"), "events/e1")));
  });

  test("acceptInvite: właściciel zwierzaka czyta wydarzenie, zanim jest w viewerIds",
      async () => {
        // Pet shared with bob, but the event's viewerIds still only has alice
        // (bob hasn't been added yet – exactly the pre-acceptInvite read).
        await seed("pets/p1", petShared);
        await seed("events/e1", eventDoc({viewerIds: ["alice"]}));
        await assertSucceeds(getDoc(doc(db("bob"), "events/e1")));
      });

  test("osierocone wydarzenie (usunięty zwierzak) jest CZYTELNE dla widza",
      async () => {
        // viewerIds zawiera alice, ale zwierzak 'ghost' nie istnieje.
        // Odczyt po viewerIds NIE wywołuje get(pets), więc wydarzenie jest
        // czytelne – nie wywraca zapytania strumienia. Obcy (nie-widz) nie czyta.
        await seed("events/e1", eventDoc({petId: "ghost", viewerIds: ["alice"]}));
        await assertSucceeds(getDoc(doc(db("alice"), "events/e1")));
        await assertFails(getDoc(doc(db("mallory"), "events/e1")));
      });

  test("osierocone wydarzenie można USUNĄĆ (widz), mimo usuniętego zwierzaka",
      async () => {
        await seed("events/e1", eventDoc({petId: "ghost", viewerIds: ["alice"]}));
        await assertFails(deleteDoc(doc(db("mallory"), "events/e1")));
        await assertSucceeds(deleteDoc(doc(db("alice"), "events/e1")));
      });

  // ── aktualizacja: realne przepływy klienta nie mogą paść ─────────────────
  test("markAsDone: współwłaściciel ustawia isDone (viewerIds bez zmian)",
      async () => {
        await seed("pets/p1", petShared);
        await seed("events/e1", eventDoc({viewerIds: ["alice", "bob"]}));
        await assertSucceeds(
          updateDoc(doc(db("bob"), "events/e1"), {isDone: true}),
        );
      });

  test("leavePet: właściciel usuwa siebie z viewerIds (pozostaje ⊆ owners)",
      async () => {
        await seed("pets/p1", petShared);
        await seed("events/e1", eventDoc({viewerIds: ["alice", "bob"]}));
        await assertSucceeds(
          updateDoc(doc(db("bob"), "events/e1"), {viewerIds: ["alice"]}),
        );
      });

  test("acceptInvite: nowy właściciel dopisuje się do viewerIds", async () => {
    await seed("pets/p1", petShared); // bob już w ownerIds (po akceptacji)
    await seed("events/e1", eventDoc({viewerIds: ["alice"]}));
    await assertSucceeds(
      updateDoc(doc(db("bob"), "events/e1"), {viewerIds: ["alice", "bob"]}),
    );
  });

  test("NIE można zmienić userId przy aktualizacji", async () => {
    await seed("pets/p1", petShared);
    await seed("events/e1", eventDoc({viewerIds: ["alice", "bob"]}));
    await assertFails(
      updateDoc(doc(db("bob"), "events/e1"), {userId: "bob"}),
    );
  });

  test("edycja: przeniesienie na własnego zwierzaka OK, na cudzego odrzucone",
      async () => {
        await seed("pets/p1", {ownerIds: ["alice"], name: "A"});
        await seed("pets/p2", {ownerIds: ["alice"], name: "B"});
        await seed("pets/p3", {ownerIds: ["mallory"], name: "C"});
        await seed("events/e1", eventDoc());
        await assertSucceeds(
          updateDoc(doc(db("alice"), "events/e1"),
              {petId: "p2", viewerIds: ["alice"]}),
        );
        await seed("events/e2", eventDoc());
        await assertFails(
          updateDoc(doc(db("alice"), "events/e2"),
              {petId: "p3", viewerIds: ["alice"]}),
        );
      });

  // ── usuwanie ──────────────────────────────────────────────────────────────
  test("współwłaściciel usuwa wydarzenie, obcy nie", async () => {
    await seed("pets/p1", petShared);
    await seed("events/e1", eventDoc({viewerIds: ["alice", "bob"]}));
    await assertFails(deleteDoc(doc(db("mallory"), "events/e1")));
    await assertSucceeds(deleteDoc(doc(db("bob"), "events/e1")));
  });

  // ── responsible person (assigneeId) ───────────────────────────────────────
  test("assignee: a co-owner or none is OK, a non-owner is rejected",
      async () => {
        await seed("pets/p1", petShared);
        const shared = {viewerIds: ["alice", "bob"]};
        await assertSucceeds(setDoc(doc(db("alice"), "events/e1"),
            eventDoc({...shared, assigneeId: "bob"})));
        await assertSucceeds(setDoc(doc(db("alice"), "events/e2"),
            eventDoc({...shared, assigneeId: null})));
        await assertFails(setDoc(doc(db("alice"), "events/e3"),
            eventDoc({...shared, assigneeId: "mallory"})));
      });

  test("assignee: assignedBy on create is the caller", async () => {
    await seed("pets/p1", petShared);
    const shared = {viewerIds: ["alice", "bob"], assigneeId: "bob"};
    await assertSucceeds(setDoc(doc(db("alice"), "events/e1"),
        eventDoc({...shared, assignedBy: "alice"})));
    // bob "assigning it to himself" would silence his push
    await assertFails(setDoc(doc(db("alice"), "events/e2"),
        eventDoc({...shared, assignedBy: "bob"})));
  });

  test("assignee: a personal event can't have one", async () => {
    await assertFails(setDoc(doc(db("alice"), "events/e1"),
        eventDoc({petId: null, assigneeId: "alice"})));
  });

  test("assignee: reassigning needs an owner and assignedBy = caller",
      async () => {
        await seed("pets/p1", petShared);
        await seed("events/e1", eventDoc({viewerIds: ["alice", "bob"]}));
        await assertFails(updateDoc(doc(db("alice"), "events/e1"),
            {assigneeId: "mallory", assignedBy: "alice"}));
        await assertFails(updateDoc(doc(db("alice"), "events/e1"),
            {assigneeId: "bob", assignedBy: "bob"}));
        await assertSucceeds(updateDoc(doc(db("alice"), "events/e1"),
            {assigneeId: "bob", assignedBy: "alice"}));
      });

  test("assignee: a change without rewriting assignedBy is rejected",
      async () => {
        // A stale assignedBy = bob (his earlier self-assignment) would
        // silence his "assigned to you" push.
        await seed("pets/p1", petShared);
        await seed("events/e1", eventDoc({viewerIds: ["alice", "bob"],
          assigneeId: null, assignedBy: "bob"}));
        await assertFails(updateDoc(doc(db("alice"), "events/e1"),
            {assigneeId: "bob"}));
        await assertSucceeds(updateDoc(doc(db("alice"), "events/e1"),
            {assigneeId: "bob", assignedBy: "alice"}));
      });

  test("assignee who left the pet doesn't block ticking the event off",
      async () => {
        await seed("pets/p1", petSolo); // bob has left
        await seed("events/e1",
            eventDoc({viewerIds: ["alice", "bob"], assigneeId: "bob"}));
        await assertSucceeds(
          updateDoc(doc(db("alice"), "events/e1"), {isDone: true}));
      });

  // ── wagi ──────────────────────────────────────────────────────────────────
  test("waga: właściciel tworzy (userId=self), obcy i fałszywy autor odrzuceni",
      async () => {
        await seed("pets/p1", petShared);
        await assertSucceeds(
          setDoc(doc(db("bob"), "weights/w1"),
              {petId: "p1", userId: "bob", weight: 5.0, date: Timestamp.now()}),
        );
        await assertFails(
          setDoc(doc(db("alice"), "weights/w2"),
              {petId: "p1", userId: "bob", weight: 5.0, date: Timestamp.now()}),
        );
        await assertFails(
          setDoc(doc(db("mallory"), "weights/w3"),
              {petId: "p1", userId: "mallory", weight: 5.0, date: Timestamp.now()}),
        );
      });

  test("waga: współwłaściciel czyta i usuwa, obcy nie", async () => {
    await seed("pets/p1", petShared);
    await seed("weights/w1", {petId: "p1", userId: "alice", weight: 5.0, date: Timestamp.now()});
    await assertSucceeds(getDoc(doc(db("bob"), "weights/w1")));
    await assertFails(getDoc(doc(db("mallory"), "weights/w1")));
    await assertSucceeds(deleteDoc(doc(db("bob"), "weights/w1")));
  });
});
