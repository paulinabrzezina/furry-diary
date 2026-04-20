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

# Release build (with obfuscation + split-debug-info)
./build_release.sh
```

There is no test suite. Lint runs via standard `flutter analyze`.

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

**Splash (5 s min) → Email verification (if needed) → Onboarding (first launch) → Home**

Admin routes are gated on `profile.isAdmin` in both the redirect logic and Firestore security rules. A `ShellRoute` wraps the four main tabs (home, pets, calendar, settings) with a persistent bottom nav + center FAB defined in `lib/core/widgets/main_shell.dart`. Page transitions use a custom slide+fade (280 ms forward, 220 ms back).

### Recurring events: client-side virtual generation

Recurrence is handled entirely in-memory to minimize Firestore reads:

- A **template** document is stored once (`isTemplate=true`).
- **Virtual occurrences** for 14-day windows are generated via `generateVirtualEvents()` in the calendar providers.
- Completion is tracked via `recurrenceCompletions` (list of `YYYY-MM-DD` strings on the template doc); skipped dates go in `recurrenceExceptions`.
- Two recurrence types: `fixed` (repeats from original template date) and `afterDone` (repeats from completion moment).
- After marking a virtual event done, the template's local notification reminder is rescheduled to the next occurrence.

### Firestore layout

```
/users/{uid}/           # profile, events, weights
/pets/{petId}/          # ownerIds[] array for multi-owner sharing
```

Pet sharing works by adding a target user's UID to `ownerIds`; the lookup is done by email without revealing whether the email exists in the system.

### Local notifications

`NotificationService` is a singleton. Notification IDs are derived deterministically from `uuid.hashCode & 0x7FFFFFFF`. Constants (collection names, storage paths, channel IDs) live in `lib/core/constants/app_constants.dart`.

### Localization

Two languages: Polish (`app_pl.arb`, default) and English (`app_en.arb`). Edit the ARB files and run `flutter gen-l10n` to regenerate. Use `AppLocalizations.of(context)` in UI code. The active locale is stored in `localeProvider` and persisted to SharedPreferences.

### Theme

Material 3, seed color `#7925B8`. Scaffolds are transparent; gradients are painted full-screen behind them (`lib/core/theme/app_theme.dart`). Light/dark mode is system-driven.
