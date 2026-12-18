# Setup

The cloud resources below are already created. The steps marked **(manual)**
require console access and cannot be scripted from here.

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

Prereqs: Flutter `3.50.1` (stable), Android SDK, Java 17.

```bash
./tool/bootstrap.sh   # android/, brand assets, .env, pub get
dart run build_runner build --delete-conflicting-outputs   # codegen
flutter run
```

`android/` is not committed; `tool/bootstrap.sh` regenerates it. It also runs
`node tool/generate_brand_assets.mjs`, which derives the launcher icon, the
adaptive foreground, the status-bar notification icon and the launch background
from `assets/icon/app_icon.png` using Node built-ins only (no ImageMagick or
Flutter package needed). Re-run that script after replacing the artwork.
Generated `*.g.dart` / `*.freezed.dart` / l10n Dart are gitignored and produced
by `build_runner` / `flutter pub get`.

The mushaf needs nothing fetched at build time beyond what is committed: the
layout pack (`assets/qcf/`) and the two tafsir books (`assets/tafsir/`) are in
the repository, and the 604 **page fonts** are downloaded by the app itself, from
their own published URLs, the first time each page is needed, and kept in a
versioned folder under the app's support directory: there is no fetch step, no
gitignored asset folder, and no `FULL_MUSHAF_BUILD`. A font that has landed is on
the phone for the life of the install, and the text itself never waits on a
download. See `docs/mushaf-reader.md`.

The **UI fonts are committed**, not fetched: IBM Plex Sans Arabic
(400/500/600/700) in `assets/fonts/ibm_plex_sans_arabic/` and the single Lucide
icon font in `assets/fonts/lucide/` (ISC, `LICENSE` beside it). Nothing
downloads a font at runtime. To expose another Lucide glyph, add its name to
`tool/generate_lucide_icons.mjs` and run:

```bash
node tool/generate_lucide_icons.mjs /path/to/extracted/lucide_icons_flutter
```

That rewrites `lib/ui/widgets/design/lu_icons.dart`. Do not add the
`lucide_icons_flutter` package to `pubspec.yaml` (it bundles ~4.2 MB of font
weights).

## 2. Android config

`tool/bootstrap.sh` generates `android/` and then runs
`python3 tool/patch_android_release.py --skip-keystore`, which sets `minSdk 24` and
`compileSdk 37`, adds the OAuth return deep link, the Arabic app label, the `INTERNET`,
`POST_NOTIFICATIONS` and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` permissions (the
last one is what makes «توفير الطاقة» a single system dialog) and the FCM
installation-id meta-data, and disables the Android release lint that crashes on
`firebase_core`. Nothing to do
by hand unless Python is missing — then add the intent-filter to
`android/app/src/main/AndroidManifest.xml` yourself:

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

For FCM: download `android/app/google-services.json` from the Firebase console
(it is **gitignored — never commit it**). The release workflow writes it from
the `GOOGLE_SERVICES_JSON` secret and **checks it against `.env`** (project id,
Android app id, API key), so a mismatch fails the build instead of shipping an
app that cannot reach Firebase. `tool/patch_android_release.py` applies the
Google services Gradle plugin, adds the FCM installation-id meta-data
(`firebase_messaging_installation_id_enabled`) and points FCM at the generated
notification icon and colour
(`default_notification_icon` / `default_notification_color`); a release build now
**fails loudly** when `google-services.json` is missing (pass `--skip-keystore`
for local debug builds, where it stays optional). Firebase runtime config comes
from `.env` via `lib/firebase_options.dart`.

**Notifications (FCM):** the app explains itself and asks for the notification
permission at the **start of the first session** — its own reason first, then
the system dialog, and the exact-alarm access right after it; never a silent
prompt at startup. It registers
this device's Firebase Installation ID (FID) with Supabase on sign-in, and
forgets it on sign-out; the profile shows whether notifications are ready with
an Enable button. A message that arrives while the app is open shows as a
snackbar, and tapping one opens that group's wird.

The four messages (06:00 wird, afternoon reminder, 22:00 warning, "a friend
finished") are queued by the database and sent by the `send-notifications` Edge
Function over FCM HTTP v1. The function needs the Firebase service-account JSON
as a secret (manual, once) — keep it out of the repo:

```bash
supabase secrets set --project-ref nauuumdjpdqnqgcdtwkb \
  FIREBASE_SERVICE_ACCOUNT="$(cat /path/to/khatwa-quran-service-account.json)"
