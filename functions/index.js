/**
 * Cloud Functions for FurryDiary – push notifications (FCM).
 *
 * Send a notification to the other user when:
 *  - a pet is shared with them (they appear in the pet's `invitedIds`),
 *  - an event is added to a shared pet (every co-owner except the author,
 *    or only the co-owner it is assigned to),
 *  - an edit assigns an event to a co-owner.
 *
 * Device tokens are kept in the `fcmTokens` array on the user document.
 * The Admin SDK bypasses security rules, so the function can read any user's
 * tokens. Stale tokens are removed after a failed send.
 */

const {setGlobalOptions} = require("firebase-functions/v2");
const {onDocumentCreated, onDocumentDeleted, onDocumentUpdated} =
  require("firebase-functions/v2/firestore");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const {getMessaging} = require("firebase-admin/messaging");
const {getStorage} = require("firebase-admin/storage");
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
  inviteQuota,
  isRecentLogin,
  storagePathFromUrl,
  invitesSentBy,
  downloadUrlBase,
  downloadUrlPrefix,
  isCanonicalDownloadUrl,
} = require("./logic");

// Region matching the Firestore location (eur3) – minimizes latency and egress
// cost: the function and its database reads do not cross the Atlantic.
setGlobalOptions({region: "europe-west1"});

initializeApp();
const db = getFirestore();

// Android notification channel. MUST match:
//  - AppConstants.notificationChannelId (Dart, lib/core/constants/app_constants.dart)
//  - meta-data default_notification_channel_id in AndroidManifest.xml
const NOTIFICATION_CHANNEL_ID = "furry_diary_channel";

/**
 * Trigger idempotency (at-least-once delivery → possible retries).
 * Atomically "claims" an event by its unique id: `create()` on the marker
 * succeeds only once; a retry of the same event gets ALREADY_EXISTS and is
 * skipped, so the notification is not sent twice.
 * @param {string} eventId unique event id (event.id)
 * @return {Promise<boolean>} true if this is a duplicate (already handled) → skip
 */
async function alreadyHandled(eventId) {
  if (!eventId) return false;
  try {
    await db.collection("_pushDedup").doc(eventId).create({
      createdAt: FieldValue.serverTimestamp(),
      // Marker expires after 7 days (if a TTL policy is enabled on expireAt).
      expireAt: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000),
    });
    return false;
  } catch (e) {
    if (e.code === 6) return true; // 6 = ALREADY_EXISTS (gRPC)
    throw e;
  }
}

/**
 * sendToUsers for one trigger event, at most once. A failed send releases
 * the claim – otherwise a redelivery of the same event would be skipped and
 * the push lost.
 * @param {string} eventId unique event id (event.id)
 * @param {string[]} uids recipients
 * @param {(locale: string) => {title: string, body: string}} messageFor
 *   see sendToUsers
 * @param {Object<string,string>} data see sendToUsers
 */
async function sendOnce(eventId, uids, messageFor, data) {
  if (await alreadyHandled(eventId)) return;
  try {
    await sendToUsers(uids, messageFor, data);
  } catch (e) {
    if (eventId) {
      await db.collection("_pushDedup").doc(eventId).delete()
          .catch(() => {});
    }
    throw e;
  }
}

/**
 * Sends a notification to the given users, localizing the content by each
 * recipient's `locale` field (tokens grouped by language). All values in `data`
 * must be strings (an FCM requirement). Stale tokens are cleaned up.
 * @param {string[]} uids recipients
 * @param {(locale: string) => {title: string, body: string}} messageFor
 *   function returning the notification content for a given language
 * @param {Object<string,string>} data payload for in-app navigation
 */
