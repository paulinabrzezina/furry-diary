/**
 * Pure notification-recipient selection logic – no Firebase dependency,
 * which makes it easy to unit-test (`node --test`).
 */

/**
 * UIDs newly added to the pet's `invitedIds` (after a document update).
 * @param {Object} before state before the write
 * @param {Object} after state after the write
 * @return {string[]} newly invited users
 */
function newlyInvited(before, after) {
  const beforeInvited = (before && before.invitedIds) || [];
  const afterInvited = (after && after.invitedIds) || [];
  return afterInvited.filter((u) => !beforeInvited.includes(u));
}

/**
 * Recipients of a new-event notification: the pet's co-owners except the
 * author. The source of truth is the pet's `ownerIds` (read from the pet doc),
 * NOT the event's `viewerIds` – the latter is written by the client and could
 * be spoofed to spam strangers with pushes. Private events (no `petId`) have
 * no recipients, nor do events created already done (history of a series –
 * editing a series could otherwise send one push per past dose).
 * @param {Object} data the event document
 * @param {string[]} ownerIds the pet's owners (from the pet doc)
 * @return {string[]} recipients
 */
function eventRecipients(data, ownerIds) {
  if (!data || !data.petId || data.isDone) return [];
  const creator = data.userId;
  const owners = ownerIds || [];
  // Assigned to one co-owner – only they are told (unless they created it).
  if (data.assigneeId && owners.includes(data.assigneeId)) {
    return data.assigneeId === creator ? [] : [data.assigneeId];
  }
  return owners.filter((u) => u !== creator);
}

/**
 * The co-owner to notify about an event (re)assigned to them by an edit, or
 * null. Not when the assignee is unchanged or removed, the event is done or
 * personal, the assignee isn't an owner (from the pet doc), or they assigned
 * it to themselves (`assignedBy`, written with every assignment change).
 * @param {Object} before the event before the write
 * @param {Object} after the event after the write
 * @param {string[]} ownerIds the pet's owners (from the pet doc)
 * @return {string|null} recipient
 */
function assignmentRecipient(before, after, ownerIds) {
  const assignee = after && after.assigneeId;
  if (!assignee || !after.petId || after.isDone) return null;
  if (before && before.assigneeId === assignee) return null;
  if (!(ownerIds || []).includes(assignee)) return null;
  if (after.assignedBy === assignee) return null;
  return assignee;
}

/**
 * Whether an event stays assigned to [assignee] with the pet's [owners]:
 * only while the pet is shared and they are still one of its owners – the
 * same rule as the app's `effectiveAssignee`.
 * @param {string} assignee the event's assigneeId
 * @param {string[]} owners the pet's owners
 * @return {boolean} false to reset the event to everyone
 */
function keepsAssignee(assignee, owners) {
  return (owners || []).length > 1 && owners.includes(assignee);
}

/**
 * The owners' e-mails (uid → lower-case e-mail) that name the co-owners in
 * the app. "" for an owner without an e-mail or a deleted account.
 * @param {string[]} ownerIds the pet's owners
 * @param {{uid: string, email?: string}[]} users their Auth records
 * @return {Object<string, string>} the map
 */
function ownerEmailsMap(ownerIds, users) {
  const emails = {};
  for (const uid of ownerIds || []) emails[uid] = "";
  for (const u of users || []) {
    if (u.uid in emails) emails[u.uid] = (u.email || "").toLowerCase();
  }
  return emails;
}

/**
 * Whether two uid → e-mail maps are equal (same keys and values).
 * @param {Object<string, string>|undefined} a one map
 * @param {Object<string, string>|undefined} b the other
 * @return {boolean} true if equal
 */
function sameEmails(a, b) {
  const ka = Object.keys(a || {});
  const kb = Object.keys(b || {});
  return ka.length === kb.length && ka.every((k) => (b || {})[k] === a[k]);
}

/**
 * Whether a newly created event should be announced as assigned ("a task was
 * assigned to you") rather than as a new event: only when someone picked the
 * assignee (`assignedBy`, written by the event form). The next occurrence of
 * an after-done series inherits its assignee without `assignedBy`, so it is
 * an ordinary new event.
 * @param {Object} data the event
 * @param {string[]} recipients who gets the push
 * @return {boolean} true for the assignment message
 */
function announcedAsAssigned(data, recipients) {
  return !!(data && data.assignedBy) && recipients.length === 1 &&
    recipients[0] === data.assigneeId;
}

// ── Notification content localization ────────────────────────────────────────
// Pushes are shown while the app is closed, so they must be localized
// server-side, by the `locale` field stored on the recipient's profile.
// Supported languages = the app's UI languages (pl default, en). Unknown → pl.