```

or paste it in the dashboard (Edge Functions → `send-notifications` → Secrets).
Until it is set the function reports `not_configured` and leaves the queue
untouched, so nothing is lost. The client still needs `google-services.json`
locally (and the `GOOGLE_SERVICES_JSON` secret for releases) to register with
FCM.

**Deploy it with JWT verification off.** The database calls the function from
`poke_notifier()` through `pg_net` **without an `Authorization` header**; the
single-drain slot in the database is what guards it. `supabase/config.toml`
pins the setting, and the MCP tool must be told explicitly:

```bash
supabase functions deploy send-notifications --no-verify-jwt
# MCP: deploy_edge_function({ name: "send-notifications", verify_jwt: false, ... })
```

A deploy with the default (`true`) is refused by the gateway
(`401 UNAUTHORIZED_NO_AUTH_HEADER`) **before the function's code runs**: every
push stops, rows pile up `pending`, and the in-app inbox (which reads `sent`
rows) goes empty. That silenced notifications from **2026-12-15 00:19 to
2026-12-18**. After any deploy, confirm the dashboard (Edge Functions →
`send-notifications` → *Verify JWT*) or `list_edge_functions` reports
**off/false**. If pushes stop, look at the gateway's answers:

```sql
select id, status_code, left(content::text, 200) as body, created
from net._http_response order by id desc limit 5;
```

A `401` there is this setting, not FCM. A `200` is the function's own report —
`{"sent": …, "inApp": …, "undelivered": …, "skipped": …}` — where `inApp` rows
are delivered to the inbox, and `undelivered` counts pushes that fell back to
the inbox (a dead FID, retries exhausted); **no count there means a lost
notification**.

`tool/patch_android_release.py` also adds the release manifest and Gradle bits
the generated `android/` folder needs. Beyond `INTERNET` and
`POST_NOTIFICATIONS` (the Flutter template declares them only for
debug/profile builds, so a release APK without them cannot reach Supabase nor
post notifications on Android 13+), it now adds what the **local reminders**
need: `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM`, `WAKE_LOCK`, `VIBRATE`,
the `flutter_local_notifications` scheduled/boot receivers, and core-library
desugaring (`desugar_jdk_libs` 2.1.4). It also declares
`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, which Android requires before it will
show the per-app «allow unrestricted background work» dialog that the reminders
screen asks for in one tap (without it the screen falls back to the battery
settings list).

### The display fix was removed (2026-12-15)

Some GPUs painted the app's press ripples and toasts as black rectangles under
Impeller, so Appearance used to carry one switch that started the app **without
Impeller** on the next launch (the renderer is chosen once, when the engine is
created). Nobody used it, and the owner removed it: the switch, the `DisplayFix`
provider, the marker writer (`lib/core/storage/display_fix_marker.dart`) and its
test are gone.

**`tool/patch_android_release.py` still rewrites `MainActivity.kt` to check
`<support>/display_fix.marker` and add the engine's `enable-impeller=false`
extra**, and that is deliberate: the generated `android/` tree is part of the
installed host's identity, and changing it makes every installed build
un-patchable (`PATCH_NATIVE_CHANGE`, see `docs/OTA.md`). Nothing writes the file
any more, so the reader is inert and the engine's own default starts.

> **`compileSdk` 37 is raised for you** (a real failure on 1.2.3, 2026-12-11).
> `flutter_local_notifications` 23, through `androidx.core` 1.19, requires
> **AGP 9.1.1+ and `compileSdk` 37**, while Flutter's own default is still 36.
> `pub get` resolves those versions, and the build then fails at
> `:app:checkReleaseAarMetadata` — not in analyze, which never sees the generated
> `android/` folder.
> `tool/patch_android_release.py` therefore sets `compileSdk = 37` in
> `android/app/build.gradle.kts`, the same place the permissions and receivers
> live. `minSdk` stays 24 and `targetSdk` is untouched. If a future plugin asks
> for more, raise it on that same line rather than in a second place.

## 3. Google sign-in (manual — one-time)

Sign-in is **native** (`google_sign_in` + `supabase.auth.signInWithIdToken`):
tapping the button opens the Google account picker **inside the app**, with no
browser hop. No deep link is involved.

**A. Google Cloud Console** (the Firebase project `khatwa-quran`, or any project):

1. *APIs & Services → OAuth consent screen*: User type **External**; set the app
   name and support email. While in **Testing**, add your Google account under
   **Test users**.
2. *APIs & Services → Credentials → Create credentials → OAuth client ID*, type
   **Android**: package `com.hasan.khatwa` and **every** SHA-1 you sign builds
   with —
   - release (upload key): `93:6D:EB:D1:E5:84:73:91:A6:5E:98:81:82:47:BC:78:7C:34:79:F1`
   - debug: `58:DD:98:B7:B0:6E:90:7C:8B:75:AD:1C:5D:F5:40:48:A4:DF:18:27`
