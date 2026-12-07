#!/usr/bin/env bash
# Bootstrap the platform folders and resolve dependencies.
#
# Run from the repository root on a machine with the Flutter SDK installed.
# The `android/` platform folder is NOT committed (it is generated); this script
# creates it from a throwaway project so it never touches our hand-written
# lib/, pubspec.yaml, l10n/ or docs/.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v flutter >/dev/null || { echo "Flutter SDK not found on PATH."; exit 1; }

echo "==> Flutter version"; flutter --version

echo "==> Generating android/ platform folder from a template"
tmp="$(mktemp -d)"
flutter create --org com.hasan --project-name khatwa --platforms android "$tmp/app"
mkdir -p android
cp -R "$tmp/app/android/." ./android/
rm -rf "$tmp"

echo "==> Ensuring .env exists"
[ -f .env ] || cp .env.example .env

echo "==> Resolving dependencies + generating localizations"
flutter pub get
flutter gen-l10n

cat <<'EOF'

Done. Manual follow-ups (see docs/SETUP.md):
  1. android/app/build.gradle(.kts): set minSdk 23; for FCM apply the
     com.google.gms.google-services plugin and download google-services.json
     locally (gitignored — never commit it).
  2. AndroidManifest.xml: add the com.hasan.khatwa://login-callback deep link.
  3. Add your debug SHA-1 to Firebase (Crashlytics + Google sign-in).
  4. Configure the Google provider in Supabase Auth.
  5. Fill in real values in the generated `.env` (see `.env.example`).
EOF
