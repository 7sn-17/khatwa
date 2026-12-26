# Releasing Khatwa

Releases are fully automated: push a `vX.Y.Z` tag (or run the workflow
manually) and GitHub Actions builds a signed APK, writes the update manifest,
and publishes a GitHub Release.

## 1. Bump the version

Edit `pubspec.yaml`:

```yaml
version: 1.0.0+1
```

- `X.Y.Z` is the marketing version shown in the update dialog.
- `+N` is the Android `versionCode`. **It must increase** for every release; the
  in-app updater falls back to it when the marketing version is unchanged.
- A commit without a version bump does **not** create a newer update.

## 2. Write the release notes ("What's New")

Edit `release_notes/ar.txt` (Arabic). It becomes both the GitHub release body and
the `notes` field of `update.json`, which the in-app dialog shows as «ما الجديد».

**A "What's New" section is mandatory — on both channels.** No APK release and no
OTA patch may ship without one:

- a release → `release_notes/ar.txt` (the update dialog);
- a patch → `release_notes/patch_ar.txt` (the `notes` input of `patch.yml`; the
  design `whats_new_dialog.dart` shows it once after the patch applies).

Write it for the user: what changed and why it matters, in the app's own voice,
with no internal detail (no tiers, mirrors, hosts, URLs or HTTP codes).

Write the **body only**. The dialog renders its own
«ما الجديد في هذا الإصدار؟» title above your text, so never put a
"ما الجديد" heading in the notes file — it would appear twice.

### The shape of every release's notes

Three parts, in this order, and the third is fixed (owner, 2026-12-14 — the
1.0.2 shape, which they liked and asked to keep):

1. **A lead line** — one sentence in the app's voice, written fresh for this
   version, saying what it changes. It is the version's own title, so it must
   suit *this* release:

   > إصدار كبير في «خطوة»: صار للدعوة مكان، وللورد إيقاعه الصحيح، وعلى الأجهزة
   > الأقدم بابٌ يُفتح.

2. **Grouped headings** — a few short headings, each prefixed with a bullet
   point `•`, no emoji; under each, one or two lines saying what the member can
   now see or feel, with no repetition, no internal detail, and no external app
   or source names (never name Athkari):

   > • ترتيب جديد كلياً
   > لوحة واحدة للصفحات والنقاط والختمات والسلسلة والدعوات، بمنصّة للثلاثة
   > الأوائل وبطاقة «ترتيبك»، وتنقّل بين الأسبوع والشهر وكل الأوقات.

3. **The closing du'a, verbatim, every single release:**

   > نسأل الله أن يجعل «خطوة» عوناً لك على وردك، وأن يتقبّل منك.

The lead line changes; the conclusion is a **signature** — copy it exactly, never
reword it, never drop it, never swap it for a call to action.

A **patch** card (`release_notes/patch_ar.txt`) is the deliberate exception: it
stays short — grouped headings prefixed `•` only, no lead line and no closing —
because it is a card shown after a restart, not a release page.

## 3. Ship

Commit the version bump and notes, then push to `main`; the pipeline verifies
and publishes `vX.Y.Z`. You can also push a `vX.Y.Z` tag, or run it manually
(uses the `pubspec.yaml` version):

```bash
gh workflow run ci.yml --repo 7sn-17/khatwa
```

