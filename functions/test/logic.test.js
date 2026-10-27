const {test} = require("node:test");
const assert = require("node:assert");
const {
  newlyInvited,
  eventRecipients,
  normLocale,
  inviteMessage,
  eventMessage,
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
