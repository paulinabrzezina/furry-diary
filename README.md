# FurryDiary 🐾

A pet health diary for Android, built with **Flutter** and **Firebase**. Keep vet visits, vaccinations, medications and weight in one place, get reminders on time, and care for a pet together with family. Every co-owner sees and edits the same data in real time.

<p align="center">
  <img src="readme/home.png" width="220" alt="Home screen">
  <img src="readme/pet.png" width="220" alt="Pet profile">
  <img src="readme/calendar.png" width="220" alt="Calendar">
</p>

> **Status:** published on [Google Play](https://play.google.com/store/apps/details?id=pl.furrydiary.app).
> 🎬 **Demo video:** _link_

## Features

- **Pets** – profiles with photo (crop & upload; works offline – the photo uploads in the background once the connection is back), species, breed, birth date, coat, microchip number (scanned from a barcode with the camera) and distinguishing marks.
- **Health events** – vet visits, vaccinations, treatments, deworming, procedures, grooming. Each event can have a product (autocomplete from a shared catalogue), notes and a reminder.
- **Recurring events** – two modes: *fixed* (e.g. every month from the start date) and *after done* (the next occurrence is counted from when the previous one was completed). You can complete or skip single occurrences.
- **Home & calendar** – today, overdue and upcoming events at a glance, plus a monthly calendar.
- **Weight tracking** – history with a chart per pet.
- **Shared care** – invite a co-owner by e-mail. They accept or decline the invitation, then both of you see and edit the pet's events and weights.
- **Notifications** – local reminders scheduled on the device (a reminder for a recurring event opens that exact occurrence, so marking it done shows in the calendar), and push notifications (FCM) when someone invites you or adds an event to a shared pet.
- **Google Calendar sync** – optional, per phone: events of all your pets (including co-owners' events) are copied into a chosen calendar and kept up to date. Co-owners sharing one calendar get each event once.
- **Accounts** – e-mail/password with e-mail verification, or Google Sign-In. Full account deletion (required by Google Play).
- **Admin panel** – user roles, the product catalogue, the privacy policy link and the **minimum app version** (forced update).
- **Forced update** – raising the minimum version code in the admin panel blocks older app versions with an "Update required" screen that links to Google Play.
- **Crash reporting** – Firebase Crashlytics collects crashes and handled errors from release builds.
- **Polish & English**, light & dark theme (Material 3).

## Tech stack

| Area | Technologies |
|---|---|
| App | Flutter 3.32, Dart 3, Material 3 – Android 7.0+ (`minSdk 24`) |
| State | Riverpod 2 (code generation, `@riverpod`) |
| Navigation | GoRouter – auth/onboarding redirect chain, `StatefulShellRoute` for tabs |
| Backend | Firebase Auth, Cloud Firestore, Cloud Storage, App Check (Play Integrity) |
| Server logic | Cloud Functions (2nd gen, Node 22) |
| Notifications | Firebase Cloud Messaging, `flutter_local_notifications` |
| Monitoring | Firebase Crashlytics |
| Testing | `flutter_test`, `mocktail`, `fake_cloud_firestore`, `firebase_auth_mocks`, `@firebase/rules-unit-testing`, Firebase Emulator Suite |

## Architecture

```
lib/
├── core/        # router, theme, global providers, services (FCM, notifications, storage)
├── features/    # one folder per feature
│   └── <feature>/
│       ├── data/          # repositories (Firebase) + Riverpod providers
│       ├── domain/        # models + repository interfaces
│       └── presentation/  # screens and widgets
└── shared/      # reusable widgets
functions/       # Cloud Functions + unit-tested pure logic
firestore-tests/ # security rules + end-to-end tests on the emulators
```

Design decisions worth a look:

- **Security rules as the source of truth.** Events and weights live in shared top-level collections. Access is authorized through the pet document (`uid in pets/{petId}.ownerIds`), so a co-owner gains access the moment they accept an invite. The rules validate authorship, block privilege escalation and only let clients *shrink* the owner list.
- **Invitations without user enumeration.** Inviting by e-mail goes through a callable Cloud Function. It looks the address up server-side and answers the same way whether the account exists or not.
- **Recurring events generated on the client.** A recurring event is stored once as a template. Occurrences are generated in memory for the visible date range, and completions and skips are stored on the template. This keeps Firestore reads low.
- **Few, narrow listeners.** The home screen, reminders and calendar sync share one query (recent and upcoming events visible to the user) plus one for series templates; the monthly calendar and the pet screen have their own queries, so the full history is available without loading it all. Upcoming, overdue and series occurrences are derived client-side.
- **Reminder reconciliation.** `ReminderSync` keeps the 50 nearest reminders scheduled on the device, including events added by co-owners. It reschedules them on every data change and clears them on sign-out.
- **Calendar sync without a server.** Events are written to the device calendar (Android syncs it to Google Calendar), so no OAuth verification is needed. Each copy carries a marker in its description (event key, writer, random tag). Every device reconciles from those markers alone, which makes reinstalls and second phones pick up existing events, and lets co-owners sharing one calendar converge on a single copy deterministically.
- **Offline-first saving.** Firestore queues writes offline, so forms wait at most 10 s for the server and then close with a "saved on this device" message. Cloud Storage has no offline queue, so pet photos go through a persisted upload queue (`PetPhotoQueue`): the pet is saved at once, and the photo uploads in the background, even after an app restart. A photo that fails never blocks saving the pet. Without a connection the user sees "No internet connection" instead of a generic error, and a sign-in attempt that fails offline doesn't count towards the wrong-password lockout.
- **Safe account deletion.** A Cloud Function deletes the user's own pets with their data and photos, removes the user from shared pets (which stay with the other owners), and leaves a tombstone so a still-valid token cannot recreate the profile.

## Tests

- **~450 Flutter tests** – repositories, recurrence logic, reminder sync, calendar sync, migration, the offline photo queue, widgets (including offline saving).
- **~100 backend tests** – Firestore and Storage security rules, end-to-end sharing and account deletion flows on the Firebase emulators, plus Cloud Functions logic.

```bash
flutter test
cd functions && npm test
firebase emulators:exec --project demo-furrydiary --only auth,firestore,functions,storage "npm --prefix firestore-tests test"
```

## Running locally

The app runs fully offline against the Firebase Emulator Suite with demo data. It does not need access to the production project.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter gen-l10n

# Firebase config is not committed – generate your own:
flutterfire configure

firebase emulators:start --project demo-furrydiary --only auth,firestore,functions,storage
node firestore-tests/seed-emulator.mjs        # ala@demo.pl / secret123
flutter run --dart-define=USE_EMULATORS=true
```

See [SETUP.md](SETUP.md) for the full Firebase setup.

## Releasing to Google Play

1. **Bump the version** in `pubspec.yaml` (`version: <name>+<code>`). The number after `+` is the Android `versionCode`. It must be higher than every build already uploaded to Play Console, or the upload is rejected.
2. **Check**: `flutter analyze` and `flutter test`.
3. **Build** with `./build_release.sh` – never a plain `flutter build`. The script obfuscates the Dart code and uploads the debug symbols to Crashlytics; without them, stack traces from testers are unreadable. Output: `build/app/outputs/bundle/release/app-release.aab`.
4. **Test first** in Play Console: *Testing → Closed testing → Create new release*, add the `.aab` and release notes (pl-PL and en-US), and send it for review. Once approved, check it on a phone.
5. **Promote to production**: promote the tested closed-testing release to *Production* (optionally as a staged rollout to a percentage of users). Every production update goes through Google's review.
6. **Force the update (optional)**, only *after* the production release is approved, live and rolled out to 100 %: set *Admin panel → Minimum version code* to the new `versionCode`. Older versions then show the "Update required" screen at once. Setting it earlier (or during a staged rollout) would lock users out with nothing to update to.

Backend changes (`functions/`, `firestore.rules`, `storage.rules`) are deployed separately with `firebase deploy` and are not part of the app release.

## Crash reporting

Crashlytics is enabled in release builds only (not in debug or emulator runs). Each report includes the device model, Android version, app version and the signed-in user's uid. Uncaught errors are reported automatically. Caught errors that end with an error message for the user go through `reportError()` (`lib/core/services/error_reporter.dart`). Network errors (offline) are deliberately not reported. Reports are under *Firebase console → Crashlytics*; crashes and ANRs are also in *Play Console → Android vitals*.

## License

Copyright © 2026 Paulina Brzezina. All rights reserved. The source code is published for viewing only – see [LICENSE](LICENSE).