async function sendToUsers(uids, messageFor, data) {
  const tokensByUser = {};
  const tokensByLocale = {}; // locale -> [token]
  for (const uid of uids) {
    const snap = await db.collection("users").doc(uid).get();
    const tokens = snap.get("fcmTokens") || [];
    const locale = normLocale(snap.get("locale"));
    tokensByUser[uid] = tokens;
    (tokensByLocale[locale] = tokensByLocale[locale] || []).push(...tokens);
  }

  const invalid = [];
  for (const [locale, tokens] of Object.entries(tokensByLocale)) {
    const unique = [...new Set(tokens)];
    if (unique.length === 0) continue;

    const res = await getMessaging().sendEachForMulticast({
      tokens: unique,
      notification: messageFor(locale),
      data,
      android: {
        priority: "high",
        notification: {channelId: NOTIFICATION_CHANNEL_ID},
      },
    });

    res.responses.forEach((r, i) => {
      if (!r.success) {
        const code = r.error && r.error.code;
        if (code === "messaging/registration-token-not-registered" ||
            code === "messaging/invalid-registration-token" ||
            code === "messaging/invalid-argument") {
          invalid.push(unique[i]);
        }
      }
    });
  }
  if (invalid.length === 0) return;

  for (const uid of uids) {
    const bad = (tokensByUser[uid] || []).filter((t) => invalid.includes(t));
    if (bad.length > 0) {
      await db.collection("users").doc(uid).update({
        fcmTokens: FieldValue.arrayRemove(...bad),
      });
    }
  }
}

/** Co-care invitation – a new UID in the pet's `invitedIds`. */
exports.onPetInvite = onDocumentUpdated("pets/{petId}", async (event) => {
  const before = event.data.before.data() || {};
  const after = event.data.after.data() || {};
  const added = newlyInvited(before, after);
  if (added.length === 0) return;
  await sendOnce(
    event.id,
    added,
    (locale) => inviteMessage(locale, after.name),
    {
      type: "invite",
      petId: event.params.petId,
    },
  );
});

/**
 * Co-care invitation by e-mail (callable). The e-mail → uid lookup must run
 * here: security rules don't let a regular user query other users' profiles,
 * so the old client-side lookup failed for everyone except admins.
 *
 * Responds `{ok: true}` both when the invite was added and when nothing was
 * done (unknown e-mail, already owner/invited) – no account enumeration.
 * The push itself is sent by `onPetInvite` when `invitedIds` changes.
 */
exports.invitePetCoOwner = onCall(async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign-in required.");
  // The inviter's e-mail is shown to the invitee ("x@y.pl invited you") – it
  // must be one the inviter proved to own. The app's verification gate is
  // client-side only; anyone could call this function directly.
  if (request.auth.token.email_verified !== true) {
    throw new HttpsError("failed-precondition", "email-not-verified");
  }

  const petId = request.data && request.data.petId;
  const email = String((request.data && request.data.email) || "")
      .trim().toLowerCase();
  if (typeof petId !== "string" || !petId || !email.includes("@")) {
    throw new HttpsError("invalid-argument", "petId and email are required.");
  }

  // Rate limit per caller (server-only collection, rules deny all access).
  const quotaRef = db.collection("_inviteQuota").doc(uid);
  const allowed = await db.runTransaction(async (tx) => {
    const snap = await tx.get(quotaRef);
    const {allowed, next} =
      inviteQuota(snap.exists ? snap.data() : undefined, Date.now());
    if (allowed) tx.set(quotaRef, next);
    return allowed;
  });
  if (!allowed) {
    throw new HttpsError("resource-exhausted", "too-many-invites");
  }

  const petRef = db.collection("pets").doc(petId);
  // Look up in Firebase Auth, NOT the `email` field of /users – that field is
  // client-writable, so an attacker could set it to the victim's address and
  // receive the victim's invitation. Auth e-mails are unique and owned; an
  // unverified address is treated as unknown.
  let targetUid = null;
  try {
    const user = await getAuth().getUserByEmail(email);
    if (user.emailVerified) targetUid = user.uid;
  } catch (e) {
    if (e.code !== "auth/user-not-found") throw e;
  }

  // Transaction: the decision and the write see the same pet state.
  await db.runTransaction(async (tx) => {
    const pet = await tx.get(petRef);
    const decision =
      inviteDecision(pet.exists ? pet.data() : null, uid, targetUid);
    if (decision === "denied") {
      throw new HttpsError("permission-denied", "Not an owner of this pet.");
    }
    if (decision === "invite") {
      tx.update(petRef, {
        invitedIds: FieldValue.arrayUnion(targetUid),
        // Shown to the invitee ("x@y.pl invited you…"); server-only field.
        [`inviters.${targetUid}`]: (request.auth.token.email || "").toLowerCase(),
      });
    }
  });
  return {ok: true};
});