A **dual-track release** patches the 64-bit build in place and ships a full APK
for the 32-bit one. It was **not used for 1.0.3** (owner's decision, 2026-12-13):
that release was built for both architectures, because a full release for
everyone leaves a patch for the previous build with nothing to do — the app
steps aside for a newer full release. The mechanism below stays available for a
change that is genuinely 32-bit-only. When it is used, the 32-bit track goes out
from a short-lived branch, because a `main` push cannot carry the platform
selector and would publish both APKs anyway:

```bash
git checkout -b release/1.0.3          # bump `version` in pubspec.yaml, commit
git push -u origin release/1.0.3       # a branch push starts no run
gh workflow run ci.yml --ref release/1.0.3 -f platforms=arm32-only
# then merge the branch into main: that push finds the versionCode published
# and steps aside, so nothing builds twice
```

That run publishes **only** `Khatwa-armeabi-v7a.apk` under the new version, and
writes a catalog whose `apkUrls` carries only `armeabi-v7a` — so a 64-bit phone
on the patched build is answered *up to date* instead of downloading an APK over
itself. `docs/OTA.md` → *Dual-track releases* explains the whole rule.

### The 32-bit build can never sink the release — including when it is killed

The 32-bit step carries `continue-on-error`, and a step *after* it states in the
run summary whether the 32-bit APK is in the release. That is not belt-and-
braces, it is the fix for 2026-12-16: that run's 32-bit step was **SIGTERM'd by
the runner** (exit 143) ninety seconds in, which never reached the step's own
graceful fallback — it failed the job and skipped signing and publishing
altogether, taking the arm64 release down with a build nobody needed. A killed
step and a failed fetch now end the same way: `update.json` carries no
`armeabi-v7a` URL, a 32-bit device is answered *up to date* (never a 404), and
the arm64 APK ships. The job's budget is 75 minutes, and the disk the arm64 pair
left behind is freed before the third build starts.

### A failed run can spend a versionCode — and that is not a bug

If a release run dies **after** `Save OTA baselines` but before it publishes, the
`patches` release already holds a baseline for that `versionCode`. The next run
for the same `versionCode` may then be refused:

```
BASELINE_RELEASE_CONFLICT ... already archived with different content:
files.libapp.so; bump versionCode
```

That is the patcher protecting the patch channel: a baseline must describe the
exact binary that shipped. The `versionCode` was never published, so the fix is
the message's own advice — bump it (`1.1.0+12` → `1.1.0+13`). The stale baseline
is harmless: nothing ever shipped at that code, and the next run uploads an
archive that still contains it.

### Deleting a version and re-releasing it (owner, 2026-12-17)

A version can be **replaced** — the same version name, a corrected, complete
build — when the round's own work turned up problems worth fixing rather than
patching, and nobody has the build in hand yet:

```bash
gh release delete v1.1.0 --yes --cleanup-tag   # the release **and** its tag
# bump `version: 1.1.0+15` — the code must move: a rebuilt arm64 host cannot
# reuse a `flutter_patcher` baseline that is already archived, and an installed
# 1.1.0+14 must be offered the corrected build — then commit and merge to main
```

The `main` push publishes `v1.1.0` again, **complete**: both APKs, an OTA host,
a fresh catalog, a fresh Telegram post and new baselines. Two rules make this
safe rather than clever: never reuse a `versionCode` for a different build, and
never re-release a version members are already running — bump the version name
for that. The cost, stated plainly, is the window between the delete and the
publish (CI's own build time), in which `releases/latest/download/…` answers
404; the Telegram channel carries the same APK and is unaffected.

### The Telegram post is filled for you
Every release also posts the APK to the channel `https://t.me/khatwa_a`, because
`github.com` is blocked on some networks (Syria among them). The release run
writes the ready-to-paste post with `tool/telegram_post.sh` — the same reviewed
body as `release_notes/ar.txt`, plus the version line and the APK names — prints
it in the run summary under **Telegram post — ready to paste in the channel**,
and keeps it in the run's artifacts. **Your only manual step is uploading the
APK(s) to the channel and pasting that post.**

## 4. What CI does

Everything lives in the single workflow `.github/workflows/ci.yml`:

- **`verify`** — `dart format` check, `flutter pub get`, `build_runner`,
  `flutter analyze`, `flutter test`.
- **`detect`** — decides whether this run should release. A `main` push whose
  `versionCode` is already released is a hotfix: it ships as an **OTA patch**
  (the `OTA patch` workflow), not as a rebuild — rebuilding a released version
  would collide with its host baseline. A `vX.Y.Z` tag **that names this same
  commit** makes the `main` run step aside, so a main+tag push never publishes
  twice; a tag left on an older commit is a previous release of the same
  marketing version, so the newer `versionCode` still publishes (that is what a
  rebuilt binary under one version is).
- **`release`** — `needs: [verify, detect]`, and runs only when `detect` says
  so. **It aborts before publishing anything if the built host cannot take an OTA
  patch** (the strict golden rule: a release must always be `ota: true`; see
  `AGENTS.md` → *Strict Golden Rules* and `docs/OTA.md`). It:

1. writes `.env` from the `ENV_FILE` secret and fails if a required key is
   missing,
2. resolves deps and runs `build_runner`,
3. generates `android/` with `flutter create`, then runs
   `node tool/generate_brand_assets.mjs` to write the launcher icon, adaptive
   foreground, notification icon and launch background from
   `assets/icon/app_icon.png` (the mushaf needs no build-time fetch: its layout
   and its tafsir books are committed, and the app downloads only its page
   fonts),
4. writes `android/app/google-services.json` from the `GOOGLE_SERVICES_JSON`
   secret, validates it, and cross-checks it against `.env` (project id, Android
   app id, API key) so Firebase cannot be silently misconfigured,
5. runs `tool/patch_android_release.py` to set `minSdk = 24` and
   `compileSdk = 37`, register the
   Google OAuth deep link and the Arabic app label, add the `INTERNET` /
   `POST_NOTIFICATIONS` / `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` permissions, the
   FCM installation-id meta-data and the
   default notification icon/colour, apply the Google Services Gradle plugin (it
   requires `google-services.json`), and write the keystore,
6. restores the rolling OTA baselines from the `patches` release, then builds
   the arm64 APK with `dart run flutter_patcher build android` — a **patchable
   host**. If the patcher toolchain fails it falls back to a plain
   `flutter build apk --release --split-per-abi --target-platform android-arm64`
   and ships anyway (that build simply cannot receive OTA patches). After a good
   host build it archives the new baseline back onto the `patches` release. It
   then builds the **32-bit** APK with a plain
   `flutter build apk --release --split-per-abi --target-platform android-arm`
   (`armeabi-v7a`): a patch host is arm64-only, so this one is always a plain
   build and is updated by APK alone. A failed 32-bit build (a Maven `429`, say)
   is a warning, not a release failure: the arm64 APK still ships and
   `apkUrls` then omits `armeabi-v7a` rather than naming a missing file. Each
   Gradle/patcher attempt is capped at 12 minutes with live logs; only a
   network-failed fetch retries (up to three attempts), and a timed-out attempt
   stops instead of hanging the release job,
7. zipaligns and re-signs **both** APKs with `apksigner` using the upload
   keystore, then verifies each certificate fingerprint,
8. writes `update.json` — `apkUrl` for the arm64 build, `apkUrls` for both, and
   the `ota` flag — uploads the build artifact, and publishes the GitHub Release
   with `Khatwa.apk`, `Khatwa-armeabi-v7a.apk` and `update.json`,
9. mirrors the catalog, so the in-app fallback stays truthful: it commits
   `updates/update.json` (served by jsDelivr, Statically and
   `raw.githubusercontent.com`,
   pushed with `[skip ci]`) and upserts one `app_catalogs` row in Supabase when
   the optional `SUPABASE_SERVICE_ROLE_KEY` secret exists. **Only the tiny JSON
   catalogs are mirrored — never the APK or a `.fptc` patch** (Supabase's
   free-tier egress would not survive it; see `docs/OTA.md`). This step is
   `continue-on-error`, so a mirror hiccup never fails a release.

Required repository secrets: `ENV_FILE`, `GOOGLE_SERVICES_JSON` (the full
`android/app/google-services.json`), `ANDROID_KEYSTORE_BASE64`,
`ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `ANDROID_KEY_ALIAS`, and
`FLUTTER_PATCHER_KEYS` (the OTA patch-signing key bundle; see `docs/OTA.md`).
Optional: `SUPABASE_SERVICE_ROLE_KEY` — the Supabase last-resort catalog mirror
is skipped (with a warning) without it.

Mushaf: nothing to configure. The APK carries the layout pack and the two tafsir
books; the app downloads only the **page fonts** into the device's support
directory the first time each page is needed, and the repository variable
`FULL_MUSHAF_BUILD` (and the fetch step it controlled) is gone. See
`docs/mushaf-reader.md`.

## 5. How the in-app updater works

`lib/features/updates/`:

- **domain/update_manifest.dart** — `AppVersion` (semantic + build), tolerant
  `UpdateManifest` parsing, and the **ABI selection rule** (`apkFor`): the
  catalog's per-architecture URL wins, and when the catalog carries that map at
  all it is authoritative — a missing entry means "no build for this
  architecture", so a 64-bit device is *not* offered the 64-bit `apkUrl` by a
  32-bit-only release (that field is for pre-1.0.2 clients, and it always names
  an arm64 build). A 32-bit device is never sent to the 64-bit APK.
  `AndroidAbi.current()` (`dart:ffi`) says which one this phone is.
- **data/update_repository.dart** — waterfall: GitHub Releases API (conditional
  `If-None-Match`) → GitHub Atom feed when the API fails (e.g. rate limited).
  Only `https` APK URLs are accepted.
- **application/update_controller.dart** — Riverpod controller: 60-minute
  cooldown, ETag persistence, forced manual check.
- **presentation/** — `UpdateGate` runs a silent check after first frame and on
  resume; `update_dialog.dart` shows the version, notes and actions.

Behaviour:

- Background checks are silent; a failed background check never shows an error
  and retries on the next resume.
- A manual check (from Settings, once added) bypasses the cooldown and reports
  failures honestly.
- The dialog offers **Update now** (opens the APK URL in the browser; Android
  shows the install confirmation) and **Later**. There is no "skip this
  version": a newer release is always offered again on the next check.
- Release notes are decoded as explicit UTF-8 so Arabic is never corrupted.

## 6. OTA patches (silent background updates)

**Prefer an OTA patch over a new APK for any patchable (Dart/UI/asset-only)
change** against the exact installed build — the APK route is for native,
plugin, lockfile or removed-asset changes, or when no eligible host exists.
The owner approves the short `release_notes/patch_ar.txt` after the device
test before `patch.yml` publishes anything.

On top of the APK updater, Khatwa ships signed **over-the-air patches** via
`flutter_patcher`: Dart/UI/asset fixes downloaded in the background and applied
on the next launch, with automatic rollback and a "what's new" card. The two
systems are coordinated so an APK update always supersedes a patch. The design,
the patch runbook, baselines and signing keys are in
[`docs/OTA.md`](OTA.md); the workflow is `.github/workflows/patch.yml`.

## 7. Back up the keystore

The upload keystore lives outside the repo at `~/keys/khatwa/khatwa-upload.jks`;
its base64 copy is the `ANDROID_KEYSTORE_BASE64` secret. If it is lost, users
cannot install updates over the existing app without uninstalling first. Back it
up off-device.

## What's new is written for the member, not for us

Both channels carry the same notes (`release_notes/ar.txt` for a release,
`release_notes/patch_ar.txt` for a patch), and the rules are enforced, not
trusted:

* a **short friendly lead line** written fresh for that version, then **a few
  short headings each prefixed `•`** with one or two lines under each — only
  what a member can see or feel, no repetition;
* **Arabic only**, **no emoji**, concise;
* **no internal wording and no code terms** — no migration, RPC, CI, OTA, Edge
  Function, database, admin or penalty detail, no developer names, and no
  external app or source names (never name Athkari);
* a **release** closes with the du'a verbatim («نسأل الله أن يجعل «خطوة» عوناً
  لك على وردك، وأن يتقبّل منك.»); a **patch card** stays short, with no lead line
  and no closing.

`tool/check_release_notes.sh` is the single source of the rule: it fails on an
empty note or on a forbidden word, and `ci.yml` runs it in `verify` before
anything is built. `patch.yml` already refuses blank notes on its own. Keep the
forbidden list inside that script — one file, one place to change it.
