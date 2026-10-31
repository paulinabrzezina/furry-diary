const {test} = require("node:test");
const assert = require("node:assert");
const {
  newlyInvited,
  eventRecipients,
  assignmentRecipient,
  keepsAssignee,
  ownerEmailsMap,
  sameEmails,
  announcedAsAssigned,
  normLocale,
  inviteMessage,
  eventMessage,
  assignedMessage,
  inviteDecision,
  ownersChanged,
  sameMembers,
  replacedPhotoPath,
  INVITE_LIMIT,
  INVITE_WINDOW_MS,
  inviteQuota,
  isRecentLogin,
  storagePathFromUrl,
  invitesSentBy,
  downloadUrlBase,
  downloadUrlPrefix,
  isCanonicalDownloadUrl,
} = require("../logic");

test("newlyInvited zwraca UID-y dodane do invitedIds", () => {
  const before = {invitedIds: ["a"]};
  const after = {invitedIds: ["a", "b", "c"]};
  assert.deepStrictEqual(newlyInvited(before, after), ["b", "c"]);
});

test("newlyInvited zwraca pustą listę gdy nic nie dodano", () => {
  const before = {invitedIds: ["a", "b"]};
  const after = {invitedIds: ["a"]}; // removal, not addition
  assert.deepStrictEqual(newlyInvited(before, after), []);
});

test("newlyInvited radzi sobie z brakiem pól invitedIds", () => {
  assert.deepStrictEqual(newlyInvited({}, {}), []);
  assert.deepStrictEqual(newlyInvited({}, {invitedIds: ["x"]}), ["x"]);
});

test("eventRecipients zwraca współwłaścicieli (z ownerIds) bez autora", () => {
  const data = {petId: "p1", userId: "owner"};
  assert.deepStrictEqual(eventRecipients(data, ["owner", "friend"]), ["friend"]);
});

test("eventRecipients ignoruje viewerIds z dokumentu – źródłem są ownerIds", () => {
  // The client spoofed a stranger into viewerIds; it must not affect recipients.
  const data = {petId: "p1", userId: "owner", viewerIds: ["ofiara"]};
  assert.deepStrictEqual(eventRecipients(data, ["owner", "friend"]), ["friend"]);
});

test("eventRecipients pomija wydarzenia prywatne (bez petId)", () => {
  const data = {userId: "owner"};
  assert.deepStrictEqual(eventRecipients(data, ["owner"]), []);
});

test("eventRecipients pomija wydarzenia utworzone jako wykonane (historia serii)", () => {
  const data = {petId: "p1", userId: "owner", isDone: true};
  assert.deepStrictEqual(eventRecipients(data, ["owner", "friend"]), []);
});

test("eventRecipients zwraca pustą listę gdy autor jest jedynym właścicielem", () => {
  const data = {petId: "p1", userId: "owner"};
  assert.deepStrictEqual(eventRecipients(data, ["owner"]), []);
});

test("eventRecipients radzi sobie z brakiem ownerIds", () => {
  const data = {petId: "p1", userId: "owner"};
  assert.deepStrictEqual(eventRecipients(data, undefined), []);
});

// ── notification content localization ────────────────────────────────────────

test("normLocale: 'en' → en, wszystko inne → pl (domyślny)", () => {
  assert.strictEqual(normLocale("en"), "en");
  assert.strictEqual(normLocale("pl"), "pl");
  assert.strictEqual(normLocale(undefined), "pl");
  assert.strictEqual(normLocale("de"), "pl");
});

test("inviteMessage: polska i angielska treść", () => {
  const pl = inviteMessage("pl", "Reksio");
  assert.match(pl.title, /współopieki/);
  assert.strictEqual(pl.body, "Udostępniono Ci zwierzę: Reksio");

  const en = inviteMessage("en", "Rex");
  assert.match(en.title, /Co-care/);
  assert.strictEqual(en.body, "A pet was shared with you: Rex");
});

test("inviteMessage: domyślna nazwa zwierzaka wg języka", () => {
  assert.strictEqual(inviteMessage("pl").body, "Udostępniono Ci zwierzę: zwierzę");
  assert.strictEqual(inviteMessage("en").body, "A pet was shared with you: a pet");
});

test("eventMessage: tytuł=nazwa zwierzaka, treść generyczna (bez danych zdrowotnych)", () => {
  const pl = eventMessage("pl", "Mruczek");
  assert.deepStrictEqual(pl, {title: "Mruczek", body: "Nowe wydarzenie"});

  const en = eventMessage("en", "Mittens");
  assert.deepStrictEqual(en, {title: "Mittens", body: "New event"});
});

