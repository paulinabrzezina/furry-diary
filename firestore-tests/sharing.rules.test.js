// Security-rules tests for the pet-sharing flows (invite lookup, accept,
// stale viewerIds). Run from the repo root (needs the Firestore emulator):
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
  collection, deleteDoc, doc, getDoc, getDocs, limit, query, setDoc, Timestamp,
  updateDoc, where,
} from "firebase/firestore";

const rulesPath =
  join(dirname(fileURLToPath(import.meta.url)), "..", "firestore.rules");

describe("pet sharing rules", () => {
  let testEnv;

  before(async () => {
    testEnv = await initializeTestEnvironment({
      projectId: "furry-diary-sharing-test",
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

  test("a regular user cannot look up other users by e-mail " +
      "(so invites must go through the server)", async () => {
    await seed("users/bob", {email: "bob@x.pl", role: "user"});
    await assertFails(getDocs(query(
        collection(db("alice"), "users"),
        where("email", "==", "bob@x.pl"), limit(1))));
  });

  test("co-owner can mark an event done even if viewerIds has a stale UID",
      async () => {
        await seed("pets/p1", {ownerIds: ["alice", "bob"], name: "Rex"});
        await seed("events/e1", {
          userId: "alice", petId: "p1", title: "Vaccine", isTemplate: false,
          dateTime: Timestamp.now(),
          viewerIds: ["alice", "bob", "carol"], // carol left the pet earlier
        });
        await assertSucceeds(
            updateDoc(doc(db("bob"), "events/e1"), {isDone: true}));
      });

  test("the stale-viewerIds allowance does not let anyone ADD a stranger",
      async () => {
        await seed("pets/p1", {ownerIds: ["alice", "bob"], name: "Rex"});
        await seed("events/e1", {
          userId: "alice", petId: "p1", title: "Vaccine", isTemplate: false,
          dateTime: Timestamp.now(),
          viewerIds: ["alice", "bob", "carol"],
        });
        await assertFails(updateDoc(doc(db("bob"), "events/e1"),
            {viewerIds: ["alice", "bob", "carol", "mallory"]}));
      });

  test("a non-owner still cannot update the event", async () => {
    await seed("pets/p1", {ownerIds: ["alice"], name: "Rex"});
    await seed("events/e1", {
      userId: "alice", petId: "p1", title: "Vaccine", isTemplate: false,
          dateTime: Timestamp.now(),
      viewerIds: ["alice", "carol"], // carol left – no rights any more
    });
    await assertFails(
        updateDoc(doc(db("carol"), "events/e1"), {isDone: true}));
  });

  test("invitee accepts: moves self from invitedIds to ownerIds", async () => {
    await seed("pets/p1",
        {userId: "alice", ownerIds: ["alice"], invitedIds: ["bob"], name: "Rex"});
    await assertSucceeds(updateDoc(doc(db("bob"), "pets/p1"),
        {ownerIds: ["alice", "bob"], invitedIds: []}));
  });

  test("invitee cannot accept on behalf of someone else or edit the pet",
      async () => {
        await seed("pets/p1",
            {userId: "alice", ownerIds: ["alice"], invitedIds: ["bob"], name: "Rex"});
        await assertFails(updateDoc(doc(db("bob"), "pets/p1"),
            {ownerIds: ["alice", "mallory"], invitedIds: []}));
        await assertFails(updateDoc(doc(db("bob"), "pets/p1"),
            {name: "Mine now"}));
      });

  test("co-owner edits pet fields without touching membership (updatePet)",
      async () => {
        await seed("pets/p1",
            {userId: "alice", ownerIds: ["alice", "bob"], invitedIds: ["dave"], name: "Rex"});
        await assertSucceeds(
            updateDoc(doc(db("bob"), "pets/p1"), {name: "Rexio"}));
      });

  // ── security review hardening ───────────────────────────────────────────
  const goodPet = (over) => ({
    userId: "mallory", ownerIds: ["mallory"], invitedIds: [], name: "Evil",
    species: "dog", ...over,
  });

  test("cannot create a pet that puts a stranger in ownerIds/invitedIds",
      async () => {
        const m = db("mallory");
        await assertFails(setDoc(doc(m, "pets/x1"),
            goodPet({ownerIds: ["mallory", "victim"]})));
        await assertFails(setDoc(doc(m, "pets/x2"),
            goodPet({invitedIds: ["victim"]})));
        await assertSucceeds(setDoc(doc(m, "pets/x3"), goodPet()));
      });

  test("cannot create a malformed pet (missing name/userId, huge name)",
      async () => {
        const m = db("mallory");
        const {name: _n, ...noName} = goodPet();
        await assertFails(setDoc(doc(m, "pets/y1"), noName));
        await assertFails(setDoc(doc(m, "pets/y2"), goodPet({userId: "alice"})));
        await assertFails(
            setDoc(doc(m, "pets/y3"), goodPet({name: "x".repeat(101)})));
      });

  test("an owner cannot add owners or invitees from the client", async () => {
    await seed("pets/p1", goodPet({userId: "alice", ownerIds: ["alice"]}));
    const a = db("alice");
    await assertFails(updateDoc(doc(a, "pets/p1"),
        {ownerIds: ["alice", "victim"]}));
    await assertFails(updateDoc(doc(a, "pets/p1"), {invitedIds: ["victim"]}));
  });

  test("an owner can still leave, cancel an invite, and edit fields",
      async () => {
        await seed("pets/p1", goodPet(
            {userId: "alice", ownerIds: ["alice", "bob"], invitedIds: ["dave"]}));
        await assertSucceeds(
            updateDoc(doc(db("alice"), "pets/p1"), {invitedIds: []}));
        await assertSucceeds(
            updateDoc(doc(db("bob"), "pets/p1"), {ownerIds: ["alice"]}));
        await assertSucceeds(
            updateDoc(doc(db("alice"), "pets/p1"), {name: "Rexio"}));
        await assertFails(
            updateDoc(doc(db("alice"), "pets/p1"), {userId: "bob"}));
      });

  test("an invitee cannot swap the other invitees for an accomplice",
      async () => {
        await seed("pets/p1", goodPet({userId: "alice", ownerIds: ["alice"],
          invitedIds: ["bob", "dave"]}));
        // decline, but put an accomplice in
        await assertFails(updateDoc(doc(db("bob"), "pets/p1"),
            {invitedIds: ["dave", "accomplice"]}));
        // accept, but wipe dave's invite
        await assertFails(updateDoc(doc(db("bob"), "pets/p1"),
            {ownerIds: ["alice", "bob"], invitedIds: []}));
        // proper decline / accept still work
        await assertSucceeds(updateDoc(doc(db("bob"), "pets/p1"),
            {invitedIds: ["dave"]}));
        await assertSucceeds(updateDoc(doc(db("dave"), "pets/p1"),
            {ownerIds: ["alice", "dave"], invitedIds: []}));
      });

  test("authLog is append-only for its owner", async () => {
    const a = db("alice");
    await assertSucceeds(
        setDoc(doc(a, "users/alice/authLog/l1"), {event: "login"}));
    await assertFails(
        updateDoc(doc(a, "users/alice/authLog/l1"), {event: "nothing"}));
    await assertFails(deleteDoc(doc(a, "users/alice/authLog/l1")));
    // other subcollections (notifications) stay fully writable
    await assertSucceeds(
        setDoc(doc(a, "users/alice/notifications/n1"), {read: false}));
    await assertSucceeds(
        updateDoc(doc(a, "users/alice/notifications/n1"), {read: true}));
  });

  test("inviters (who invited) can be written by the server only", async () => {
    await assertFails(setDoc(doc(db("mallory"), "pets/z1"),
        goodPet({inviters: {victim: "ceo@bank.pl"}})));
    await seed("pets/p1", goodPet({userId: "alice", ownerIds: ["alice"],
      invitedIds: ["bob"], inviters: {bob: "alice@x.pl"}}));
    await assertFails(updateDoc(doc(db("alice"), "pets/p1"),
        {"inviters.bob": "ceo@bank.pl"}));
    // the invitee can still accept with the field present
    await assertSucceeds(updateDoc(doc(db("bob"), "pets/p1"),
        {ownerIds: ["alice", "bob"], invitedIds: []}));
  });

  test("owners' e-mails: owners read them, invitees and strangers don't",
      async () => {
        await seed("pets/p1", goodPet({userId: "alice",
          ownerIds: ["alice", "bob"], invitedIds: ["carol"]}));
        await seed("pets/p1/private/owners",
            {emails: {alice: "alice@x.pl", bob: "bob@x.pl"}});
        await assertSucceeds(getDoc(doc(db("bob"), "pets/p1/private/owners")));
        // an invitee reads the pet, but not who else owns it
        await assertFails(getDoc(doc(db("carol"), "pets/p1/private/owners")));
        await assertFails(
            getDoc(doc(db("mallory"), "pets/p1/private/owners")));
      });

  test("owners' e-mails are written by the server only", async () => {
    await seed("pets/p1", goodPet({userId: "alice",
      ownerIds: ["alice", "bob"]}));
    await assertFails(setDoc(doc(db("alice"), "pets/p1/private/owners"),
        {emails: {alice: "alice@x.pl", bob: "ceo@bank.pl"}}));
  });

  // ── second security review ──────────────────────────────────────────────
  test("an owner may leave, but not kick a co-owner or orphan the pet",
      async () => {
        await seed("pets/p1", goodPet(
            {userId: "alice", ownerIds: ["alice", "bob", "carol"]}));
        await assertFails(updateDoc(doc(db("alice"), "pets/p1"),
            {ownerIds: ["alice", "carol"]})); // kicks bob
        await assertSucceeds(updateDoc(doc(db("bob"), "pets/p1"),
            {ownerIds: ["alice", "carol"]})); // bob leaves
        await seed("pets/p2", goodPet({userId: "alice", ownerIds: ["alice"]}));
        await assertFails(updateDoc(doc(db("alice"), "pets/p2"),
            {ownerIds: []})); // would orphan it
      });

  test("inviters entries can be dropped, never added or changed", async () => {
    await seed("pets/p1", goodPet({userId: "alice", ownerIds: ["alice"],
      invitedIds: ["bob", "dave"],
      inviters: {bob: "alice@x.pl", dave: "alice@x.pl"}}));
    await assertFails(updateDoc(doc(db("alice"), "pets/p1"),
        {"inviters.bob": "ceo@bank.pl"}));
    await assertFails(updateDoc(doc(db("alice"), "pets/p1"),
        {"inviters.eve": "x@x.pl"}));
    // an invitee answering cannot drop someone else's entry…
    await assertFails(updateDoc(doc(db("dave"), "pets/p1"),
        {invitedIds: ["bob"], inviters: {}}));
    // …but drops their own
    await assertSucceeds(updateDoc(doc(db("bob"), "pets/p1"),
        {invitedIds: ["dave"], inviters: {dave: "alice@x.pl"}}));
    // the owner can withdraw all invitations together with the e-mails
    await assertSucceeds(updateDoc(doc(db("alice"), "pets/p1"),
        {invitedIds: [], inviters: {}}));
  });

  test("a deleted account cannot recreate its profile or auth log",
      async () => {
        await seed("deletedUsers/zed", {deletedAt: 1});
        await assertFails(setDoc(doc(db("zed"), "users/zed"),
            {email: "z@x.pl", role: "user"}));
        await assertFails(setDoc(doc(db("zed"), "users/zed/authLog/l1"),
            {event: "login"}));
        await assertFails(getDoc(doc(db("zed"), "deletedUsers/zed")));
      });

  test("even an admin cannot rewrite the auth log", async () => {
    await seed("users/root", {email: "r@x.pl", role: "admin"});
    await seed("users/alice/authLog/l1", {event: "login"});
    await assertSucceeds(getDoc(doc(db("root"), "users/alice/authLog/l1")));
    await assertFails(
        updateDoc(doc(db("root"), "users/alice/authLog/l1"), {event: "x"}));
    await assertFails(deleteDoc(doc(db("root"), "users/alice/authLog/l1")));
  });
});