/**
 * Keeps `events.viewerIds` equal to the pet's `ownerIds` whenever the owners
 * change (accepted invite, someone left). The client also updates viewerIds
 * itself for immediacy, but that is best-effort (a partial batch, an app
 * killed mid-way); this makes the denormalized field converge on the server.
 *
 * Also keeps the owners' e-mails (`pets/{petId}/private/owners`) – best
 * effort, after the access sync, which it must never break. Pets shared
 * before the e-mails existed (or with a changed e-mail) are refreshed by the
 * `refreshPetOwnerEmails` callable the app calls when it shows the assignee.
 */
exports.onPetOwnersChanged = onDocumentUpdated("pets/{petId}", async (event) => {
  const before = event.data.before.data() || {};
  const after = event.data.after.data() || {};
  if (!ownersChanged(before, after)) return;

  // Owners are read from the pet doc, not taken from the trigger payload:
  // invocations for two quick changes (accept, then leave) can finish out of
  // order, and the older payload written last would give a departed owner
  // access to the events again (or hide them from a new owner). Re-checking
  // after the writes makes the last finisher converge on the current owners.
  const petRef = db.collection("pets").doc(event.params.petId);
  let synced = null;
  for (let attempt = 0; attempt < 5; attempt++) {
    const pet = await petRef.get();
    if (!pet.exists) return; // onPetDeleted removes the events
    const owners = pet.get("ownerIds") || [];
    if (synced && sameMembers(synced, owners)) break;
    await syncViewerIds(event.params.petId, owners);
    synced = owners;
  }

  try {
    await syncOwnerEmails(petRef, synced);
  } catch (e) {
    console.warn(`owner e-mails of ${event.params.petId} not synced`, e);
  }
});

/**
 * Re-reads the owners' e-mails of a pet the caller owns (callable). The app
 * calls it once per session when it shows a shared pet's assignee: fills in
 * pets shared before the e-mails existed and picks up a changed e-mail,
 * without a function run on every pet update.
 */
exports.refreshPetOwnerEmails = onCall(async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign-in required.");
  const petId = request.data && request.data.petId;
  if (typeof petId !== "string" || !petId) {
    throw new HttpsError("invalid-argument", "petId is required.");
  }
  const petRef = db.collection("pets").doc(petId);
  const pet = await petRef.get();
  const owners = (pet.exists && pet.get("ownerIds")) || [];
  if (!owners.includes(uid)) {
    throw new HttpsError("permission-denied", "Not an owner of this pet.");
  }
  await syncOwnerEmails(petRef, owners);
  return {ok: true};
});

/**
 * Writes the owners' e-mails (uid → e-mail from Firebase Auth, not the
 * client-writable `/users.email`) to `pets/{petId}/private/owners` – the app
 * names co-owners with it (the event's assignee), and clients can't read
 * other users' profiles. A separate document because the pet itself is
 * readable by pending invitees too; rules let only owners read this one.
 * Removed when the pet is no longer shared.
 * @param {FirebaseFirestore.DocumentReference} petRef the pet
 * @param {string[]} owners its owners, as just read
 */
async function syncOwnerEmails(petRef, owners) {
  // Auth is called outside the transaction (a retry would repeat it); the
  // transaction then writes only if the owners are still the same, so an
  // older invocation finishing last can't overwrite a newer map.
  const emails = owners.length > 1 ?
    ownerEmailsMap(owners,
        (await getAuth().getUsers(owners.map((uid) => ({uid})))).users) :
    null;
  const ref = petRef.collection("private").doc("owners");
  await db.runTransaction(async (tx) => {
    const now = await tx.get(petRef);
    if (!now.exists || !sameMembers(now.get("ownerIds") || [], owners)) return;
    const current = await tx.get(ref);
    if (emails === null) {
      if (current.exists) tx.delete(ref);
    } else if (!sameEmails(current.get("emails"), emails)) {
      tx.set(ref, {emails});
    }
  });
}

