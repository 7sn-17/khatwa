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
`dart format` check → `flutter analyze` → `flutter test`. Keep it green before
merging into `main`.