/** Normalizes a language code to a supported one ('pl' by default). */
function normLocale(locale) {
  return locale === "en" ? "en" : "pl";
}

/** Content of the co-care invitation notification. */
function inviteMessage(locale, petName) {
  if (normLocale(locale) === "en") {
    return {
      title: "Co-care invitation 🐾",
      body: `A pet was shared with you: ${petName || "a pet"}`,
    };
  }
  return {
    title: "Zaproszenie do współopieki 🐾",
    body: `Udostępniono Ci zwierzę: ${petName || "zwierzę"}`,
  };
}

/**
 * Content of the new-event notification. Title = pet name (context, not health
 * data). The body is DELIBERATELY generic – an event title may be a medication
 * or disease name and should not reach the lock screen; details are available
 * only after entering the app (the payload contains eventId).
 */
function eventMessage(locale, petName) {
  if (normLocale(locale) === "en") {
    return {title: petName || "a pet", body: "New event"};
  }
  return {title: petName || "zwierzę", body: "Nowe wydarzenie"};
}

/**
 * Content of the notification for the co-owner an event was assigned to.
 * Generic body for the same reason as {@link eventMessage}.
 */
function assignedMessage(locale, petName) {
  if (normLocale(locale) === "en") {
    return {title: petName || "a pet", body: "A task was assigned to you"};
  }
  return {title: petName || "zwierzę", body: "Przypisano Ci zadanie"};
}

// ── Pet sharing ──────────────────────────────────────────────────────────────

/**
 * Decides what `invitePetCoOwner` does. Pure – the caller supplies the pet
 * document and the looked-up target user.
 * @param {Object|null} pet the pet document data (null = does not exist)
 * @param {string} callerUid the authenticated caller
 * @param {string|null} targetUid uid found for the e-mail (null = none)
 * @return {"denied"|"invite"|"noop"} denied = caller may not share this pet
 *   (error); invite = add targetUid to invitedIds; noop = silently do nothing
 *   (unknown e-mail, self, already owner or already invited – the response
 *   is identical to "invite", so the endpoint doesn't reveal registered e-mails)
 */
function inviteDecision(pet, callerUid, targetUid) {
  const owners = (pet && pet.ownerIds) || [];
  if (!pet || !owners.includes(callerUid)) return "denied";
  if (!targetUid || targetUid === callerUid) return "noop";
  if (owners.includes(targetUid)) return "noop";
  if (((pet.invitedIds) || []).includes(targetUid)) return "noop";
  return "invite";
}

/**
 * Whether the set of owners changed between two pet snapshots (order ignored).
 * @param {Object} before state before the write
 * @param {Object} after state after the write
 * @return {boolean} true if `ownerIds` differ as sets
 */
function ownersChanged(before, after) {
  return !sameMembers(
      (before && before.ownerIds) || [], (after && after.ownerIds) || []);
}

/**
 * Whether two uid lists hold the same members (order and duplicates ignored).
 * @param {string[]} a first list
 * @param {string[]} b second list
 * @return {boolean} true if equal as sets
 */
function sameMembers(a, b) {
  const x = new Set(a);
  const y = new Set(b);
  if (x.size !== y.size) return false;
  for (const u of x) if (!y.has(u)) return false;
  return true;
}

// ── Account deletion ─────────────────────────────────────────────────────────

/** How recent the sign-in must be for account deletion (seconds). */
const RECENT_LOGIN_SECONDS = 5 * 60;

/**
 * Whether the ID token comes from a recent sign-in – account deletion is
 * irreversible, so an unlocked phone left on a table must not be enough.
 * @param {number|undefined} authTime the token's `auth_time` (seconds)
 * @param {number} nowSeconds current time (seconds)
 * @return {boolean} true if signed in within RECENT_LOGIN_SECONDS
 */
function isRecentLogin(authTime, nowSeconds) {
  return typeof authTime === "number" &&
    nowSeconds - authTime <= RECENT_LOGIN_SECONDS;
}

/**
 * Exact Storage object path of a Firebase download URL
 * (`…/o/<url-encoded path>?alt=media&token=…`), or null. Compared exactly –
 * a substring check let a crafted photoUrl "protect" other files.
 * @param {string|undefined} url download URL
 * @return {string|null} object path, e.g. "pet_photos/uid/x.jpg"
 */