/**
 * Sets `viewerIds` of all the pet's events to `owners` (where it differs),
 * and hands events back to everyone when their assignee no longer counts
 * (`keepsAssignee`): someone who left (nobody would be reminded) or the only
 * owner left (the app hides the field, and a later co-owner would silently
 * never be reminded).
 * @param {string} petId the pet
 * @param {string[]} owners its current ownerIds
 */
async function syncViewerIds(petId, owners) {
  const snap = await db.collection("events")
      .where("petId", "==", petId).get();
  let batch = db.batch();
  let count = 0;
  for (const doc of snap.docs) {
    const update = {};
    if (!sameMembers(doc.get("viewerIds") || [], owners)) {
      update.viewerIds = owners;
    }
    const assignee = doc.get("assigneeId");
    if (assignee && !keepsAssignee(assignee, owners)) update.assigneeId = null;
    if (Object.keys(update).length === 0) continue;
    batch.update(doc.ref, update);
    if (++count === 450) {
      await batch.commit();
      batch = db.batch();
      count = 0;
    }
  }
  if (count > 0) await batch.commit();
}

/** New event on a shared pet – notify co-owners other than the author. */
exports.onEventCreated = onDocumentCreated("events/{eventId}", async (event) => {
  const data = event.data.data() || {};
  if (!data.petId) return; // private event – we notify no one

  // The source of truth for recipients is the pet's ownerIds read from the DB,
  // NOT the event's viewerIds (written by the client – it could be spoofed).
  let pet;
  try {
    pet = await db.collection("pets").doc(data.petId).get();
  } catch (e) {
    return;
  }
  if (!pet.exists) return;

  const ownerIds = pet.get("ownerIds") || [];
  const recipients = eventRecipients(data, ownerIds);
  if (recipients.length === 0) return;

  const petName = pet.get("name");
  const assigned = announcedAsAssigned(data, recipients);

  await sendOnce(
    event.id,
    recipients,
    (locale) => assigned ?
      assignedMessage(locale, petName) : eventMessage(locale, petName),
    {
      type: "event",
      petId: data.petId,
      eventId: event.params.eventId,
    },
  );
});

/** An edit assigned an event to a co-owner – tell them. */
exports.onEventAssigned = onDocumentUpdated("events/{eventId}",
    async (event) => {
      const before = event.data.before.data() || {};
      const after = event.data.after.data() || {};
      // Cheap pre-check before reading the pet (most updates are ticks).
      if (!after.petId || !after.assigneeId ||
          before.assigneeId === after.assigneeId) return;

      let pet;
      try {
        pet = await db.collection("pets").doc(after.petId).get();
      } catch (e) {
        return;
      }
      if (!pet.exists) return;
      const recipient =
        assignmentRecipient(before, after, pet.get("ownerIds") || []);
      if (!recipient) return;

      const petName = pet.get("name");
      await sendOnce(
          event.id,
          [recipient],
          (locale) => assignedMessage(locale, petName),
          {
            type: "event",
            petId: after.petId,
            eventId: event.params.eventId,
          },
      );
    });

/**
 * Safety net: after a pet is deleted, removes its events and weights.
 * The client (`deletePet`) usually does this itself, but this function cleans
 * up leftovers from any deletion path (admin, modified client) so that orphaned
 * events do not break co-owners' `watchAllVisible` stream.
 */
exports.onPetDeleted = onDocumentDeleted("pets/{petId}", async (event) => {
  await deletePetData(event.params.petId);
  const before = event.data && event.data.data();
  await deletePhotoIfUnused(before && before.photoUrl,
      replacedPhotoPath(before, null));
});

/**
 * A pet's photo was replaced or removed – delete the old file. The client
 * can't do it reliably: storage rules let only the uploader delete, and a
 * co-owner may be the one changing the photo.
 */
exports.onPetPhotoChanged = onDocumentUpdated("pets/{petId}", async (event) => {
  const before = event.data.before.data() || {};
  const after = event.data.after.data() || {};
  await deletePhotoIfUnused(before.photoUrl, replacedPhotoPath(before, after));
});

/** Start of the download URLs of this project's bucket. */
function photoUrlBase() {
  return downloadUrlBase(process.env.FIREBASE_STORAGE_EMULATOR_HOST,
      getStorage().bucket().name);
}