3. *OAuth client ID* of type **Web application**: this is the client Supabase
   verifies against. Copy its **Client ID** — it is `GOOGLE_WEB_CLIENT_ID` below.

**B. Supabase → Authentication → Providers → Google**: enable and paste the
**Web** client ID + secret.

**C. Environment**: put the Web client ID in `GOOGLE_WEB_CLIENT_ID` in the local
`.env` **and** in the `ENV_FILE` GitHub secret, so the CI-built APK includes it.

**D. Test**: `flutter run` or install the release APK, tap the Google button and
pick the account. No browser opens; you land on `/groups`.

Common errors:

- `ApiException: 10` / `DEVELOPER_ERROR` → the Android OAuth client's package or
  SHA-1 does not match the installed APK; add the SHA-1 of the key it was signed
  with.
- Supabase rejects the token → `GOOGLE_WEB_CLIENT_ID` is not the Web client that
  the Supabase Google provider is configured with.
- Nothing happens but no error → the user dismissed the picker (expected).

## 4. Free-tier guardrails (do not bypass)

- No polling; Supabase Realtime on events only, one channel per group.
- Exactly two `pg_cron` jobs a day, both already scheduled:
  `khatwa_distribute_daily_wird` (06:00 `Asia/Damascus` = 03:00 UTC) and
  `khatwa_midnight_job` (00:00 `Asia/Damascus` = 21:00 UTC). See
  `supabase/README.md`.
- Leaderboards are precomputed; never compute them on read.
- No `SELECT *`; paginate long lists; cache in the app.
- Record daily usage; alert at 70% and 90% of any free-plan limit. The alert is
  queued to the profiles flagged `is_app_admin`, so flag the owner's row once
  (the client cannot set it — it is not in the client write surface):
  `update public.profiles set is_app_admin = true where id = '<owner-uuid>';`.
  Without it the crossing is still recorded in `usage_alerts`, but no push goes
  out.
- Weekly `pg_dump` backup kept off-Supabase; keep the last 4 and test a restore:
  - `SUPABASE_DB_URL='postgresql://...' tool/backup_db.sh` dumps the `public`
    schema (gzipped) under `~/khatwa-backups` and prunes all but the last 4.
    The connection string is the Supabase "Direct connection" string; put it in
    the environment, never in the repo.
  - `SCRATCH_DB_URL='postgresql://localhost/khatwa_restore' tool/restore_check.sh`
    restores the newest dump into a scratch Postgres and prints the core row
    counts, so the restore is verified before it is ever needed (PRD §18.13).

## 5. CI

`.github/workflows/ci.yml` has three jobs. `verify` runs `dart format` →
`flutter pub get` → `build_runner` → `flutter analyze` → `flutter test`.
`detect` decides whether the run should publish (a `main` push whose
`versionCode` is already released is a hotfix and ships as an OTA patch instead
of a rebuild). `release` runs only when `verify` is green and `detect` agrees (on
a `v*` tag, a version bump on `main`, or a manual dispatch). It writes `.env` and
validates its keys, generates `android/`, writes `google-services.json` from a
secret and cross-checks it with `.env`, patches `android/` (see §2), restores the
OTA baselines, builds the arm64 APK with `flutter_patcher` (falling back to a
plain APK when the patcher toolchain fails) **and** the 32-bit APK with a plain
`flutter build`, signs both and verifies each certificate fingerprint, then
publishes `Khatwa.apk` (arm64, the patch host), `Khatwa-armeabi-v7a.apk` and
`update.json` to a GitHub Release.

A second workflow, `.github/workflows/patch.yml` (**OTA patch**), publishes a
signed background hotfix to installed builds — see `docs/RELEASING.md` and
`docs/OTA.md`.

Both jobs mirror the small update catalogs so the in-app fallback keeps working
when `github.com` is blocked: they commit `updates/update.json` /
`updates/patch.json` (served by jsDelivr and `raw.githubusercontent.com`) and
upsert an `app_catalogs` row in Supabase. The Supabase write needs
`SUPABASE_SERVICE_ROLE_KEY`; without it the step warns and skips. **No binary is
ever copied into Supabase** — catalogs are a few KB, while the APK is ~30 MB and
the free tier allows 5 GB/month egress.

Secrets: `ENV_FILE` (the whole `.env`), `GOOGLE_SERVICES_JSON` (the full
`android/app/google-services.json` — required for a release), the `ANDROID_*`
keystore variables, and `FLUTTER_PATCHER_KEYS` (the OTA patch-signing key; §7).
Optional: `SUPABASE_SERVICE_ROLE_KEY` for the catalog mirror.
Any missing or mismatched value fails the build fast with a clear message.