function storagePathFromUrl(url) {
  if (typeof url !== "string") return null;
  const m = url.match(/\/o\/([^?#]+)/);
  if (!m) return null;
  try {
    return decodeURIComponent(m[1]);
  } catch (e) {
    return null;
  }
}

/**
 * Storage path of a pet photo that a pet write stopped using (photo replaced
 * or removed, or the pet deleted when `after` is null), or null. Only paths
 * under pet_photos/{uid}/ where uid is one of the pet's owners – photoUrl is
 * client-writable, so a stranger could otherwise point it at someone else's
 * file (a different token defeats the "still used" URL check) and have the
 * cleanup delete it.
 * @param {Object|null} before pet data before the write
 * @param {Object|null} after pet data after the write (null = deleted)
 * @return {string|null} object path to consider for deletion
 */
function replacedPhotoPath(before, after) {
  const old = before && before.photoUrl;
  if (!old || (after && after.photoUrl === old)) return null;
  const path = storagePathFromUrl(old);
  if (!path || !path.startsWith("pet_photos/") || path.includes("..")) {
    return null;
  }
  const uploader = path.split("/")[1];
  return ((before.ownerIds) || []).includes(uploader) ? path : null;
}

/**
 * Start of every download URL the client SDK's getDownloadURL() returns for
 * this bucket (`<origin>/v0/b/<bucket>/o/`).
 * @param {string|undefined} emulatorHost FIREBASE_STORAGE_EMULATOR_HOST, if set
 * @param {string} bucket bucket name
 * @return {string} URL prefix
 */
function downloadUrlBase(emulatorHost, bucket) {
  const origin = emulatorHost ?
    `http://${emulatorHost}` : "https://firebasestorage.googleapis.com";
  return `${origin}/v0/b/${bucket}/o/`;
}

/**
 * Prefix shared by all canonical download URLs of objects whose path starts
 * with [path] (any token). A Firestore range query on it finds every pet
 * showing such a file, whatever its token – unlike an exact-URL match, which a
 * crafted token defeats.
 * @param {string} base downloadUrlBase()
 * @param {string} path object path, or a folder prefix ending with "/"
 * @return {string} URL prefix (append "?" for one exact object)
 */
function downloadUrlPrefix(base, path) {
  return base + encodeURIComponent(path);
}

/**
 * Whether [url] is a canonical download URL of exactly [path] – the only
 * kind the app writes. Anything else in photoUrl was crafted by a client and
 * must never lead to deleting a file.
 * @param {string|undefined} url the URL
 * @param {string} base downloadUrlBase()
 * @param {string} path object path
 * @return {boolean} true if canonical
 */
function isCanonicalDownloadUrl(url, base, path) {
  return typeof url === "string" &&
    url.startsWith(downloadUrlPrefix(base, path) + "?");
}

/** Co-care invitations one user may send per window. */
const INVITE_LIMIT = 20;
/** Length of the invitation rate-limit window (ms). */
const INVITE_WINDOW_MS = 24 * 60 * 60 * 1000;

/**
 * Invitation rate limit – every invitee gets a push with a sender-chosen pet
 * name, so unlimited invites would allow spamming any registered address.
 * Counts every call (also no-ops), which also slows down e-mail probing.
 * @param {{windowStart?: number, count?: number}|undefined} quota stored state
 * @param {number} nowMs current time (ms)
 * @return {{allowed: boolean, next: {windowStart: number, count: number}}}
 *   whether the call may proceed and the state to store
 */
function inviteQuota(quota, nowMs) {
  const start = quota && typeof quota.windowStart === "number" ?
    quota.windowStart : null;
  if (start === null || nowMs - start >= INVITE_WINDOW_MS) {
    return {allowed: true, next: {windowStart: nowMs, count: 1}};
  }
  const count = (quota && quota.count) || 0;
  if (count >= INVITE_LIMIT) {
    return {allowed: false, next: {windowStart: start, count}};
  }
  return {allowed: true, next: {windowStart: start, count: count + 1}};
}

/**
 * Keys of a pet's `inviters` map whose value is the given inviter e-mail –
 * the invitations a deleted user sent, to be forgotten with them.
 * @param {Object<string,string>|undefined} inviters invitee uid → e-mail
 * @param {string} email the inviter's e-mail (lowercase)
 * @return {string[]} invitee uids
 */
function invitesSentBy(inviters, email) {
  if (!email) return [];
  return Object.entries(inviters || {})
      .filter(([, v]) => String(v).toLowerCase() === email)
      .map(([k]) => k);
}

module.exports = {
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
  RECENT_LOGIN_SECONDS,
  isRecentLogin,
  storagePathFromUrl,
  invitesSentBy,
  downloadUrlBase,
  downloadUrlPrefix,
  isCanonicalDownloadUrl,
};
