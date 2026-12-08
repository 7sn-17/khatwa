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

echo "==> Generating brand assets (launcher icon, notification icon, splash)"
if command -v node >/dev/null; then
  node tool/generate_brand_assets.mjs
else
  echo "node not found: the launcher/notification icons will be missing."
fi

echo "==> Ensuring .env exists"
[ -f .env ] || cp .env.example .env

echo "==> Fetching the QCF mushaf fonts and ornaments"
./tool/fetch_mushaf_assets.sh

echo "==> Resolving dependencies + generating localizations"
flutter pub get
flutter gen-l10n

echo "==> Patching android/ (minSdk, deep link, label)"
PY="$(command -v python3 || command -v python || true)"
if [ -n "$PY" ]; then
  "$PY" tool/patch_android_release.py --skip-keystore
else
  echo "python not found: add the OAuth deep link by hand (docs/SETUP.md §3)."
fi

cat <<'EOF'

Done. Manual follow-ups (see docs/SETUP.md):
  1. Configure the Google provider in Supabase Auth (§3) and test sign-in.
  2. Fill in real values in the generated `.env` (see `.env.example`).
  3. For release builds keep android/app/google-services.json in the
     GOOGLE_SERVICES_JSON GitHub secret (gitignored — never commit it): the
     release pipeline writes it and patch_android_release.py applies the
     google-services Gradle plugin. A local debug build works without it.
EOF
