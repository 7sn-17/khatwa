# Setup

Everything below is Phase 0. Cloud resources were created via automation; the
steps marked **(manual)** require console access and cannot be scripted here.

## Cloud resources (already created)

| Resource | Value |
|---|---|
| Supabase project | `khatwa` — ref `nauuumdjpdqnqgcdtwkb`, region `eu-central-1` |
| Supabase config | URL + publishable key live in your local `.env` (see `.env.example`) |
| Postgres extensions | `pg_cron` and `pg_net` enabled |
| Firebase project | `khatwa-quran` (display: Khatwa) |
| Firebase Android app | `com.hasan.khatwa` |
| GitHub repo | `https://github.com/7sn-17/khatwa` (public) |

**Confidentiality:** this is a public repo. Real keys and client config are kept
out of it. Put values in the gitignored `.env` (copy `.env.example`); Firebase
SDK values are read from `.env` via `lib/firebase_options.dart`. Never commit
`.env`, `google-services.json`, the Supabase `service_role` key, Firebase
service-account JSONs, or keystores. If a file is sensitive, keep it local and
document how to obtain it.

## 1. Local project

Prereqs: Flutter `3.50.2` (stable), Android SDK, Java 17.

```bash
./tool/bootstrap.sh   # generates android/, copies .env, runs pub get
dart run build_runner build --delete-conflicting-outputs   # codegen
flutter run
```

`android/` is not committed; `tool/bootstrap.sh` regenerates it. Generated
`*.g.dart` / `*.freezed.dart` / l10n Dart are gitignored and produced by
`build_runner` / `flutter pub get`.

## 2. Android config (manual)

After bootstrap, edit the generated Gradle files:

- `android/app/build.gradle(.kts)`: set `minSdk = 23`. For FCM, download
  `android/app/google-services.json` locally from the Firebase console (it is
  **gitignored — never commit it**) and apply the Google services plugin:
  - `android/settings.gradle(.kts)`:
    `id "com.google.gms.google-services" version "4.4.2" apply false`
  - `android/app/build.gradle(.kts)` plugins:
    `id "com.google.gms.google-services"`
- `android/app/src/main/AndroidManifest.xml`: add the OAuth return deep link:
  ```xml
  <intent-filter>
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <data android:scheme="com.hasan.khatwa" android:host="login-callback" />
  </intent-filter>
  ```

The application id is `com.hasan.khatwa` (from `--org com.hasan --project-name
khatwa`). Changing it later is expensive — do it before the first Play publish.

## 3. Google sign-in (manual)

1. **Google Cloud Console** (the project Firebase created, `khatwa-quran`):
   create an **OAuth consent screen** and an **OAuth client ID** of type
   Android (package `com.hasan.khatwa` + your signing SHA-1). For the web
   client used by Supabase, create a **Web application** client and note its
   client ID/secret.
2. **Supabase → Authentication → Providers → Google**: enable it and paste the
   Web client ID/secret. Set the redirect allow-list to include
   `com.hasan.khatwa://login-callback`.
3. **Firebase**: add the debug/release **SHA-1** (Project settings → your
   Android app) so Crashlytics, Google sign-in and Phone auth work.

Test: `flutter run`, tap "Continue with Google", confirm you land on `/groups`.

## 4. Free-tier guardrails (do not bypass)

- No polling; Supabase Realtime on events only, one channel per group.
- Exactly two `pg_cron` jobs per day: 06:00 and 00:00 `Asia/Damascus`.
- Leaderboards are precomputed; never compute them on read.
- No `SELECT *`; paginate long lists; cache in the app.
- Record daily usage; alert at 70% and 90% of any free-plan limit.
- Weekly `pg_dump` backup kept off-Supabase; keep the last 4 and test a restore.

## 5. CI

`.github/workflows/ci.yml` runs on pushes/PRs to `main` and `dev`:
`dart format` → `flutter pub get` → `build_runner` → `flutter analyze` →
`flutter test`. Keep it green before merging into `main`.

## 6. Release signing (already created)

An RSA-4096 upload keystore exists **outside the repo** (never commit it):

| Item | Value |
|---|---|
| Path | `~/keys/khatwa/khatwa-upload.jks` |
| Alias | `khatwa` (store/key password in `android/key.properties`, gitignored) |
| SHA-1 | `93:6D:EB:D1:E5:84:73:91:A6:5E:98:81:82:47:BC:78:7C:34:79:F1` |
| SHA-256 | `97:25:3B:8B:61:39:87:B7:22:F5:03:E4:9C:D5:36:1E:CC:0D:80:00:DD:8D:40:58:6E:6D:B7:F0:6D:D5:B0:EB` |
| Validity | 2026-12-07 → 2054-04-24 |

Both SHA fingerprints are registered on the Firebase Android app. On a new
machine, copy the keystore there and point `android/key.properties` at it (see
`android/key.properties.example`).

Gradle (Kotlin DSL, after `tool/bootstrap.sh` generates `android/`) — add to
`android/app/build.gradle.kts`:

```kotlin
import java.util.Properties
import java.io.FileInputStream

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
    buildTypes {
        release { signingConfig = signingConfigs.getByName("release") }
    }
}
```

**Back up the keystore and password off-device now.** If lost, you cannot update
the same Play listing. The password is short; before release consider setting a
stronger one (it keeps the same key/SHA): `keytool -storepasswd -keystore ...`.
