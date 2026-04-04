# FurryDiary – Konfiguracja projektu

## Wymagania

- Flutter SDK >= 3.3.0
- Dart SDK >= 3.3.0
- Konto Firebase (bezpłatny plan Spark wystarczy na start)
- Android Studio lub VS Code z pluginem Flutter

---

## 1. Instalacja zależności

```bash
flutter pub get
```

---

## 2. Konfiguracja Firebase

### 2a. Zainstaluj FlutterFire CLI

```bash
dart pub global activate flutterfire_cli
```

### 2b. Zaloguj się do Firebase i skonfiguruj projekt

```bash
firebase login
flutterfire configure
```

Polecenie **automatycznie** wygeneruje `lib/firebase_options.dart` i
`android/app/google-services.json`.

### 2c. Włącz usługi w konsoli Firebase

W https://console.firebase.google.com dla Twojego projektu:

| Usługa | Gdzie włączyć |
|---|---|
| Authentication | Build → Authentication → Sign-in method → Email/Password |
| Firestore | Build → Firestore Database → Create database |
| Storage | Build → Storage → Get started |
| Cloud Messaging | automatycznie aktywne |

### 2d. Reguły Firestore (skopiuj do konsoli)

```
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{userId}/{document=**} {
      allow read, write: if request.auth != null && request.auth.uid == userId;
    }
  }
}
```

### 2e. Reguły Storage

```
rules_version = '2';
service firebase.storage {
  match /b/{bucket}/o {
    match /pet_photos/{userId}/{allPaths=**} {
      allow read, write: if request.auth != null && request.auth.uid == userId;
    }
  }
}
```

---

## 3. Generowanie kodu (Riverpod + l10n)

```bash
# Wygeneruj pliki .g.dart (Riverpod providers)
dart run build_runner build --delete-conflicting-outputs

# Wygeneruj pliki lokalizacji
flutter gen-l10n
```

Możesz uruchamiać build_runner w trybie watch podczas developmentu:

```bash
dart run build_runner watch --delete-conflicting-outputs
```

---

## 4. Uruchomienie

```bash
flutter run
```

---

## 5. Publikacja w Google Play Store

1. Utwórz keystore do podpisywania:
   ```bash
   keytool -genkey -v -keystore android/upload-keystore.jks \
     -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 \
     -alias upload
   ```

2. Utwórz plik `android/key.properties` (NIE commituj!):
   ```
   storePassword=<hasło>
   keyPassword=<hasło>
   keyAlias=upload
   storeFile=../upload-keystore.jks
   ```

3. Zaktualizuj `android/app/build.gradle` – sekcję `signingConfigs`.

4. Zbuduj bundle do Sklepu Play:
   ```bash
   flutter build appbundle --release
   ```
   Plik: `build/app/outputs/bundle/release/app-release.aab`

---

## Struktura projektu

```
lib/
├── core/           # motyw, router, serwisy, narzędzia
├── features/
│   ├── auth/       # logowanie, rejestracja
│   ├── events/     # kalendarz, wydarzenia, powiadomienia
│   ├── pets/       # profil zwierzaka, skaner QR
│   └── settings/   # ustawienia konta
├── l10n/           # pliki tłumaczeń (PL, EN)
├── shared/         # współdzielone widgety
├── app.dart
└── main.dart
```

## Dodawanie nowego języka

1. Utwórz `lib/l10n/app_XX.arb` (XX = kod języka, np. `de`)
2. Skopiuj klucze z `app_en.arb` i przetłumacz wartości
3. Uruchom `flutter gen-l10n`