test("eventMessage: nieznany język → polski (fallback)", () => {
  assert.deepStrictEqual(eventMessage("de", "Burek"),
      {title: "Burek", body: "Nowe wydarzenie"});
});

// ── Pet sharing ──────────────────────────────────────────────────────────────

test("inviteDecision: owner invites a registered stranger", () => {
  const pet = {ownerIds: ["alice"], invitedIds: []};
  assert.strictEqual(inviteDecision(pet, "alice", "bob"), "invite");
});

test("inviteDecision: non-owner or missing pet is denied", () => {
  assert.strictEqual(
      inviteDecision({ownerIds: ["alice"]}, "mallory", "bob"), "denied");
  assert.strictEqual(inviteDecision(null, "alice", "bob"), "denied");
});

test("inviteDecision: unknown e-mail, self, owner, invited → silent noop",
    () => {
      const pet = {ownerIds: ["alice", "carol"], invitedIds: ["dave"]};
      assert.strictEqual(inviteDecision(pet, "alice", null), "noop");
      assert.strictEqual(inviteDecision(pet, "alice", "alice"), "noop");
      assert.strictEqual(inviteDecision(pet, "alice", "carol"), "noop");
      assert.strictEqual(inviteDecision(pet, "alice", "dave"), "noop");
    });

test("inviteDecision: pet without invitedIds field", () => {
  assert.strictEqual(
      inviteDecision({ownerIds: ["alice"]}, "alice", "bob"), "invite");
});

test("ownersChanged ignores order and other fields", () => {
  assert.strictEqual(
      ownersChanged({ownerIds: ["a", "b"]}, {ownerIds: ["b", "a"]}), false);
  assert.strictEqual(
      ownersChanged({ownerIds: ["a"], name: "x"}, {ownerIds: ["a"], name: "y"}),
      false);
});

test("ownersChanged detects join and leave", () => {
  assert.strictEqual(
      ownersChanged({ownerIds: ["a"]}, {ownerIds: ["a", "b"]}), true);
  assert.strictEqual(
      ownersChanged({ownerIds: ["a", "b"]}, {ownerIds: ["a"]}), true);
  assert.strictEqual(
      ownersChanged({ownerIds: ["a", "b"]}, {ownerIds: ["a", "c"]}), true);
});

// ── Account deletion ─────────────────────────────────────────────────────────

test("isRecentLogin: within 5 minutes only", () => {
  assert.strictEqual(isRecentLogin(1000, 1000 + 299), true);
  assert.strictEqual(isRecentLogin(1000, 1000 + 301), false);
  assert.strictEqual(isRecentLogin(undefined, 1000), false);
});

test("storagePathFromUrl: exact object path from a download URL", () => {
  assert.strictEqual(storagePathFromUrl(
      "https://firebasestorage.googleapis.com/v0/b/b.appspot.com/o/" +
      "pet_photos%2Fu1%2Fa.jpg?alt=media&token=t"), "pet_photos/u1/a.jpg");
  assert.strictEqual(storagePathFromUrl(undefined), null);
  assert.strictEqual(storagePathFromUrl("not a url"), null);
});

test("storagePathFromUrl: a crafted URL protects only its own path", () => {
  const crafted = "https://x/o/pet_photos%2Fother%2Fz.jpg?" +
    "pet_photos%2Fu1%2Fa.jpg pet_photos%2Fu1%2Fb.jpg";
  assert.strictEqual(storagePathFromUrl(crafted), "pet_photos/other/z.jpg");
});

test("invitesSentBy: invitations sent from a given e-mail", () => {
  assert.deepStrictEqual(
      invitesSentBy({b: "a@x.pl", c: "z@x.pl", d: "A@X.pl"}, "a@x.pl"),
      ["b", "d"]);
  assert.deepStrictEqual(invitesSentBy(undefined, "a@x.pl"), []);
  assert.deepStrictEqual(invitesSentBy({b: "a@x.pl"}, ""), []);
});

test("sameMembers ignores order and duplicates", () => {
  assert.strictEqual(sameMembers(["a", "b"], ["b", "a", "a"]), true);
  assert.strictEqual(sameMembers(["a"], ["a", "b"]), false);
  assert.strictEqual(sameMembers([], []), true);
});

const PHOTO = "https://firebasestorage.googleapis.com/v0/b/x/o/" +
  "pet_photos%2Fu1%2Fa.jpg?alt=media&token=t";

