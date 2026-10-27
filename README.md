# FurryDiary 🐾

A pet health diary for Android, built with **Flutter** and **Firebase**. Keep vet visits, vaccinations, medications and weight in one place, get reminders on time, and care for a pet together with family. Every co-owner sees and edits the same data in real time.

<p align="center">
  <img src="readme/home.png" width="220" alt="Home screen">
  <img src="readme/pet.png" width="220" alt="Pet profile">
  <img src="readme/calendar.png" width="220" alt="Calendar">
</p>

> **Status:** feature-complete, preparing for Google Play internal testing.
> 🎬 **Demo video:** _link_

## Features

- **Pets** – profiles with photo (crop & upload), species, breed, birth date, coat, microchip number (scanned from a barcode with the camera) and distinguishing marks.
- **Health events** – vet visits, vaccinations, treatments, deworming, procedures, grooming. Each event can have a product (autocomplete from a shared catalogue), notes and a reminder.
- **Recurring events** – two modes: *fixed* (e.g. every month from the start date) and *after done* (the next occurrence is counted from when the previous one was completed). You can complete or skip single occurrences.
- **Home & calendar** – today, overdue and upcoming events at a glance, plus a monthly calendar.
- **Weight tracking** – history with a chart per pet.
- **Shared care** – invite a co-owner by e-mail. They accept or decline the invitation, then both of you see and edit the pet's events and weights.
- **Notifications** – local reminders scheduled on the device, and push notifications (FCM) when someone invites you or adds an event to a shared pet.
- **Accounts** – e-mail/password with e-mail verification, or Google Sign-In. Full account deletion (required by Google Play).
- **Admin panel** – user roles and the product catalogue.
- **Polish & English**, light & dark theme (Material 3).

## Tech stack

| Area | Technologies |
|---|---|
| App | Flutter 3.32, Dart 3, Material 3 |
| State | Riverpod 2 (code generation, `@riverpod`) |
| Navigation | GoRouter – auth/onboarding redirect chain, `StatefulShellRoute` for tabs |
| Backend | Firebase Auth, Cloud Firestore, Cloud Storage, App Check (Play Integrity) |
| Server logic | Cloud Functions (2nd gen, Node 22) |
| Notifications | Firebase Cloud Messaging, `flutter_local_notifications` |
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
- **One listener for all views.** A single `events` query feeds the home screen, calendar and pet details; the rest is derived client-side.
- **Reminder reconciliation.** `ReminderSync` keeps the 50 nearest reminders scheduled on the device, including events added by co-owners. It reschedules them on every data change and clears them on sign-out.
- **Safe account deletion.** A Cloud Function deletes the user's own pets with their data and photos, removes the user from shared pets (which stay with the other owners), and leaves a tombstone so a still-valid token cannot recreate the profile.

## Tests

- **~240 Flutter tests** – repositories, recurrence logic, reminder sync, migration, widgets.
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
