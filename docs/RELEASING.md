# Releasing Khatwa

Releases are fully automated: push a `vX.Y.Z` tag (or run the workflow
manually) and GitHub Actions builds a signed APK, writes the update manifest,
and publishes a GitHub Release.

## 1. Bump the version

Edit `pubspec.yaml`:

```yaml
version: 0.4.3+10
```

- `X.Y.Z` is the marketing version shown in the update dialog.
- `+N` is the Android `versionCode`. **It must increase** for every release; the
  in-app updater falls back to it when the marketing version is unchanged.
- A commit without a version bump does **not** create a newer update.

## 2. Write the release notes

Edit `release_notes/ar.txt` (Arabic). It becomes both the GitHub release body and
the `notes` field of `update.json`, which the in-app dialog shows.

## 3. Ship

Commit the version bump and notes, then push to `main`; the pipeline verifies
and publishes `vX.Y.Z`. You can also push a `vX.Y.Z` tag, or run it manually
(uses the `pubspec.yaml` version):

```bash
gh workflow run ci.yml --repo 7sn-17/khatwa
```

## 4. What CI does

Everything lives in the single workflow `.github/workflows/ci.yml`:

- **`verify`** — `dart format` check, `flutter pub get`, `build_runner`,
  `flutter analyze`, `flutter test`.
- **`release`** — `needs: verify` (the APK is never built if `verify` fails),
  and runs only for a `v*` tag, a push to `main`, or a manual dispatch. It:

1. writes `.env` from the `ENV_FILE` secret and fails if a required key is
   missing,
2. resolves deps and runs `build_runner`,
3. generates `android/` with `flutter create`, then runs
   `node tool/generate_brand_assets.mjs` to write the launcher icon, adaptive
   foreground, notification icon and launch background from
   `assets/icon/app_icon.png`, and `tool/fetch_mushaf_assets.sh` to fetch the
   604 QCF TTF page fonts and the Basmala (both before `flutter pub get`),
4. writes `android/app/google-services.json` from the `GOOGLE_SERVICES_JSON`
   secret, validates it, and cross-checks it against `.env` (project id, Android
   app id, API key) so Firebase cannot be silently misconfigured,
5. runs `tool/patch_android_release.py` to set `minSdk = 24`, register the
   Google OAuth deep link and the Arabic app label, add the `INTERNET` /
   `POST_NOTIFICATIONS` permissions, the FCM installation-id meta-data and the
   default notification icon/colour, apply the Google Services Gradle plugin (it
   requires `google-services.json`), and write the keystore,
6. builds `flutter build apk --release --split-per-abi --target-platform
   android-arm64`,
7. zipaligns and re-signs the APK with `apksigner` using the upload keystore,
   then verifies the certificate fingerprint,
8. writes `update.json`, uploads the build artifact, and publishes the GitHub
   Release with `Khatwa.apk` + `update.json`.

Required repository secrets: `ENV_FILE`, `GOOGLE_SERVICES_JSON` (the full
`android/app/google-services.json`) and `ANDROID_KEYSTORE_BASE64`,
`ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `ANDROID_KEY_ALIAS`.

Mushaf fonts: the release bundles only the **first 10 pages** by default, so
dev builds stay small (the rest show a "not bundled in the dev build"
placeholder). For a production release set the repository **variable**
`FULL_MUSHAF_BUILD=true` (Settings → Secrets and variables → Actions →
Variables); the fetch step then bundles all 604 pages automatically.

## 5. How the in-app updater works

`lib/features/updates/`:

- **domain/update_manifest.dart** — `AppVersion` (semantic + build), tolerant
  `UpdateManifest` parsing.
- **data/update_repository.dart** — waterfall: GitHub Releases API (conditional
  `If-None-Match`) → GitHub Atom feed when the API fails (e.g. rate limited).
  Only `https` APK URLs are accepted.
- **application/update_controller.dart** — Riverpod controller: 60-minute
  cooldown, ETag persistence, skip-version, forced manual check.
- **presentation/** — `UpdateGate` runs a silent check after first frame and on
  resume; `update_dialog.dart` shows the version, notes and actions.

Behaviour:

- Background checks are silent; a failed background check never shows an error
  and retries on the next resume.
- A manual check (from Settings, once added) bypasses the cooldown and reports
  failures honestly.
- The dialog offers **Update now** (opens the APK URL in the browser; Android
  shows the install confirmation), **Later**, and **Skip this version**.
- Release notes are decoded as explicit UTF-8 so Arabic is never corrupted.

## 6. Back up the keystore

The upload keystore lives outside the repo at `~/keys/khatwa/khatwa-upload.jks`;
its base64 copy is the `ANDROID_KEYSTORE_BASE64` secret. If it is lost, users
cannot install updates over the existing app without uninstalling first. Back it
up off-device.