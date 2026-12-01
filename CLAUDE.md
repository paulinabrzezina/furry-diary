# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
# Dependencies
flutter pub get

# Code generation (Riverpod annotations → .g.dart files)
dart run build_runner build --delete-conflicting-outputs
dart run build_runner watch --delete-conflicting-outputs  # during development

# Localization (after editing app_en.arb or app_pl.arb; config is read from l10n.yaml)
flutter gen-l10n

# Run
flutter run

# Run against local emulators with demo data (debug only, never touches prod)
firebase emulators:start --project demo-furrydiary --only auth,firestore,functions,storage
node firestore-tests/seed-emulator.mjs          # ala@demo.pl / bob@demo.pl, password secret123
flutter run --dart-define=USE_EMULATORS=true    # Android emulator; add --dart-define=EMULATOR_HOST=<pc-ip> for a phone

# Release build (obfuscation + split-debug-info + Crashlytics symbol upload).
# Always use this for Play uploads, never a plain `flutter build`.
./build_release.sh

# Tests (Flutter)
flutter test

# Cloud Functions: install deps, test, deploy (run from repo root)
cd functions && npm install        # first time only
cd functions && npm test           # pure-logic unit tests via node:test
firebase deploy --only functions   # requires Blaze plan

# Security-rules + end-to-end sharing tests (needs Java for the emulators).
# demo- project: runs entirely locally, never touches the real Firebase project.
cd firestore-tests && npm install  # first time only
firebase emulators:exec --project demo-furrydiary --only auth,firestore,functions,storage "npm --prefix firestore-tests test"
```

Flutter tests live under `test/` (unit tests for repositories/services using `fake_cloud_firestore` + `firebase_auth_mocks` + `mocktail`, plus widget tests); run with `flutter test`. Cloud Functions' pure recipient-selection logic is extracted to `functions/logic.js` and tested with the built-in Node runner (`functions/test/*.test.js`, no extra deps). Lint runs via standard `flutter analyze`.

## Release process (Google Play, production)

The app has production access (approved 2026-11). Closed testers get the highest versionCode available to them on any track, so they don't need separate uploads.

1. Bump `version: <name>+<code>` in `pubspec.yaml` – the `+code` is the Android `versionCode` and must exceed every build already uploaded to Play Console, on any track (ask the user for the last uploaded code if unsure).
2. `flutter analyze` + `flutter test` (+ `functions` and `firestore-tests` when the backend or rules changed), then `./build_release.sh` → `build/app/outputs/bundle/release/app-release.aab`.
3. Commit the release state (incl. the version bump) and deploy the backend first if the release depends on it (`firebase deploy`) – the new app must not reach users before the functions/rules it needs.
4. Play Console → Test and release → Production → Create new release → upload the `.aab` (or promote a tested closed-testing release), add release notes in pl-PL and en-US, review, then send for review. Every production update goes through Google's review (hours to days). Optionally use a staged rollout (a percentage of users).
5. Forced update (optional): only **after** the release is approved, live **and rolled out to 100 %**, set Admin panel → Minimum version code to the new `versionCode`. Setting it earlier (or during a staged rollout) locks users out on the "Update required" screen with nothing to update to.

Backend (`functions/`, rules) deploys separately via `firebase deploy`.

## Conventions

All code and code comments are written in **English** (identifiers, comments, log/exception strings). Only user-facing text is localized — via the ARB files (`app_pl.arb` default + `app_en.arb`), never hardcoded in widgets.

## Architecture

### Feature modules with clean layers

Each feature under `lib/features/` follows: `data/` (repositories + providers) → `domain/` (models) → `presentation/` (screens/widgets). Repositories are interface-based (`IPetRepository`, `IEventRepository`) with Firebase implementations.

### State management: Riverpod annotation-based

All providers live in `.dart` files with a matching `.g.dart` generated counterpart. Use `@riverpod` annotation; run `build_runner` after adding or modifying providers. Key global providers are in `lib/core/providers/`:

- `authUserProvider` — Firebase Auth stream
- `currentUserProfileProvider` — Firestore `/users/{uid}` doc stream
- `onboardingDoneProvider` — SharedPreferences flag
- `localeProvider` — StateProvider, synced to SharedPreferences

### Navigation: GoRouter with auth/onboarding redirect chain

`lib/core/router/app_router.dart` defines all routes as constants in `AppRoutes`. The redirect guard enforces:

**Splash (5 s min) → Email verification (if needed) → Onboarding (first launch, skipped when the account already has pets) → Home**

Admin routes are gated on `profile.isAdmin` in both the redirect logic and Firestore security rules. A `StatefulShellRoute.indexedStack` wraps the four main tabs (home, pets, calendar, settings) — tabs stay alive between switches — with a persistent bottom nav + center FAB defined in `lib/core/widgets/main_shell.dart`. Pushed screens use `_slidePage` (slide, 280 ms forward, 220 ms back); the shell is entered with `_fadePage`. Both paint the app gradient behind the page, because Scaffolds are transparent — never use a plain `MaterialPage`/`builder:` for a top-level route or the background flashes empty during the transition.

### Recurring events: client-side virtual generation

Recurrence is handled entirely in-memory to minimize Firestore reads:

- A **template** document is stored once (`isTemplate=true`).
- **Virtual occurrences** for 14-day windows are generated via `generateVirtualEvents()` in the calendar providers.
- Completion is tracked via `recurrenceCompletions` (list of `YYYY-MM-DD` strings on the template doc); skipped dates go in `recurrenceExceptions`.
- Two recurrence types: `fixed` (repeats from original template date) and `afterDone` (repeats from completion moment).
- After marking a virtual event done, the template's local notification reminder is rescheduled to the next occurrence.
- Editing a series' time or rule (`updateEvent` → `_reshapedSeries`): done doses that would move or no longer fit become done one-off events (history) and the template records them in `seriesHistory` (id → time). Only values changed in the form count – a form opened before a co-owner's change must not undo it. Deleting offers three options everywhere (occurrence screen and the series' edit form, which gets the occurrence as `?at=`): this occurrence (an exception), from here (`recurrence.endDate` + history from that moment; day-based series store midnight of the previous day = "through that whole day", like the picker, hourly ones an exact cut-off) and the whole series (template + all its history). Hourly occurrence keys are `YYYY-MM-DDTHH:MM`; the second instance of the hour repeated when DST ends gets a `b` suffix (`occurrenceKey` / `dateTimeFromKey`), otherwise one tick marked both doses. Day windows end at the next midnight (`DateTime(y, m, d + 1)`), never `+ Duration(days: 1)` (DST days are 23/25 h); day counts use `AppDateUtils.daysBetween`.

### Event form details

- **One time picker**: every time field uses `showWheelTimePicker` (`lib/shared/widgets/time_picker.dart`, 24 h wheel in a bottom sheet) – the form, "done earlier" and correcting the completion time. Don't use `showTimePicker`.
- **Already done** (new events only): `addEvent(isDone: true, doneAt:)` – a one-off/afterDone event is saved done (an afterDone series also gets its next occurrence, linked via `nextOccurrenceId` like a tick), a fixed series gets its first occurrence in `recurrenceCompletions`. A future date/time snaps to now when switched on; a done one-off event saves no reminder (the field is hidden).
- **Vet visit details** (`visitReason`, `recommendations`, `medicationsGiven`, `proceduresPerformed`; type `vet` only, saved `null` for other types, not offered on a fixed series): copied into split-off history doses, but not into the next occurrence of an afterDone series (they belong to the visit that happened). The pet screen's history lists medications and procedures under the visit (`AppEventTile.showVisitDetails`).
- **Vet clinic** (`events.clinic`, type `vet` only): the field suggests names only – the admin clinic database first, then the user's remembered clinics (`/users/{uid}.vetClinics`, `arrayUnion` on every save of a vet visit, best-effort and not awaited), then clinics in recent events. The clinic database is its own feature (`lib/features/clinics/`, collection `/clinics`, Admin panel → "Vet clinics" – not part of the products database): name, street (`formatStreet` adds "ul." unless a street type was typed), postal code (00-000, a narrow field), city, phone (`formatPhone`), normalized on save; rules: signed-in users read, admins write (deploy the rules before an app that reads it). The event screen shows the matching clinic's (`normalizeProductName`) address and phone as plain text with "Get directions" (`directionsUri` → Google Maps `maps/dir/?api=1&destination=`, no API key) and "Call" (`tel:`, the manifest `<queries>` has DIAL) buttons. The next afterDone occurrence keeps the clinic.
- **Copy event**: the edit form's copy action `pushReplacement`s `AppRoutes.eventAdd` with what the form shows (unsaved edits included) as `extra` (`EventFormScreen.copyFrom`) – a new event, date included; a series copied unchanged starts at the opened (or next) occurrence instead of the original start. "Already done" switched off restores the date/time it moved to now.

### Firestore layout

```
/users/{uid}/           # profile, notifications, authLog
/pets/{petId}/          # ownerIds[] (owners) + invitedIds[] (pending invites)
/events/{eventId}       # shared top-level; petId? + userId (creator) + viewerIds[]
/weights/{weightId}     # shared top-level; petId + userId (creator)
/clinics/{clinicId}     # vet clinic database (admin writes, everyone reads)
```

**Events and weights are shared top-level collections**, not per-user. Access is authorized by the pet document in security rules (`uid in pets/{petId}.ownerIds`), so every co-owner can read **and edit/complete/delete** a pet's events and weights. Personal events (no `petId`) are authorized by `userId`. Rules also validate the fields the app casts (`validEventFields`: `title` string, `dateTime` timestamp, bool flags; `validWeightFields`: `weight` number > 0 (rejects NaN), `date` timestamp) – one malformed doc would break every co-owner's stream. A pet event can be deleted by an owner of the pet; `viewerIds` counts only for an orphan whose pet is gone (someone who left must not delete via a stale entry). The `deletedUsers/{uid}` tombstone also blocks creating pets, events, weights and profile subcollections.

- `events.viewerIds[]` mirrors the pet's `ownerIds` (or `[userId]` for personal events). It is a **query helper only** — `watchRecentVisible()` (`viewerIds arrayContains uid`, last 90 days + future; home, reminders, calendar sync), `watchTemplates()` (all series templates) and `watchEventsForMonth()` (calendar) query by it; `watchEventsForPet()` queries by `petId`. Upcoming/overdue/series occurrences are derived client-side, against `clockProvider` (`lib/core/providers/clock_provider.dart`, refreshed every minute and on resume) so the home lists don't go stale while the app stays open. Authority is always the pet doc, so a freshly-accepted owner can read immediately even if `viewerIds` is briefly stale.
- Weights query by `petId` only (one pet per query → rules authorize the whole result set), so they need no `viewerIds`.

**Assignee** (`events.assigneeId`): for a pet with several owners the event form shows an "Assign to" field (`null` = all owners, the default and every older event); the event screen shows "Assigned to: …". Only the assignee gets the local reminder (`computeReminders`) and the Google Calendar entry (`computeCalendarEntries`) – both filter with `assignedTo(uid, pets)` (`events/domain/assignment.dart`), which treats an assignee who has left the pet as "everyone". The form, the event screen (`assigneeLabel`), the repository, the reminders, the calendar and the server (`keepsAssignee` in `functions/logic.js`) share one rule, `effectiveAssignee` / `effectiveAssigneeAmong`: an assignment counts only for a pet with several owners that include the assignee. The form saves exactly what it shows (a single-owner pet saves `null`, so a hidden assignment can't silently keep a future co-owner from being reminded). `ReminderSync` waits for the pets as well as the events – without them an event assigned to someone who left would remind nobody. The repository (`_audienceFor`, reads the pet doc once per save) applies the same rule and rewrites `assigneeId` whenever `petId` changes; it asks for notification permission only when the caller is reminded (not for an event assigned to someone else); `markAsDone` gives the next after-done occurrence the assignee read in its transaction, not the screen's copy. Rules require `assigneeId` ∈ the pet's `ownerIds` (checked only when `assigneeId`/`petId` change, so a stale one never blocks ticking the event off) and `assignedBy == caller` whenever `assigneeId` or `assignedBy` changes (on create too, if present). `assignedBy` is written when someone picks the assignee (create or change) – not on the next occurrence of an after-done series, which only inherits it. Server side: `onEventCreated` pushes only to the assignee (if not the creator) – "a task was assigned to you" when `assignedBy` is set, otherwise the ordinary new-event text; `onEventAssigned` pushes "assigned to you" on a reassignment (not to someone who assigned it to themselves) – it fires on every event update (Firestore triggers can't filter by field) and returns before any read unless `assigneeId` changed; `onPetOwnersChanged` resets `assigneeId` of owners who left and of the last remaining owner. In a shared Google calendar an entry assigned to me alone is `CalendarEntry.exclusive`: reconcile keeps only its own copy and deletes other owners' copies of it (nobody else wants it; their devices are deleting them anyway, and one that no longer syncs would leave a permanent duplicate) – deferring to such a copy could leave the calendar with none after a reassignment. Co-owners are named by `pets/{petId}/private/owners` (`emails`: uid → e-mail from Firebase Auth, `""` if none), written only by the server – by `onPetOwnersChanged` after an owner change (best-effort, after the viewerIds sync, which it must never break), and by the `refreshPetOwnerEmails` callable, which `petOwnerEmailsProvider` calls once per pet per signed-in user and app session (backfills pets shared before the document existed, picks up a changed e-mail). Removed when the pet is no longer shared, deleted with the pet. A separate document because pending invitees can read the pet doc; rules let only owners read it. Clients can't read other users' profiles. Until it exists the picker says "Co-owner".

**Pet sharing** is a *pending invitation*: `sharePet` calls the `invitePetCoOwner` callable Cloud Function, which looks the e-mail up server-side in Firebase Auth (`getUserByEmail`, verified only — never the client-writable `/users.email`; rules forbid clients from querying `/users` anyway) and adds the UID to `invitedIds`, answering identically whether or not the e-mail exists. `updatePet` never writes `userId`/`ownerIds`/`invitedIds`. The pet does not appear for the invitee until they accept. `MainShell` watches `pendingInvitesProvider` (pets where `invitedIds` contains me) and shows an accept/decline dialog. `acceptInvite` moves the UID `invitedIds → ownerIds` and adds it to the pet's events' `viewerIds` (best-effort; the `onPetOwnersChanged` function re-syncs `viewerIds = ownerIds` server-side on every owner change); `leavePet` reverses it – in the same batch as the `ownerIds` change, setting `viewerIds` to the remaining owners (not arrayRemove: a stale entry would fail the rules), so a rejected leave leaves the events untouched; the last owner can't leave (checked before any write). `deletePet`/`leavePet`/`acceptInvite` don't await each batch's server ack before issuing the next write (offline the acks never come). The events update rule allows writes that touch neither `petId` nor `viewerIds` even if `viewerIds` is stale. Clients can only shrink `ownerIds`/`invitedIds` (invites go through the function) and never write `inviters` (invitee uid → inviter e-mail, set by `invitePetCoOwner` and shown in the invite dialog). Deleting a shared pet offers "leave only" vs "delete for everyone".

**Account deletion** (Settings → Delete account; required by Google Play): `AuthRepository.deleteAccount` drops the FCM token, then calls the `deleteAccount` callable (Admin SDK). The function deletes sole-owned pets with their events, weights and photos, removes the user from shared pets (they stay with the other owners) and from pending invites, deletes personal events, `/users/{uid}` recursively and photos no remaining pet references, and deletes the Auth user last (idempotent, safe to retry). It requires a sign-in at most 5 min old (the client re-authenticates: password in the dialog, or Google), decides delete-vs-leave per pet in a transaction, keeps only photos some pet still references by object path (any pet – also one the user left earlier; found with a range query on the canonical download-URL prefix, so the token doesn't matter), forgets `inviters` entries the user sent, and writes a `deletedUsers/{uid}` tombstone that the rules use to block re-creating the profile/auth log with the still-valid token. The admin panel's "Delete user" runs the same cleanup through the `adminDeleteUser` callable (`deleteUserAndData`; caller must have `role == 'admin'`, can't target itself) – never delete users client-side (the auth log is append-only even for admins). `onPetPhotoChanged`/`onPetDeleted` delete an old photo only if its URL is the canonical download URL of that path and no pet shows that path with any token – a co-owner can't get another owner's file deleted with a crafted token. Covered by `firestore-tests/account-deletion.e2e.test.js`.

A one-time `MigrationService` (triggered on splash via `dataMigrationProvider`) moves legacy `/users/{uid}/events` and `/users/{uid}/weights` into the shared collections, guarded by the `dataMigratedV2` flag on the user doc.

### Local notifications

`NotificationService` is a singleton. Notification IDs are derived deterministically from `uuid.hashCode & 0x7FFFFFFF`. Constants (collection names, storage paths, channel IDs) live in `lib/core/constants/app_constants.dart`.

Local reminders are reconciled per device by `ReminderSync` (`lib/features/events/data/reminder_sync.dart`, kept alive from `app.dart`): from the visible event streams it computes the 50 nearest reminders (regular events + the occurrences of the next 7 days, at most 7, of each fixed template — including co-owners' events; the first keeps the template's id, the others get `reminderIdFor('<templateId>@<occurrenceKey>')`, so a dismissed reminder isn't the last one until the app is opened), schedules missing/changed ones without a permission prompt, cancels the rest, and cancels everything on sign-out. It also removes notifications already shown in the tray whose route points at something done since (`isDoneEventRoute`: a done event or a completed/removed occurrence) – before reading the pending ones, because cancelling a template's id also cancels its next occurrence's reminder, which is then rescheduled. The repository does NOT schedule — it only calls `ensurePermission()` when a reminder is set; the Firestore snapshot of the write triggers the sync. Android needs `ScheduledNotificationReceiver` in the manifest and the Gson ProGuard rules, otherwise scheduled notifications silently never fire in release builds. Tapping a reminder routes to its payload (`ReminderSpec.route`): `/events/:id` for regular events, and `/events/:id?at=<ISO occurrence>` for the next occurrence of a series template. `EventDetailScreen.occurrenceAt` then shows that occurrence, so marking it done writes `recurrenceCompletions` (what the calendar reads) instead of completing the bare template; a template opened without `at` (reminders scheduled by older versions) falls back to the next due occurrence. Keep the `at` parameter – dropping it brings back the "done from a reminder doesn't show in the calendar" bug.

### Push notifications (FCM + Cloud Functions)

Cross-user, works-while-app-closed notifications use Firebase Cloud Messaging driven by Cloud Functions (`functions/index.js`, 2nd gen, Node 22, firebase-functions v7):

- `FcmService` (`lib/core/services/fcm_service.dart`) registers the device token into the `fcmTokens` array on `/users/{uid}` after login, removes it on `signOut`, shows foreground messages via `NotificationService`, and routes notification taps to `/pets/:petId` or `/events/:eventId` via `_openFromNotification` in `app.dart` (pushes, and waits for the splash to finish on a cold start). Firebase deps are lazy getters so the singleton stays unit-test friendly.
- `onPetInvite` fires on a new UID in a pet's `invitedIds` → pushes to the invitee. `onEventCreated` fires on a shared-pet event → pushes to `viewerIds` minus the creator. Invalid tokens are pruned on send failure.
- The Android background channel is set via `default_notification_channel_id` meta-data in `AndroidManifest.xml`. Deploy with `firebase deploy --only functions` (requires Blaze plan). No Firestore rules change needed — tokens live on the user's own doc.

### Google Calendar sync (device calendar)

Optional, per device: Settings → Google Calendar (`CalendarSyncRow`) asks for calendar permission (`READ/WRITE_CALENDAR` in the manifest) and lets the user pick a writable device calendar; Android syncs a Google account's calendar to Google Calendar. No Google Calendar API / OAuth (that would need Google's app verification). Code in `lib/features/calendar_sync/`:

- `CalendarGateway` wraps the `device_calendar` plugin (interface, faked in tests).
- `computeCalendarEntries` builds the wanted entries from the **visible** events (own + co-owned pets → every co-owner's calendar gets them): regular events from today up to 366 days, series occurrences up to 60 days / max 30 per series (the window moves on each sync; `calendarSyncProvider` is invalidated on app resume). Title `🐾 <pet> – <title>`, 30-min duration.
- `reconcileCalendar` works only from what the calendar contains, identified by a marker line at the end of the description: `FurryDiary #fd <key> <owner> <tag>` (key = event id or `<templateId>@<occurrenceKey>`; owner = FNV hash of the uid; tag = random per written copy). The description is used because Google syncs it to every device. It never touches events without a marker, anything before today, or other owners' copies (except of an entry assigned to me alone, see Assignee).
- **Shared calendar** (two co-owners, or one user's two phones, syncing into the same Google calendar): when several copies of one key exist, every device keeps the copy that sorts first by `owner tag` and deletes only its own other copies → converges on exactly one copy, the same whichever device runs first. Copies of the same owner are adopted (a second phone or a reinstall keeps updating the existing event). Brief duplicates are possible until Google syncs (minutes).
- Settings (`CalendarSyncSettingsNotifier`, SharedPreferences) store the calendar and the uid that enabled it. Disabling, switching calendars, signing out or another account signing in removes that user's upcoming copies. The removal goes through the same `CalendarSync` queue as syncs (`CalendarSync.remove`) and drops a sync of that calendar still waiting – done outside the queue, a sync already running could add events after the cleanup and leave them behind.

Tests: `test/features/calendar_sync/calendar_sync_test.dart` (co-owners with own calendars, shared calendar incl. simultaneous adds, order independence, adoption, cleanup).

### Forced update (minimum app version)

Already implemented – don't re-add it. `config/app.minVersionCode` in Firestore (written from the admin panel via `AdminRepository.setMinVersionCode`, watched by `minVersionCodeProvider`) is compared in `_UpdateGate` (`lib/app.dart`) with `currentVersionCode` (from `PackageInfo.buildNumber`, set in `main()`). When the app is older, a non-dismissable `_UpdateRequiredScreen` opens the Play listing. It reacts live (stream), but `/config` is readable only when signed in, so signed-out users aren't blocked until they log in. The config providers (`admin_providers.dart`) watch the signed-in uid and re-subscribe after a sign-in – a listener started signed out failed with permission-denied and was never retried.

### Crash reporting (Crashlytics)

`_setUpCrashlytics()` in `main.dart` enables collection only in release builds (`!kDebugMode`), routes uncaught Flutter/platform errors to Crashlytics and sets the user identifier to the uid. Caught errors that end in a user-facing error message go through `reportError(error, stack, reason)` (`lib/core/services/error_reporter.dart`) – use it instead of a bare `debugPrint` in such `catch` blocks, with an English `reason`. Network errors (`isNetworkError`, `lib/core/utils/network_error.dart`) are only logged, not reported; `errorMessage(l10n, e)` picks "no connection" vs the generic error for snack bars. Device model, Android version and app version are attached by Crashlytics automatically. `build_release.sh` uploads the obfuscation symbols.

### Offline saving and the pet photo queue

Firestore writes are applied locally at once but their futures complete only on server ack, so forms wrap them in `saveWithTimeout` (10 s → `false` = queued offline, show `commonSavedOffline`). Cloud Storage has no offline queue, so the pet form never uploads photos itself: it writes the pet first (with a pet id fixed for the form's lifetime, so a re-save can't duplicate the pet), then hands the photo to `PetPhotoQueue` (`lib/features/pets/data/pet_photo_queue.dart`). The queue copies the file into app documents, persists the list in SharedPreferences, uploads in the background and then sets `photoUrl`; it retries every 30 s on network errors, every 5 min on other errors, on app resume and after a restart, and drops photos of deleted pets. UI shows a pending local photo via `petPhotoImage()` / `PetPhoto` (`lib/shared/widgets/pet_photo.dart`). **Requirement from the user: a failed photo must never prevent the pet from being saved** – a queueing error is caught separately and shows `petPhotoFailed`. Covered by `test/features/pets/data/pet_photo_queue_test.dart` and `test/features/pets/presentation/pet_form_screen_test.dart` (both include offline groups).

Other offline details: user-facing errors use `errorMessage(l10n, e)` ("no connection" for network errors); the login screen shows `commonNoConnection` and doesn't count an offline failure towards the wrong-password lockout. `watchPets()` is wrapped in `skipEmptyCachedStart` (`pet_repository.dart`, `includeMetadataChanges: true` + `distinct`) – after a reinstall the local cache is empty and the first snapshot used to flash "no pets" before the server answered; it holds back an empty cache-only first snapshot until a server/non-empty one arrives or 4 s pass (genuinely offline). It is intentional – don't remove it as redundant.

Android `minSdk` is 24 (Android 7.0).

### Localization

Two languages: Polish (`app_pl.arb`, default) and English (`app_en.arb`). Edit the ARB files and run `flutter gen-l10n` to regenerate. Use `AppLocalizations.of(context)` in UI code. The active locale is stored in `localeProvider` and persisted to SharedPreferences.

### Theme

Material 3, seed color `#7925B8`. Scaffolds are transparent; gradients are painted full-screen behind them (`lib/core/theme/app_theme.dart`). Light/dark mode is system-driven. Fonts (Plus Jakarta Sans, Pacifico) are bundled in `assets/google_fonts/` with `GoogleFonts.config.allowRuntimeFetching = false` (`main.dart`) – a runtime download fails offline with a fatal. A new Google font must be added there as `<Family>-<Variant>.ttf` (plus its OFL licence in `_setUpFonts`).
