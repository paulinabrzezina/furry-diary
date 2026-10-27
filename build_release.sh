#!/usr/bin/env bash
# Buduje release AAB z obfuskacją kodu Dart.
# Split-debug-info trafia do build/debug-info — zachowaj ten folder do
# deobfuskacji stack trace'ów (np. przez flutter symbolize).
set -euo pipefail

# Android app id from lib/firebase_options.dart (Crashlytics symbol upload).
FIREBASE_ANDROID_APP_ID="1:407885336808:android:14a7aed6e7c35e9987395d"

flutter build appbundle \
  --release \
  --obfuscate \
  --split-debug-info=build/debug-info

# Without the symbols Crashlytics shows obfuscated Dart stack traces.
firebase crashlytics:symbols:upload --app="$FIREBASE_ANDROID_APP_ID" build/debug-info

echo "Build output: build/app/outputs/bundle/release/app-release.aab"
echo "Debug symbols: build/debug-info/ (uploaded to Crashlytics)"