/**
 * Object paths under [prefix] that some pet shows as its photo, whatever the
 * token – the range query matches the URL only up to the token.
 * @param {string} base photoUrlBase()
 * @param {string} prefix object path or folder prefix
 * @return {Promise<Set<string>>} paths in use
 */
async function photosInUse(base, prefix) {
  const start = downloadUrlPrefix(base, prefix);
  const snap = await db.collection("pets")
      .where("photoUrl", ">=", start)
      .where("photoUrl", "<", start + "")
      .select("photoUrl").get();
  const paths = new Set();
  for (const doc of snap.docs) {
    const path = storagePathFromUrl(doc.get("photoUrl"));
    if (path) paths.add(path);
  }
  return paths;
}

/**
 * Deletes a pet photo unless another pet still shows it. Best-effort: a
 * leftover file is only wasted storage, so errors are logged, not thrown
 * (a throw would make the trigger retry forever).
 * Only a canonical download URL can lead to a deletion, and "still shown" is
 * checked by object path, not by the whole URL – otherwise a co-owner could
 * set a crafted token for another owner's file and then clear it.
 * @param {string|undefined} url the photo's download URL
 * @param {string|null} path its storage path (from replacedPhotoPath)
 */
async function deletePhotoIfUnused(url, path) {
  if (!url || !path) return;
  try {
    const base = photoUrlBase();
    if (!isCanonicalDownloadUrl(url, base, path)) return;
    if ((await photosInUse(base, path)).has(path)) return;
    await getStorage().bucket().file(path).delete({ignoreNotFound: true});
  } catch (e) {
    console.warn(`photo cleanup failed for ${path}`, e);
  }
}

/**
 * Deletes the documents of a query in batches of ≤450 (batch limit is 500).
 * @param {FirebaseFirestore.Query} query documents to delete
 */
async function deleteQuery(query) {
  const snap = await query.get();
  let batch = db.batch();
  let count = 0;
  for (const doc of snap.docs) {
    batch.delete(doc.ref);
    if (++count === 450) {
      await batch.commit();
      batch = db.batch();
      count = 0;
    }
  }
  if (count > 0) await batch.commit();
}

/**
 * Removes a pet's events, weights and private subcollection (owners' e-mails).
 * @param {string} petId the pet
 */
async function deletePetData(petId) {
  for (const col of ["events", "weights"]) {
    await deleteQuery(db.collection(col).where("petId", "==", petId));
  }
  await db.recursiveDelete(
      db.collection("pets").doc(petId).collection("private"));
}

/**
 * Deletes the caller's account and data (callable; Google Play requires
 * in-app account deletion). Runs with the Admin SDK so it can remove
 * everything in one go, including the append-only auth log (see
 * deleteUserAndData).
 */
exports.deleteAccount = onCall(async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign-in required.");
  // Irreversible – require a fresh sign-in (the app re-authenticates first).
  if (!isRecentLogin(request.auth.token.auth_time, Date.now() / 1000)) {
    throw new HttpsError("failed-precondition", "recent-login-required");
  }
  await deleteUserAndData(uid,
      String(request.auth.token.email || "").toLowerCase());
  return {ok: true};
});

/**
 * Deletes another user's account and data (callable, admin panel). Same
 * cleanup as deleteAccount – the client can't do it: the auth log is
 * append-only even for admins, and the Auth user needs the Admin SDK.
 */
exports.adminDeleteUser = onCall(async (request) => {
  const caller = request.auth && request.auth.uid;
  if (!caller) throw new HttpsError("unauthenticated", "Sign-in required.");
  const profile = await db.collection("users").doc(caller).get();
  if (!profile.exists || profile.get("role") !== "admin") {
    throw new HttpsError("permission-denied", "Admins only.");
  }
  const uid = request.data && request.data.uid;
  if (typeof uid !== "string" || !uid || uid.includes("/")) {
    throw new HttpsError("invalid-argument", "uid required.");
  }
  if (uid === caller) {
    throw new HttpsError("failed-precondition", "Use deleteAccount.");
  }
  let email = "";
  try {
    email = String((await getAuth().getUser(uid)).email || "").toLowerCase();
  } catch (e) {
    if (e.code !== "auth/user-not-found") throw e; // retry after a partial run
  }
  await deleteUserAndData(uid, email);
  return {ok: true};
});