test("replacedPhotoPath returns the old path when the photo changed", () => {
  assert.strictEqual(
      replacedPhotoPath({photoUrl: PHOTO, ownerIds: ["u1"]}, {photoUrl: "other"}),
      "pet_photos/u1/a.jpg");
  assert.strictEqual(
      replacedPhotoPath({photoUrl: PHOTO, ownerIds: ["u1"]}, {}), "pet_photos/u1/a.jpg");
  assert.strictEqual(
      replacedPhotoPath({photoUrl: PHOTO, ownerIds: ["u1"]}, null), "pet_photos/u1/a.jpg");
});

test("replacedPhotoPath ignores unchanged, missing and foreign paths", () => {
  assert.strictEqual(
      replacedPhotoPath({photoUrl: PHOTO, ownerIds: ["u1"]}, {photoUrl: PHOTO}), null);
  assert.strictEqual(replacedPhotoPath({}, {photoUrl: PHOTO}), null);
  assert.strictEqual(replacedPhotoPath(
      {photoUrl: "https://h/v0/b/x/o/other%2Ffile?alt=media"}, null), null);
  assert.strictEqual(replacedPhotoPath(
      {photoUrl: "https://h/v0/b/x/o/pet_photos%2F..%2Fx?alt=media"}, null),
  null);
});

test("replacedPhotoPath ignores files not uploaded by one of the owners", () => {
  // A stranger points their own pet's photoUrl at u1's file (other token).
  const crafted = PHOTO.replace("token=t", "token=x");
  assert.strictEqual(
      replacedPhotoPath({photoUrl: crafted, ownerIds: ["mallory"]}, null),
      null);
  assert.strictEqual(replacedPhotoPath({photoUrl: crafted}, null), null);
  assert.strictEqual(
      replacedPhotoPath({photoUrl: PHOTO, ownerIds: ["u2", "u1"]}, {}),
      "pet_photos/u1/a.jpg");
});

test("inviteQuota allows INVITE_LIMIT calls per window, then blocks", () => {
  let q;
  for (let i = 0; i < INVITE_LIMIT; i++) {
    const r = inviteQuota(q, 1000 + i);
    assert.strictEqual(r.allowed, true);
    q = r.next;
  }
  assert.deepStrictEqual(q, {windowStart: 1000, count: INVITE_LIMIT});
  const blocked = inviteQuota(q, 2000);
  assert.strictEqual(blocked.allowed, false);
  assert.deepStrictEqual(blocked.next, q);
});

test("inviteQuota starts a new window after INVITE_WINDOW_MS", () => {
  const q = {windowStart: 1000, count: INVITE_LIMIT};
  const r = inviteQuota(q, 1000 + INVITE_WINDOW_MS);
  assert.strictEqual(r.allowed, true);
  assert.deepStrictEqual(r.next,
      {windowStart: 1000 + INVITE_WINDOW_MS, count: 1});
  assert.strictEqual(inviteQuota({}, 5).allowed, true);
});

// ── Responsible person (assigneeId) ─────────────────────────────────────────

test("eventRecipients: an assigned event notifies only the assignee", () => {
  const data = {petId: "p", userId: "owner", assigneeId: "friend"};
  assert.deepStrictEqual(
      eventRecipients(data, ["owner", "friend", "third"]), ["friend"]);
});

test("eventRecipients: nobody when the creator assigned it to themselves", () => {
  const data = {petId: "p", userId: "owner", assigneeId: "owner"};
  assert.deepStrictEqual(eventRecipients(data, ["owner", "friend"]), []);
});

test("eventRecipients: an assignee who isn't an owner counts as everyone", () => {
  const data = {petId: "p", userId: "owner", assigneeId: "stranger"};
  assert.deepStrictEqual(eventRecipients(data, ["owner", "friend"]), ["friend"]);
});

test("assignmentRecipient: a new assignee is notified", () => {
  const before = {petId: "p", assigneeId: null};
  const after = {petId: "p", assigneeId: "friend", assignedBy: "owner"};
  assert.strictEqual(
      assignmentRecipient(before, after, ["owner", "friend"]), "friend");
});

test("assignmentRecipient: no push for an unchanged, removed or self-assignment", () => {
  const owners = ["owner", "friend"];
  const assigned = {petId: "p", assigneeId: "friend", assignedBy: "owner"};
  assert.strictEqual(assignmentRecipient(assigned, assigned, owners), null);
  assert.strictEqual(assignmentRecipient(
      assigned, {petId: "p", assigneeId: null}, owners), null);
  assert.strictEqual(assignmentRecipient({petId: "p"},
      {petId: "p", assigneeId: "friend", assignedBy: "friend"}, owners), null);
});