## 6. Startup errors on device

`lib/main.dart` hands off to `lib/core/bootstrap/`, which runs every startup
step with a timeout and its own error handling. If a step fails the app shows an
error screen (never a frozen splash) with the exact message, a **Retry** button
and a **Copy details** button — so a device with no `adb logcat` can still
report the cause. Supabase and local storage are critical; Firebase/FCM and the
in-app update check are non-critical, so they can be skipped with **Continue
anyway** even on a build without Firebase configured.

## 7. Release signing (already created)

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

## 8. OTA patch signing key (already created)

`flutter_patcher` signs every OTA patch with one Ed25519 key. The **public** half
is committed in `flutter_patcher.yaml` (`trust.patch`); the **private** half is
the `FLUTTER_PATCHER_KEYS` GitHub secret and is backed up **outside the repo**:

| Item | Value |
|---|---|
| Key bundle (secret value) | `~/keys/khatwa/flutter_patcher_keys.txt` |
| Public key | `~/keys/khatwa/flutter_patcher_pub.txt` |
| GitHub secret | `FLUTTER_PATCHER_KEYS` (base64 key bundle) |

The secret is already set. To restore or rotate it: `gh secret set
FLUTTER_PATCHER_KEYS < ~/keys/khatwa/flutter_patcher_keys.txt`. Rotating the key
requires shipping a new release (hosts keep the key they were built with). See
`docs/OTA.md`.

## 9. Image uploads (ImageKit)

Images are uploaded **from the app** (client-side upload) and served by
ImageKit. The app stores only the file URL. The private key never goes to the
device or this repo: the `imagekit-auth` Edge Function mints a short-lived
signature and the device posts the file straight to
`https://upload.imagekit.io/api/v1/files/upload`.

- URL endpoint: `https://ik.imagekit.io/HASAN`
- Keys live in the **service-role-only** `public.app_secrets` table (RLS on,
  no policies), inserted once with the dashboard SQL editor or the Supabase MCP
  `execute_sql` tool — never from the app and never in a committed file:

```sql
insert into public.app_secrets (secret_name, secret_value) values
  ('imagekit_private_key', 'private_…'),
  ('imagekit_public_key',  'public_…'),
  ('imagekit_url_endpoint','https://ik.imagekit.io/HASAN')
on conflict (secret_name) do update set secret_value = excluded.secret_value;
```

- Deploy after any change: `supabase functions deploy imagekit-auth`
  (already deployed). The function reads `IMAGEKIT_PRIVATE_KEY`,
  `IMAGEKIT_PUBLIC_KEY` and `IMAGEKIT_URL_ENDPOINT` from the environment
  first, then from the table, so moving to function secrets later needs no code
  change.
- ImageKit → *Upload API* handles the request; the signature authorises it, so
  no origin allow-list is needed for a native app.

Rendering: remote images always go through `KhatwaImage` /
`KhatwaAvatar`, which use one disk cache (`KhatwaImageCache`, a year, 400
objects). Avatars are requested at a fixed 240×240 face crop, so the same small
file is reused everywhere and appears instantly on later launches. After an
upload the bytes are seeded into the cache, so the new picture shows without a
second download.


## 10. The app admin (one-time, service role)

The platform app admin is a **server fact**, never a client decision. It is the
single flag `profiles.is_app_admin`, and exactly one person holds it. The app
never writes it: `authenticated` has no `UPDATE`/`INSERT` on that column, and a
trigger (`profiles_protect_app_admin`) refuses any change to it unless the
statement runs as a privileged role. There is no in-app way to grant it.

Promote the owner from the platform console — the SQL editor, the Supabase MCP
`execute_sql` tool, or any connection with the service-role key. Run it once per
promotion; the account must already exist (sign in once with Google first).

```sql
-- One targeted lookup by email (auth.users.email is unique) and one update on
-- exactly one row. Never a table dump, never a client call.
update public.profiles p
   set is_app_admin = true
  from auth.users u
 where u.id = p.id
   and lower(u.email) = '<the owner''s Google address>';
```

Verify with two targeted reads:

```sql
-- the row itself
select p.id, p.display_name, p.is_app_admin
  from public.profiles p join auth.users u on u.id = p.id
 where lower(u.email) = '<the owner''s Google address>';

-- and that nobody else carries the flag
select count(*) from public.profiles where is_app_admin;
```

The service-role key is never committed, never in `.env` for the app build, and
never in a migration — only in the console/CI secret store. To revoke the flag,
run the same `update` with `false` from the same console.

**Adding a second app admin** is possible (the trigger never blocks the service
role) but the panel is designed for one decision maker. Before doing it, read
`supabase/README.md` → *What the admin surface costs*.
