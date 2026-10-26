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

# Release build (with obfuscation + split-debug-info)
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

### Firestore layout

```
/users/{uid}/           # profile, notifications, authLog
/pets/{petId}/          # ownerIds[] (owners) + invitedIds[] (pending invites)
/events/{eventId}       # shared top-level; petId? + userId (creator) + viewerIds[]
/weights/{weightId}     # shared top-level; petId + userId (creator)
```

**Events and weights are shared top-level collections**, not per-user. Access is authorized by the pet document in security rules (`uid in pets/{petId}.ownerIds`), so every co-owner can read **and edit/complete/delete** a pet's events and weights. Personal events (no `petId`) are authorized by `userId`.

- `events.viewerIds[]` mirrors the pet's `ownerIds` (or `[userId]` for personal events). It is a **query helper only** — the single listener `watchAllVisible()` (`events where viewerIds arrayContains uid`) feeds every view; templates/upcoming/overdue/calendar are derived client-side. Authority is always the pet doc, so a freshly-accepted owner can read immediately even if `viewerIds` is briefly stale.
- Weights query by `petId` only (one pet per query → rules authorize the whole result set), so they need no `viewerIds`.

**Pet sharing** is a *pending invitation*: `sharePet` calls the `invitePetCoOwner` callable Cloud Function, which looks the e-mail up server-side in Firebase Auth (`getUserByEmail`, verified only — never the client-writable `/users.email`; rules forbid clients from querying `/users` anyway) and adds the UID to `invitedIds`, answering identically whether or not the e-mail exists. `updatePet` never writes `userId`/`ownerIds`/`invitedIds`. The pet does not appear for the invitee until they accept. `MainShell` watches `pendingInvitesProvider` (pets where `invitedIds` contains me) and shows an accept/decline dialog. `acceptInvite` moves the UID `invitedIds → ownerIds` and adds it to the pet's events' `viewerIds` (best-effort; the `onPetOwnersChanged` function re-syncs `viewerIds = ownerIds` server-side on every owner change); `leavePet` reverses it. The events update rule allows writes that touch neither `petId` nor `viewerIds` even if `viewerIds` is stale. Clients can only shrink `ownerIds`/`invitedIds` (invites go through the function) and never write `inviters` (invitee uid → inviter e-mail, set by `invitePetCoOwner` and shown in the invite dialog). Deleting a shared pet offers "leave only" vs "delete for everyone".

**Account deletion** (Settings → Delete account; required by Google Play): `AuthRepository.deleteAccount` drops the FCM token, then calls the `deleteAccount` callable (Admin SDK). The function deletes sole-owned pets with their events, weights and photos, removes the user from shared pets (they stay with the other owners) and from pending invites, deletes personal events, `/users/{uid}` recursively and photos no remaining pet references, and deletes the Auth user last (idempotent, safe to retry). It requires a sign-in at most 5 min old (the client re-authenticates: password in the dialog, or Google), decides delete-vs-leave per pet in a transaction, keeps only photos a remaining pet references by exact path, forgets `inviters` entries the user sent, and writes a `deletedUsers/{uid}` tombstone that the rules use to block re-creating the profile/auth log with the still-valid token. Covered by `firestore-tests/account-deletion.e2e.test.js`.

A one-time `MigrationService` (triggered on splash via `dataMigrationProvider`) moves legacy `/users/{uid}/events` and `/users/{uid}/weights` into the shared collections, guarded by the `dataMigratedV2` flag on the user doc.

### Local notifications

`NotificationService` is a singleton. Notification IDs are derived deterministically from `uuid.hashCode & 0x7FFFFFFF`. Constants (collection names, storage paths, channel IDs) live in `lib/core/constants/app_constants.dart`.

Local reminders are reconciled per device by `ReminderSync` (`lib/features/events/data/reminder_sync.dart`, kept alive from `app.dart`): from the visible event streams it computes the 50 nearest reminders (regular events + next occurrence of each fixed template — including co-owners' events), schedules missing/changed ones without a permission prompt, cancels the rest, and cancels everything on sign-out. The repository does NOT schedule — it only calls `ensurePermission()` when a reminder is set; the Firestore snapshot of the write triggers the sync. Android needs `ScheduledNotificationReceiver` in the manifest and the Gson ProGuard rules, otherwise scheduled notifications silently never fire in release builds. Tapping a reminder routes to its `/events/:id` payload.

### Push notifications (FCM + Cloud Functions)

Cross-user, works-while-app-closed notifications use Firebase Cloud Messaging driven by Cloud Functions (`functions/index.js`, 2nd gen, Node 22, firebase-functions v7):

- `FcmService` (`lib/core/services/fcm_service.dart`) registers the device token into the `fcmTokens` array on `/users/{uid}` after login, removes it on `signOut`, shows foreground messages via `NotificationService`, and routes notification taps to `/pets/:petId` or `/events/:eventId` via `_openFromNotification` in `app.dart` (pushes, and waits for the splash to finish on a cold start). Firebase deps are lazy getters so the singleton stays unit-test friendly.
- `onPetInvite` fires on a new UID in a pet's `invitedIds` → pushes to the invitee. `onEventCreated` fires on a shared-pet event → pushes to `viewerIds` minus the creator. Invalid tokens are pruned on send failure.
- The Android background channel is set via `default_notification_channel_id` meta-data in `AndroidManifest.xml`. Deploy with `firebase deploy --only functions` (requires Blaze plan). No Firestore rules change needed — tokens live on the user's own doc.

### Localization

Two languages: Polish (`app_pl.arb`, default) and English (`app_en.arb`). Edit the ARB files and run `flutter gen-l10n` to regenerate. Use `AppLocalizations.of(context)` in UI code. The active locale is stored in `localeProvider` and persisted to SharedPreferences.

### Theme

Material 3, seed color `#7925B8`. Scaffolds are transparent; gradients are painted full-screen behind them (`lib/core/theme/app_theme.dart`). Light/dark mode is system-driven.