test("assignmentRecipient: no push for a done event, a non-owner or no pet", () => {
  const owners = ["owner", "friend"];
  assert.strictEqual(assignmentRecipient({},
      {petId: "p", assigneeId: "friend", isDone: true}, owners), null);
  assert.strictEqual(assignmentRecipient({},
      {petId: "p", assigneeId: "stranger"}, owners), null);
  assert.strictEqual(assignmentRecipient({},
      {assigneeId: "friend"}, owners), null);
});

test("ownerEmailsMap: lower-case e-mails, \"\" for none or a deleted account",
    () => {
      assert.deepStrictEqual(ownerEmailsMap(["a", "b", "c"], [
        {uid: "a", email: "Ala@X.pl"},
        {uid: "b"},
        {uid: "stranger", email: "s@x.pl"},
      ]), {a: "ala@x.pl", b: "", c: ""});
    });

test("sameEmails: compares keys and values", () => {
  assert.strictEqual(sameEmails({a: "a@x", b: ""}, {b: "", a: "a@x"}), true);
  // a changed e-mail is picked up, not only a changed set of owners
  assert.strictEqual(sameEmails({a: "a@x"}, {a: "new@x"}), false);
  assert.strictEqual(sameEmails({a: "a@x"}, {a: "a@x", b: ""}), false);
  assert.strictEqual(sameEmails(undefined, {a: "a@x"}), false);
});

test("announcedAsAssigned: only an assignee someone picked", () => {
  const picked = {assigneeId: "bob", assignedBy: "ala"};
  assert.strictEqual(announcedAsAssigned(picked, ["bob"]), true);
  // next occurrence of an after-done series: inherited, no assignedBy
  assert.strictEqual(announcedAsAssigned({assigneeId: "bob"}, ["bob"]), false);
  assert.strictEqual(announcedAsAssigned({}, ["bob", "carol"]), false);
});

test("assignedMessage is localized and generic", () => {
  assert.deepStrictEqual(assignedMessage("en", "Rex"),
      {title: "Rex", body: "A task was assigned to you"});
  assert.deepStrictEqual(assignedMessage("pl", "Rex"),
      {title: "Rex", body: "Przypisano Ci zadanie"});
});

test("keepsAssignee: only an owner of a still-shared pet", () => {
  assert.strictEqual(keepsAssignee("bob", ["ala", "bob"]), true);
  assert.strictEqual(keepsAssignee("bob", ["ala", "carol"]), false); // left
  // the only owner left – the app hides the field, so the event goes back
  // to everyone (a later co-owner would otherwise never be reminded)
  assert.strictEqual(keepsAssignee("ala", ["ala"]), false);
  assert.strictEqual(keepsAssignee("ala", []), false);
});

test("downloadUrlBase: production and emulator origins", () => {
  assert.strictEqual(downloadUrlBase(undefined, "b.appspot.com"),
      "https://firebasestorage.googleapis.com/v0/b/b.appspot.com/o/");
  assert.strictEqual(downloadUrlBase("127.0.0.1:9199", "b"),
      "http://127.0.0.1:9199/v0/b/b/o/");
});

test("downloadUrlPrefix: matches the app's URLs whatever the token", () => {
  const base = downloadUrlBase(undefined, "b.appspot.com");
  const url = base + "pet_photos%2Fu1%2Fa.jpg?alt=media&token=t";
  assert.ok(url.startsWith(downloadUrlPrefix(base, "pet_photos/u1/a.jpg")));
  assert.ok(url.startsWith(downloadUrlPrefix(base, "pet_photos/u1/")));
  assert.ok(!url.startsWith(downloadUrlPrefix(base, "pet_photos/u2/")));
});

test("isCanonicalDownloadUrl: only the app's own URL of that path", () => {
  const base = downloadUrlBase(undefined, "b.appspot.com");
  const path = "pet_photos/u1/a.jpg";
  assert.ok(isCanonicalDownloadUrl(
      base + "pet_photos%2Fu1%2Fa.jpg?alt=media&token=x", base, path));
  // other host, other encoding, a longer name, no URL at all
  assert.ok(!isCanonicalDownloadUrl(
      "https://evil/v0/b/b.appspot.com/o/pet_photos%2Fu1%2Fa.jpg?t", base, path));
  assert.ok(!isCanonicalDownloadUrl(
      base + "pet_photos/u1/a.jpg?alt=media", base, path));
  assert.ok(!isCanonicalDownloadUrl(
      base + "pet_photos%2Fu1%2Fa.jpg2?alt=media", base, path));
  assert.ok(!isCanonicalDownloadUrl(undefined, base, path));
});