/**
 * Deletes a user's account and data:
 * - pets the user owns alone, with events, weights and photos,
 * - the user's membership in shared pets (those stay with the other
 *   owners; onPetOwnersChanged then drops the user from viewerIds),
 * - pending invites to the user, the user's personal events,
 * - the profile with its subcollections, photos no remaining pet uses,
 * - finally the Firebase Auth user.
 * Idempotent: a failed run can simply be retried (Auth is deleted last).
 * @param {string} uid the user
 * @param {string} email the user's e-mail (lowercase, "" if unknown)
 */
async function deleteUserAndData(uid, email) {
  const pets = db.collection("pets");
  const [owned, invited] = await Promise.all([
    pets.where("ownerIds", "array-contains", uid).get(),
    pets.where("invitedIds", "array-contains", uid).get(),
  ]);

  // Per pet, decide inside a transaction on fresh data: an invite accepted or
  // a co-owner leaving in the meantime must not lead to deleting a pet that
  // now has other owners, or to an orphaned pet with no owners at all.
  const deletedPets = new Set();
  for (const doc of owned.docs) {
    const deleted = await db.runTransaction(async (tx) => {
      const snap = await tx.get(doc.ref);
      const owners = (snap.exists && snap.get("ownerIds")) || [];
      if (!owners.includes(uid)) return false;
      if (owners.every((o) => o === uid)) {
        tx.delete(doc.ref); // nobody can accept an invite to it any more
        return true;
      }
      const update = {ownerIds: FieldValue.arrayRemove(uid)};
      for (const invitee of invitesSentBy(snap.get("inviters"), email)) {
        update[`inviters.${invitee}`] = FieldValue.delete();
      }
      tx.update(doc.ref, update);
      return false;
    });
    if (deleted) {
      deletedPets.add(doc.id);
      await deletePetData(doc.id);
    }
  }
  for (const doc of invited.docs) {
    await doc.ref.update({
      invitedIds: FieldValue.arrayRemove(uid),
      [`inviters.${uid}`]: FieldValue.delete(),
    });
  }
  await deleteQuery(db.collection("events")
      .where("userId", "==", uid).where("petId", "==", null));

  // Photos: keep only files a remaining pet still points at (exact object
  // path) – any pet, also one the user left earlier. Best-effort – a storage
  // hiccup must not leave a half-deleted account behind.
  try {
    const prefix = `pet_photos/${uid}/`;
    const keep = await photosInUse(photoUrlBase(), prefix);
    // Also the pets that remain from the queries above, whatever their URL
    // looks like (photosInUse matches only canonical ones) – from the
    // snapshots already read, no extra reads.
    for (const doc of [...owned.docs, ...invited.docs]) {
      if (deletedPets.has(doc.id)) continue;
      const path = storagePathFromUrl(doc.get("photoUrl"));
      if (path) keep.add(path);
    }
    const [files] = await getStorage().bucket().getFiles({prefix});
    for (const file of files) {
      if (!keep.has(file.name)) await file.delete({ignoreNotFound: true});
    }
  } catch (e) {
    console.warn(`deleteAccount: photo cleanup failed for ${uid}`, e);
  }

  // Tombstone BEFORE removing the profile: the rules refuse to recreate
  // users/{uid} (or its auth log) for a deleted uid – a still-open app
  // session would otherwise write the profile back while its token is valid.
  const tombstone = db.collection("deletedUsers").doc(uid);
  await tombstone.set({deletedAt: FieldValue.serverTimestamp()});
  try {
    await db.recursiveDelete(db.collection("users").doc(uid));
    await getAuth().deleteUser(uid);
  } catch (e) {
    if (e.code === "auth/user-not-found") return;
    // The account still exists: without its profile and with the tombstone
    // the app could never recreate it – the user would be locked out until
    // a retry succeeds. Drop the tombstone; a retry writes it again.
    await tombstone.delete().catch(() => {});
    throw e;
  }
}
