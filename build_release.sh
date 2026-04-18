#!/usr/bin/env bash
# Buduje release AAB z obfuskacją kodu Dart.
# Split-debug-info trafia do build/debug-info — zachowaj ten folder do
# deobfuskacji stack trace'ów (np. przez flutter symbolize).
set -euo pipefail

flutter build appbundle \
  --release \
  --obfuscate \
  --split-debug-info=build/debug-info

echo "Build output: build/app/outputs/bundle/release/app-release.aab"
echo "Debug symbols: build/debug-info/"
