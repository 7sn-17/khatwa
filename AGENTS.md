# AGENTS.md

## What this repo is
**Khatwa** (خطوة) — a daily group Quran-wird app: a group picks a daily number of
pages, the app hands out the wird, members mark it done, and personal + group
streaks keep everyone going. Android only, Arabic only (i18n ready for English),
**free tier only**, no monetization.

Flutter app scaffold + planning docs. Requirements: `PRD.md` (authority for
behavior). Sequence: `tasks.md` (authority for order; mark done as `[x]`). Keep
the two in sync when requirements change.

**Starting fresh — a new agent, or a new session with no memory of this repo?**
Read **`AGENT_PROMPT.md`**: it is the standing brief. It lists every file worth
reading and in what order, the rules that must not be broken, how to verify
without a Flutter SDK, how to release or patch, a docs index ("which file answers
which question"), and the traps this project has already paid for. It is
documentation like any other: when the repo changes shape, update it in the same
change.

**The post-audit work lives in `docs/tasks/POST_AUDIT_ROADMAP.md`.** It is the
dedicated execution tracker for the improvements agreed after the 2026-12 audit;
`tasks.md` holds the historical, pre-audit build sequence and is not the tracker
for new work. The roadmap is a plan, never authorization to execute it.

**`tasks.md` is a plan, not a contract.** It was written before much of the work
existed, so parts of it are stale, already superseded, or simply not what a
professional app needs. Work the way a good engineer would for a product owner:
follow the *intent* and each stage's exit criteria, use judgement when an item
is outdated, and bring the plan up to date in the same change rather than
bending the product to match an old line. "Professional" is the bar — honest
states, verified behaviour, real data, docs that agree with the code — even
where the list is silent or wrong. Never do something worse *because* the file
says so, and never silently skip something the file asks for: either do it, or
say why and correct the file.

## Docs follow every change (do not skip)
After **every** modification, update the related files and documentation in the
same change — never leave them stale. A change is not finished until the code and
the docs that describe it agree:

- requirements/behaviour changed → `PRD.md` and the phase note in `tasks.md`;
- a task finished → mark it `[x]` in `tasks.md` (historical tasks) or in
  `docs/tasks/POST_AUDIT_ROADMAP.md` (post-audit tasks) (and add/adjust the
  phase's status note);
- schema, RPC, or scheduled job changed → the migration file **and**
  `supabase/README.md`;
- setup, CI, secrets, or signing changed → `README.md`, `docs/SETUP.md`,
  `docs/RELEASING.md`, and this file;
- a UI, design, or interaction change → the step write-up in `docs/`, and the
  design-system notes here / in `PRD.md` when tokens or shared widgets change;
- **a release or an OTA patch → a "What's New" section is mandatory.** Every
  shipped APK writes Arabic notes in `release_notes/ar.txt`, and every OTA patch
  writes `release_notes/patch_ar.txt`; those notes are what the user reads as
  «ما الجديد» (the update dialog for a release, the post-patch card for a
  patch). A release also bumps `version: X.Y.Z+N` in `pubspec.yaml`. Never
  publish a build or a patch with no notes.
  The files hold the **body only** — the dialog and the card render their own
  «ما الجديد في هذا الإصدار؟» title, so never repeat a "ما الجديد" heading in
  the notes. **The notes are for the member, not for us:** no migration, RPC,
  CI, OTA, Edge Function, database, admin or penalty wording, and no code terms.
  `tool/check_release_notes.sh` holds the one forbidden-word list and fails CI
  on an empty note or an internal word; `ci.yml` runs it in `verify`.

This list is not exhaustive: **if a change touches a documented area, update the
document that describes it.** Code and docs must agree before a change is done.

### Verification is on CI, not here
There is **no Flutter SDK, no Android SDK and no working analyzer** in this
checkout: `flutter analyze` / `flutter test` / `flutter build` cannot run here,
and a bare `dart analyze` cannot resolve the Flutter packages either. **Never
treat a change as finished until GitHub Actions is green** — run
`./tool/preflight.sh` (format **and** parse, plus the analyzer's 80-character
rule; it exits non-zero and prints the reason), push, and watch
`.github/workflows/ci.yml` (format → pub get → build_runner → analyze → test).
Iterate by pushing; do not try to run the SDK on the phone.

Never pipe a check into `tail`/`head` and read only the last line: that is how a
file with a syntax error (a bad `sed` range clipping a class's closing braces)
reached CI twice. Check the **exit code**, or use `tool/preflight.sh`, which
does.

**The SQL suites can run here.** Unlike the Flutter checks, the
`supabase/tests/*.sql` suites have a local, disposable harness:
`./tool/sql_tests_isolated.sh` builds a throwaway Postgres (unix socket only, no
credentials, no production) from `supabase/migrations/` plus
`supabase/tests/harness/supabase_shim.sql`, replays every migration, and runs
each suite against its own fresh copy. `net.http_post` is a no-op there, so a
notification poke can never reach FCM. Two suites are known-stale and documented
in `supabase/tests/harness/README.md`. See also `supabase/README.md`.

**The owner tests on the device; the report does not apologise for that.** The
owner personally runs every change on real hardware before review, so a report
must never carry "not tested on device" or "screenshots blocked" disclaimers.
End every report with a short, concrete **manual verification list** instead —
the exact steps the owner taps, in order. The automated bar is unchanged and
still required every time: `./tool/preflight.sh`, `flutter analyze`,
`flutter test`, and a full `./tool/sql_tests_isolated.sh` run.

## Environment reality (important)
This checkout lives on **Termux (Android arm64)** and has **no Flutter SDK and no
Android SDK** — only Dart 3.14, git, gh and node (Java and the Android SDK
are **not** present here). So:
- You **cannot** run `flutter pub get` / `analyze` / `test` / `run` here.
- `dart format lib test` **does** work and is what CI checks.
- `android/` is **generated, not committed**; `./tool/bootstrap.sh` (on a machine
  with Flutter 3.50.1) creates it and `tool/patch_android_release.py` patches it
  (minSdk 24 + compileSdk 37, the OAuth deep link, the Arabic label, the
  `INTERNET` / `POST_NOTIFICATIONS` permissions, the FCM installation-id
  meta-data plus the default notification icon/colour, the **local-reminder**
  permissions and the `flutter_local_notifications` boot/scheduled receivers,
  core-library desugaring, the `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` permission
  behind the one-tap «توفير الطاقة» prompt, and the Google Services Gradle
  plugin) before resolving deps. Bootstrap also runs `node tool/generate_brand_assets.mjs`
  (Node built-ins only) to draw the launcher icon, adaptive foreground,
  notification icon, launch background and the conventional launch-ground
  drawable from `assets/icon/app_icon.png`; the artwork is only scaled, never
  cropped or redrawn. The launch ground it writes (the brand emerald, day **and**
  night, with Android 12+'s system icon suppressed) must stay **exactly** equal
  to the Flutter splash's first frame — a flat `KhatwaColors.hero` with nothing
  drawn on it — so the native → Flutter handoff is invisible; nothing may be
  drawn inside that native frame (the splash sequence starts from nothing, so an
  icon there would flash away), and `test/brand_ground_test.dart` fails CI if the
  two colours ever drift. Nothing else is fetched before `pub get` any more:
  the mushaf is a bundled layout pack plus page **fonts** the app downloads
  itself (see the Mushaf bullet below), so `FULL_MUSHAF_BUILD` and
  `third_party/quran_data` are gone. Only the console steps stay manual (OAuth
  clients, `google-services.json`, the FCM API) — see `docs/SETUP.md`.

## Repository & branches
- The repo is **public** (owner's decision) and is used to distribute the app.
  Only client-safe code and docs belong here; secrets stay in the gitignored
  `.env` and outside the repo (see Confidentiality).
- Trunk-based on `main` (the default and only long-lived branch). Use
  short-lived feature branches → PR → `main`. A `dev` branch was removed and may
  return later; Dependabot targets `main`.

### Branch isolation policy (permanent — owner, 2026-12-14)
`main` is the stable production branch. It is protected by *policy* even where
GitHub branch protection is not configured (it currently is not).

1. **Never work directly on `main`.**
2. **Every development task uses an isolated branch.**
3. **Branch from the latest verified `origin/main`** (or an explicitly approved
   development base) — never from a stale local commit.
4. **Descriptive branch names**, one prefix per kind:
   `fix/…`, `feature/…`, `improve/…`, `test/…`, `ci/…`, `docs/…`.
5. **Keep unrelated tasks in separate branches.**
6. **Commit logically grouped changes.**
7. **Push development branches, never development changes directly to `main`.**
8. **Open a Pull Request targeting `main`** when a task is ready.
9. **Every Pull Request states** its test results, implementation details, risks
   and the files changed.
10. **The project owner must explicitly approve merging.**
11. **Never merge automatically — even when CI is green.**
12. **Preserve the stable `main` branch at all times:** no direct commits, no
    force-push, no reset, no merge without approval.

The prohibited operations on `main`: direct development, committing or pushing
development changes, unapproved merges, force-pushing, resetting to another
commit. Do not change GitHub protection settings without explicit approval.

**Roadmap-branch exception.** `development/post-audit-roadmap` (and the
`docs/post-audit-reconciliation` branch) is the one long-lived documentation and
governance branch. It holds planning documents only, is never used as an
implementation base, and every implementation branch still starts from the latest
verified `origin/main`.

### Validation policy (permanent — owner, 2026-12-14)
Before requesting review, every task must:
- run the relevant tests (`flutter test`, and the affected
  `supabase/tests/*.sql`);
- run static analysis (`flutter analyze`) and the format check
  (`./tool/preflight.sh`, identical to CI's `dart format`);
- inspect the **full diff** (`git diff main...HEAD`);
- confirm existing features still work;
- check for unintended file changes;
- check for exposed secrets (nothing sensitive tracked — see Confidentiality);
- verify the CI result for the branch.

Where a check cannot run in this checkout (no Flutter/Android SDK), say so and
let CI run it — never report a check as passed that did not execute.

### Documentation policy (permanent — owner, 2026-12-14)
After each approved implementation task:
- update the relevant **existing** documentation (see *Docs follow every
  change*);
- update `tasks.md` where appropriate (mark done `[x]` only when it is done);
- update project memory / architectural decision records where appropriate;
- never duplicate existing documentation;
- preserve historical decisions, and explain a change when one is made.

### Database engineering authority (permanent — owner, 2026-12-15)
**This replaces the earlier "database change approval" gate (owner,
2026-12-15b).** Routine database engineering is an engineering task, not an
approval: OpenCode carries out whatever an authorized development task requires
— **creating and modifying migration files**, applying them to a development,
test or the intended production database, and creating or changing **tables,
columns, indexes, constraints, triggers, RPCs, RLS policies and grants** — and
then runs the SQL tests and verifies that the schema, the migrations, the tests
and the application code agree. **Never stop for a routine migration's approval.**

The safeguards below are mandatory, and they are not a reason to ask for
approval — they are the conditions the work is done under:

1. Never expose, print, commit or leak a secret or credential.
2. Never use production data as a test environment.
3. Verify the target database and environment before executing a migration.
4. Preserve existing user data.
5. Prefer backward-compatible and reversible migrations.
6. Never silently drop a table, delete user data or destroy records; no
   destructive bulk operation without a demonstrably safe migration strategy.
7. Never run an irreversible operation without a safe migration and recovery
   strategy.
8. Verify the actual result — never assume a migration succeeded.
9. Never change the remote schema by hand, outside the repository's migration
   system.
10. Keep migrations, database tests, RPCs, RLS policies and application code
    consistent with one another.

If the target cannot be identified, credentials are missing, or a data-integrity
risk cannot be mitigated, stop **that one operation**, change nothing, and report
the exact blocker. That exception is never a reason to request routine approval.

## Commands (run where Flutter exists; same as CI)
```
./tool/bootstrap.sh                 # android/, brand assets, .env, pub get
dart run build_runner build --delete-conflicting-outputs   # codegen
dart format lib test                # format
flutter analyze                     # very_good_analysis + riverpod_lint
flutter test                        # tests
```
Generated `*.g.dart` / `*.freezed.dart` are gitignored — rerun `build_runner`
after changing models or `@riverpod` providers. CI =
`.github/workflows/ci.yml` (format → pub get → build_runner → analyze → test).

### Dependency governance (permanent — owner, 2026-12-15)
- Adding, removing or upgrading a dependency, or editing `pubspec.lock`, needs a
  stated reason and a green Lockfile run.
- Anything that changes the lockfile, build size, runtime behaviour, or OTA
  patchability needs **owner approval**; security updates are triaged promptly.
- `flutter_patcher` stays pinned exactly; never bump it without re-verifying a
  patchable host (Strict Golden Rules).

## Releases & in-app updates
- Bump `version: X.Y.Z+N` in `pubspec.yaml` before every release (`N` must
  increase; the updater compares semantic version, then `N`).
- **"What's New" is required on both channels.** A release writes Arabic notes
  in `release_notes/ar.txt` — they become the GitHub release body, the `notes`
  field of `update.json`, and the in-app update dialog. An OTA patch writes
  `release_notes/patch_ar.txt` — it is the `notes` input of `patch.yml`, and
  `whats_new_dialog.dart` shows it once after the patch applies. Notes are
  user-facing: say what changed in the app's own voice, with no internal detail
  (no tiers, hosts, URLs or HTTP codes). They are the **body only**: the dialog
  renders the «ما الجديد في هذا الإصدار؟» title itself, so never repeat a
  "ما الجديد" heading inside the notes file.
  **Every release's notes have three parts, and the last one is fixed** (owner,
  2026-12-14 — the 1.0.2 shape, which they liked):
  1. **a lead line**, in the app's voice, written fresh for this version and
     naming what it changes (1.0.2's was «إصدار كبير في «خطوة»: صار للدعوة مكان،
     وللورد إيقاعه الصحيح، وعلى الأجهزة الأقدم بابٌ يُفتح.»);
  2. the bullets;
  3. **the closing du'a, verbatim, in every release**:
     «نسأل الله أن يجعل «خطوة» عوناً لك على وردك، وأن يتقبّل منك.»
  The lead line changes with each version; the conclusion is a **signature** —
  never reword it, never drop it, never replace it with a call to action. A
  **patch** card stays short (no lead line, no closing): it is a card shown after
  a restart, not a release page.
- **The owner approves the «ما الجديد» text before publication.** No GitHub
  Release is published and no patch is shipped until the owner has approved
  `release_notes/ar.txt` (or `release_notes/patch_ar.txt` for a patch).
- `.github/workflows/ci.yml` has three jobs: `verify` (format → pub get →
  build_runner → analyze → test), `detect` (skip a `main` push whose
  `versionCode` is already released — it is a hotfix; also step aside when a
  `vX.Y.Z` tag is pushed alongside; and **never publish for a `pull_request`
  run**, which only checks a review branch — such a run used to start a release
  build, and only failed because that versionCode was already archived), and
  `release`, which starts **only if
  `verify` passes and `detect` agrees**, builds and signs **both APKs** — the
  arm64 `Khatwa.apk` as a **patchable OTA host** (`flutter_patcher`) and the
  32-bit `Khatwa-armeabi-v7a.apk` as a plain build —
  writes `update.json` (with `apkUrls` for both), and publishes a GitHub Release.
  Trigger a release with a `vX.Y.Z` tag, a version bump on `main`, or
  `gh workflow run ci.yml`. Needs the `ENV_FILE`, `GOOGLE_SERVICES_JSON`,
  `ANDROID_*` and `FLUTTER_PATCHER_KEYS` secrets (already configured).
- **Two architectures, and only one of them can be patched.** A release ships
  `Khatwa.apk` (arm64-v8a) and `Khatwa-armeabi-v7a.apk` (32-bit), and
  `update.json` names both under `apkUrls` while `apkUrl` stays the arm64 one
  (every install old enough to read only that field is arm64, from before the
  32-bit build existed). The app reads its own ABI once (`AndroidAbi.current()`
  over `dart:ffi`, behind `androidAbiProvider`) and `UpdateManifest.apkFor`
  resolves the URL **at parse time** — a 32-bit device is never handed the
  64-bit APK, because Android would refuse to install it; "no build for you" is
  answered as *up to date*, never as an error. **`apkUrls` is authoritative when
  present**: a missing entry means the release has no build for that
  architecture, and only a legacy single-APK catalog (no map at all) may fall
  back to `apkUrl` for a 64-bit device. That is what makes a **dual-track
  release** possible — the arm64 track goes out as an OTA patch, the 32-bit one as
  a full APK (bump `version` on a short-lived branch, then `gh workflow run
  ci.yml --ref <branch> -f platforms=arm32-only`; the branch push starts no run,
  and merging it to `main` afterwards steps aside as a hotfix). Keep it for a
  change that is genuinely 32-bit-only: `1.0.3` itself shipped **both** APKs
  (owner's decision, 2026-12-13), because a full release for everyone leaves a
  patch for the previous build with nothing to do — the app steps aside for a
  newer release. Whatever the shape,
  the 64-bit phone finds no arm64 entry and stays put, the 32-bit one updates,
  and a pre-1.0.2 client still installs the arm64 build `apkUrl` names. A
  `flutter_patcher` host is
  arm64-only by construction, so `PatchController` refuses to look for a patch on
  any other ABI (`_isPatchHost`): the 32-bit build is updated by APK and nothing
  else. Never add a per-ABI patch catalog — there is only ever one patchable ABI.
  **A failed 32-bit build never sinks the release**: it retries the engine fetch
  (bounded to three attempts, 12 minutes each) and then publishes arm64 only,
  with `apkUrls` carrying no `armeabi-v7a` entry (so a 32-bit device reads "up to
  date", never a 404). The arm64 host and OTA patch use the same 3-attempt /
  12-minute cap with live `tee`d logs; a timed-out attempt stops rather than
  stacking retries, so a stalled Gradle fetch can never hold the job for an hour.
  **And neither does a killed one** (owner, 2026-12-16d): the build has a **job of its own**
  (`arm32`), on a clean runner with no leftover Gradle daemons, its own cache
  and its own budget; it is `continue-on-error`, its APK travels to the publish
  job as an artifact, and the publish job depends on it with `always()` — so a
  SIGTERM from the runner, which never reaches a step's own fallback and on that
  day failed the whole release (arm64 included), now ends the same way a failed
  fetch does. Standing in one job, the 32-bit build was also the third full
  Gradle build there and resolved Maven from a cold cache: 429s, six attempts,
  no APK — the cache step is what fixes that, and the log is `tee`d so a kill is
  diagnosable instead of lost with the runner.
- In-app APK updater lives in `lib/features/updates/` (domain → data →
  application → presentation). Waterfall: GitHub Releases API → Atom feed;
  60-minute cooldown + ETag; compares semantic version then Android `versionCode`;
  "Update now" opens the APK in the browser (no silent install).
- **OTA patches** (same folder): signed Dart/asset hotfixes via `flutter_patcher`,
  downloaded in the background — resumable across a process kill (bytes land in
  `.part`, resume with an HTTP `Range`), atomic install, retries with exponential
  backoff **+ jitter**, and a **size-gated parallel-chunk fast path** (2–3 range
  chunks only at ≥ 8 MB on a range-capable server, always falling back to the
  single stream) — applied on the next launch with automatic rollback, a "what's
  new" card once per patch, a quiet progress strip, and — crucially — **an APK
  update always supersedes a patch**, so the user never sees two prompts.
  **Deliberately no foreground service / persistent notification**: a patch is a
  few MB, so it continues while the app is alive in the background and resumes
  after a kill. Publish a hotfix by committing to `main` (no version bump) and
  running `.github/workflows/patch.yml`. See `docs/OTA.md`.
- **Default to OTA for patchable changes (owner, 2026-12-20).** A Dart/UI/
  asset-only change that is eligible against the exact installed build ships as
  an OTA patch (`patch.yml`), not a new APK version — avoid APK releases for
  things the patch channel can carry. Bump `pubspec.yaml` only when the change
  cannot be patched (native code, a plugin or lockfile change, a removed asset,
  or another non-patchable change). Patches still require owner-approved short
  notes in `release_notes/patch_ar.txt`.
- Versioning *is* the release trigger: a commit without a version bump does not
  produce a newer APK; it is delivered as an OTA patch instead.
- **Update load is bounded on purpose** — a growing user base must not hammer the
  mirrors. The APK catalog is checked at most **once per foreground session** and
  not more often than every **60 minutes**; the OTA catalog at most once per
  resume and no sooner than **30 minutes** after the previous check, and a cold
  start skips it if one ran within **5 minutes + a per-process random jitter**
  (a hotfix still lands fast, but an app that Android kills and reopens all day
  does not re-read the catalog every time; the jitter stops a fleet that opens
  together from hitting one mirror at the same second). Every catalog request is
  **conditional** (`If-None-Match`), so an unchanged catalog answers `304` with
  no body — `MirroredJsonFetcher` caches the last body and validator per tier in
  memory. GitHub stays the *first* tier deliberately: it is the freshness
  authority, and jsDelivr caches `@branch` URLs for hours. The mirrors behind it
  exist for networks where GitHub is blocked, not to carry normal traffic. See
  `docs/OTA.md` → *Scheduling* and *Conditional requests*.
- **OTA health is checked on every release, not hoped for.** Three rules keep
  patching possible, and one check proves it:
  1. every CI job is pinned to **`ubuntu-24.04`** — never `ubuntu-latest`, which
     moves and drifts the generated `android/` folder away from the host's;
  2. `flutter_patcher` is pinned **exactly** in `pubspec.yaml` (`1.1.3`, no
     caret) **and `pubspec.lock` is committed** — a different patcher version,
     or any other plugin resolving differently, counts as a *native* change and
     makes `patch` refuse (`PATCH_NATIVE_CHANGE`, which is how the 1.2.3+31
     patch was refused over a drifted `sqflite`). The phone checkout has no
     Flutter SDK, so the `.github/workflows/lockfile.yml` job is what resolves
     and commits the lock; it runs on every `pubspec.yaml` change and on demand.
     Release, patch and verify all resolve with `flutter pub get
     --enforce-lockfile`, so a stale lock fails the run loudly instead of
     silently re-resolving. **After editing `pubspec.yaml`, run the Lockfile
     workflow (Actions → Lockfile → Run workflow) and let it commit before
     relying on patching**;
  3. **never pass a strategy to `patch`** — it has no `--strategy` option; the
     strategy comes from the baseline the host wrote (`build --strategy so`).
  The release job then runs one `patch` against the host it just built (expected
  answer: `PATCH_NO_CHANGES`, which *is* the healthy result) and writes
  **OTA health: OK** or **OTA health: FAILED — this host is not patchable** into
  the run summary. `FAILED` means that build can never be hot-fixed: fix the
  cause and ship a new host. The full checklist and the
  `PATCH_NATIVE_CHANGE` triage order are in `docs/OTA.md` → *Keeping OTA
  healthy*.

## Confidentiality (never commit)
This is a **public** repo. Only client-safe code and docs belong here. Never
commit: `.env` or real keys, the Supabase `service_role` key, Firebase
service-account JSONs, `google-services.json`, keystores (`*.jks`/`*.keystore`),
`key.properties`, the OTA patch **private** key (`FLUTTER_PATCHER_KEYS`), or any
credential/token. Put real values in the gitignored `.env`; commit only
placeholders in `.env.example`. If you are unsure whether a file is sensitive,
keep it out of the repo and document how to obtain it locally.
The release upload keystore lives **outside** the repo at
`~/keys/khatwa/khatwa-upload.jks`; the OTA signing key bundle at
`~/keys/khatwa/flutter_patcher_keys.txt`. See `docs/SETUP.md` §7–§8.

## Architecture (enforce this)
Strict downward dependency: **ui → logic → data**. Do not skip layers.
- `lib/ui/` — screens/widgets only. **Never import `data/` or `supabase_flutter`**;
  call logic providers instead. This lets the whole UI be replaced (Phase 7)
  without touching the backend. `lib/ui/models/` holds the design's presentation
  models (`UiGroup`, `UiMember`, `TodayWirdView`, …) plus the pure mappers that
  build them from logic/data entities: that is how a screen shows real data
  without its design changing. **The demo layer is gone and must not come back:**
  `lib/ui/placeholder/placeholder_data.dart` and `lib/logic/demo/demo_state.dart`
  were deleted in the Stage B live-data pass, and no screen may import a
  placeholder again — bind every value to a real provider (see `tasks.md` Stage B).
- `lib/logic/` — Riverpod providers/controllers and services. Talks to `data/`.
- `lib/data/` — `models/`, `repositories/`, and the only `SupabaseClient`
  (`supabase/supabase_service.dart`). Only this layer touches Supabase/Firebase.
- `lib/core/` — config, constants, theme, router.
- **Mushaf:** one **text** reader, drawn from a bundled layout pack plus one
  downloaded font per page. `assets/qcf/` holds the pack (604 page files, ~4 MB:
  every word's page-local glyph code and its plain text, generated and validated
  by `tool/build_qcf_pack.mjs`), and the 604 QCF v2 page fonts (~0.33 MB each) are
  the **only** thing downloaded — never bundled, never a page image. Beside the
  layout sit the **two bundled tafsir books** (`assets/tafsir/`: التفسير الميسر
  default and المختصر — both from QuranEnc, both **unmodified**, each naming its
  publisher and edition, generated and validated by `tool/build_tafsir_pack.mjs`),
  so the bar's «تفسير» answers with no connection; `data/tafsir_source.dart` is a
  **registry**, so a further book is data, and the rest (ابن كثير، الطبري، السعدي)
  arrive as downloads, never bundled. Bundling the corpus is deliberate: an
  explanation the member can read offline is worth its ~4 MB of APK, and the
  source's terms allow republication unmodified with attribution.
  `lib/features/mushaf/` holds the whole feature (see `docs/mushaf-reader.md`),
  and every entry point — اقرأ الآن, the Mushaf tab, a bid, a deep link — goes
  through `openMushafReader`, the single way in. Never add a second reader, a
  WebView, or an image viewer, and **never draw app text on a page** (the surah
  band is the owner's approved artwork, and the basmala is the page's own). A
  glyph is meaningful only in the font of its own page (`QCF_P002`), so a page is
  never drawn in another page's font, and `QcfFontLoader` loads a family only for
  a page that is actually rendered — the page on screen and its neighbours, never
  a list, a grid or a thumbnail.
  **The surah band is the approved image, not a drawing.**
  `assets/images/surah_header_light.png` and `surah_header_dark.png` (819 × 92,
  the owner's own artwork) are used **verbatim**, light in light mode and the
  deep-green one at night, with the surah's name placed inside their empty
  cartouche (`presentation/surah_header_band.dart`; the cartouche sits at
  0.170–0.830 of the width). Never redraw it, never restyle it, never substitute
  a second band, never stretch it off its aspect, and never let it touch the
  screen's edges: it is measured against the page's own side inset
  (`_PageFrame.bandSide`) so the whole artwork shows (owner, 2026-12-17: at a
  full page's line height it was wider than the phone and `cover` cropped it
  flush against both sides).
  **A page wears only two strips** (`_PageFrame` in `qcf_page_view.dart`): the
  script **fills the screen** — no margin, no rule, no frame (owner,
  2026-12-16c: «remove the page frame borders and margins entirely») — with a
  thin strip at the top carrying «سورة …» on the right and «الجزء …» on the left
  and one at the bottom carrying the page's own number in the Arabic-Indic digits
  of print. **The strips clear the system bars** (`_PageFrame` takes the view
  padding): the paper still reaches the screen's edge, but the print sits below
  the status icons and above the gesture bar, because under them it is unreadable
  (owner, 2026-12-17: «سورة …» and «الجزء …» were «غير واضح» and the page number
  sat inside the navigation bar). The surah's name is **print**, set in the
  Quranic naskh the app bundles (Amiri, OFL, `assets/fonts/amiri/`), and the
  strips never scale with the system font, so a large text scale cannot spill
  them over the script. One
  script size for the whole mushaf — computed against a **full page's** fifteen
  lines — so the two eight-line openings keep it and sit as a **centred block**,
  never eight lines stretched over the height with voids between them. The
  **basmala** is `assets/images/basmala.png` — the print's own mark from the
  fonts' repository, grey-and-alpha, tinted by the page's ink — never re-typed
  app text.
  **A page turns under the finger.** The drag moves the pager itself, 1:1, in all
  three reading directions, instead of being measured and released as a jump; on
  release the turn completes or returns, decided by the distance travelled *and*
  the throw, with a settle that is quick and proportional to what is left (owner,
  2026-12-17: «متناسق مع حركة اليد… وسرعته»). The account's position and the
  wird's progress are committed when the pages **settle** (`_commitPage`), never
  by `onPageChanged` — which fires at the halfway point of a drag, and a page the
  member pulled back is a page nobody read.
  **The position is one, and it belongs to the account**: the page the member was
  *last shown* — wird, mazayada, a surah jump, plain navigation, backward turns
  included — is saved the moment it changes (never on an open, never on a daily
  reset) and held against `profiles.id` in the private `reading_positions` table,
  so `openMushafReader` resumes it on any device (`resumeFromSaved: true`, the
  default; only a caller that means one exact page — the tab's surah/juz/search
  entries — passes false). The device answers first and the account is asked
  behind the first frame; a stale value never overwrites a newer one. Never add a
  second position, per-activity positions, or a device-wide one. The
  tab's **الأجزاء** section is the only road to the ajza' (never a second entry
  card), its three quick tools are three separate cards, and its **الصفحات** grid
  is 604 **page tiles** — the page number and the surahs on it, in Khatwa's own
  type, with no thumbnail and no font load. A page leaves the phone only through
  `presentation/mushaf_share_image.dart`, which captures the page's own
  `RepaintBoundary` (paper, subtitle band, basmala and lines; never the chrome and
  never the selection bar), and an ayah leaves it only through
  `presentation/share_ayah_card.dart`, which **paints** the card with a
  `PictureRecorder` rather than capturing a widget.
- **The mushaf's text is selectable, because it is text.** A page is glyph codes,
  so selection is **whole ayahs** and the readable text is always the pack's plain
  `text` field — never the glyph string. **Two taps on an ayah select it** (owner,
  2026-12-17 — one tap selected too eagerly while reading: a page is turned, and
  the chrome raised, far more often than an ayah is marked); **one tap** dismisses
  an open selection, else toggles the chrome, and waits out the double-tap window
  because on a word it may still become a selection; **two taps on the page's own
  paper** are the fit ↔ zoomed toggle; the handles snap to ayah boundaries and
  take a **finger-sized** touch area, not a pixel one. The tap is detected in the
  page, not through Flutter's `onDoubleTap`, which would take every tap — and a
  zoomed page's drag — out of the page's own gesture handling.
  The words are measured against the page's own `Stack`, which **must carry
  `_stackKey`** — without it every rectangle is empty and nothing can be selected
  at all (the bug the owner found on device; `qcf_page_selection_test.dart` holds
  it down). **A handle drag is anchored** (owner, 2026-12-16c): the end that is
  not being dragged is taken **once**, when the gesture begins, and both ends are
  never re-derived from the selection being changed — and the selection lives in
  its own listenable (`_selectionNotifier`), so a drag redraws a wash and two
  handles instead of the eighty text runs a page is made of. The picker decides
  by the **line** before the word, so a finger dragged down the page moves the
  end to the ayah under it. The bar is cream with an emerald accent in light mode
  and deep green
  in dark — **never an emerald ground in light** (owner, 2026-12-16) — and holds
  no diamond/square/line motif. An ayah bookmark draws a slim emerald ribbon in
  the page's margin, never over a word. Copy, the ayah card and the search hit
  all read the same plain text.
- **Recitation follows the voice, not an estimate.** The bar's «استماع» plays the
  selected ayah from the **surah's one continuous file** and reads the highlight
  from the same document's **word timings**; a reciter whose source carries only
  verse timings marks the **whole ayah** — a word is never invented. The reciters
  are a **bundled list** (`data/recitation_reciters.dart`), verified per reciter
  against the source itself and split by what the highlight will do —
  `kWordReciters` (a window for every word) and `kAyahReciters` (the ayah's
  window) — forty-one of them, with a search field in the picker. Four are
  served by MP3Quran v4 (`ReciterSource.mp3quran`): إسلام صبحي (١٠٩ سور),
  منصور السالمي, محمد اللحيدان, محمد أيوب; the rest use Quran.com QDC. The
  audio is streamed from the source and **never rehosted**, and only the small
  timings document is cached (`data/recitation_store.dart`), so a surah listened
  to once plays offline. **The hosts were audited for a blocked network** (owner,
  2026-12-16d): the timings and catalog API is `api.qurancdn.com` (plus
  `api.mp3quran.net/v4` for the MP3Quran reciters), and the audio is served by
  `download.quranicaudio.com` / `cdn.mp3quran.net` (**BunnyCDN / MP3Quran**, no
  `github.com` anywhere in the path, and it answers HTTP `206` — measured), so
  nothing in recitation depends on a host Syria blocks. **Media notification:**
  previous/next move a whole **surah** (custom Media3 commands handled by Dart,
  never ExoPlayer's own seek-next which restarted verse one); the controller
  commits the target before the network read, generation-guards navigation
  (`_navigation`) and keeps the intended play/pause state (`_playWanted`), so
  rapid taps cannot resolve out of order, pause playback or reverse direction;
  each reciter carries a free portrait URL (`Reciter.photoUrl`, QuranCDN /
  Way2Quran) used as notification artwork, with a painted emerald/gold name card
  when no photo exists. **A member may also
  download a reciter whole**
  (`data/recitation_audio_store.dart` + «تحميل القراء» in Settings → القراءة):
  one reciter at a time, surah by surah, sizes from the source's own catalog,
  written `.part` first and renamed when whole, and the player prefers the stored
  file over the network. **A killed download resumes**: a `.part` is continued
  with an HTTP `Range` from the byte it stopped at (a `200` to a ranged request
  means the whole file, and a `416` starts that surah over), and **the transfer
  is the only authority on completeness** — every byte the response promised, or
  the part stays for the next attempt. Never compare the length with the size the
  source's catalogue reports: those figures are stale in *both* directions
  (Al-Fātiḥa 839,808 catalogued against 793,327 served; Āl ʿImrān served larger
  than its entry), and trusting them refused every surah after fetching it, which
  is why «تحميل القراء» downloaded nothing at all until 2026-12-17. The figures
  are a **label** («صوت المصحف كاملاً ≈ …»: 114 files, ~15 hours, 1.6–3.3 GB per
  reciter), and the progress bar counts **surahs**, with the surah in flight
  adding its own share, so a finished download reads 100%. The player is a
  **floating card**
  (`presentation/recitation_card.dart`): the member drags it anywhere and its
  place is kept on the device, and the reciter is changed by a **named button of
  its own** — never by tapping the sheikh's name. The page's wash listens to
  `RecitationController.cursor` **alone** (a `ValueNotifier`, five word changes a
  second) while the reader watches only the *ayah*, so a moving highlight never
  rebuilds a page. An ayah split across two printed pages counts from the
  **ayah's** first word, not the page's. Background playback is a **native Media3 MediaSessionService + ExoPlayer**
  (`tool/android_assets/kotlin/KhatwaPlayback.kt`), started from Dart through
  `lib/core/media/audio_playback.dart`. It owns the only player and the
  foreground media notification; `just_audio`/`audio_service` are removed.
  The service **must `addSession(session)`** in `onCreate` (and re-add on
  `load`/`play` after a stop removed it): `MediaSessionService` only posts
  its MediaStyle card and foregrounds itself for added sessions, and this
  app never creates a `MediaController` — without `addSession` the audio
  played with no notification or lock-screen/One UI controls at all (owner,
  2026-12-19, after three failed fixes; `test/core/media_notification_guard_test.dart`
  holds it). `KhatwaNotificationProvider` uses the fresh
  `khatwa_media_playback` channel at IMPORTANCE_DEFAULT + VISIBILITY_PUBLIC
  (never LOW, which One UI hides, and never the shared `default_channel_id`,
  whose importance may already be frozen at LOW on a member's phone), and
  exposes previous-surah / play-pause / next-surah / stop (the custom commands
  cross to Dart, which knows the reciter and surah catalog);
  `onTaskRemoved` keeps a playing recitation (card and stop stay reachable)
  and stops a paused one. The manifest also declares Media3's
  `MediaButtonReceiver`.
  `MainActivity` is the standard `FlutterActivity`; the manifest declares
  `KhatwaPlaybackService` with `foregroundServiceType="mediaPlayback"` and the
  Media3 session intent filter. Never reintroduce a Dart `AudioPlayer` as a
  second playback path, never fetch audio through our server, and never cache
  the audio itself except through the member's own download.
- **The tab's one search field answers several kinds of question.**
  `parseMushafQuery` (a pure function in `data/mushaf_metadata.dart`) reads the
  field: words → the āyah text search; «البقرة» or «36» → the surah (the list
  filters, so a name stays a name); «البقرة ٢٥٥», «2:255», «٢:٢٥٥», «سورة البقرة
  آية ٢٥٥» → that āyah, opened on its page **with the āyah marked**; «الجزء ٣» →
  the juz; «صفحة ٣٠٠» or «300» (above 114) → the page. Áyah, juz and page get one
  card that goes straight there, because they have no list of their own. Every
  comparison is **folded** (`normalizeArabicForSearch`: no diacritics, no hamza
  forms, no ta' marbuta or alef maqsura, Arabic-Indic **and** Persian digits read
  as Latin ones, Latin in one case), so `٢:٢٥٥`, `2:255` and «البقرة ٢٥٥» are
  one āyah — an āyah reference is resolved through the printed index
  (`qcfAyahAt`), which is the only thing that knows a page number, and a result
  is named «آية …».
- **The mushaf's own download answers the member.** The row in Settings →
  القراءة starts the sweep and says so at once (a toast, a spinner, a bar), and
  the shade's notification carries **working** «إيقاف مؤقت»/«متابعة» and «إلغاء»
  — the actions travel back through the same `khatwa/download_service` channel to
  the queue (`QcfDownloader.pause`/`start`/`cancel`), so the notification never
  pretends to have stopped something it cannot see. A paused sweep keeps its
  notification (a held state, not an end); a cancelled one takes it down and
  leaves what landed. A page the reader is looking at is fetched by `fetchNow`,
  outside the sweep, so holding or cancelling never leaves a member on a page
  that will not load.
- **Reading is sequential, and reaching past the portion asks the question.** A
  page inside the wird counts only when it is the one after the page already
  read; skipped pages are never credited and cannot make `isComplete` true
  (`WirdReading`). The reader counts its opening first page so the first turn
  advances the run. **Reaching any page beyond the wird's last page raises the
  two-action completion card** — «إنهاء الورد» or «مزايدة» — once per opening,
  even if the run was not read in full; the card says «أتممت وردك اليومي» when
  `isComplete` and «وصلت إلى ما بعد ورد اليوم» otherwise. The old
  `mushafJumpNotReading` toast is gone (it had replaced the card and fired on
  the first normal page turn because the opening page was not counted). A wird
  session opens at the wird's own first page whenever the saved position is
  outside it, because the saved position is account-wide and freely movable — it
  can neither seed nor skip today's wird. A mazayada counts the next page only,
  for the same reason (owner's report, 2026-12-15; card restored 2026-12-19).
- Strings live in `lib/l10n/*.arb` (Arabic-first). **A time the member reads is
  a twelve-hour clock** (`clockLabel`, `lib/core/time/clock_label.dart`): `1:05
  مساءً`, never `13:05`, with the ARB's own «صباحًا»/«مساءً» words. Only the
  *display* is twelve-hour — `HH:mm` stays the shape that is stored, sent,
  compared and scheduled (reminder values, Damascus columns, the day logic), and
  a countdown (`02:14:00` left) is a duration, not a clock, so it keeps its own
  shape. The group log and the reminders screen both call the one helper.
  **A finish time is the helper's job too**: `finishedAtText(hhmm, l10n)` is the
  one way a screen says *when* a member finished, because the server's `HH:mm`
  was once passed straight into the label and the member roster kept printing
  `17:45` after the twelve-hour rule landed (owner's report, 2026-12-13). Never
  call `finishedAtLabel` directly outside it — `test/ui/raw_clock_guard_test.dart`
  fails the build if any screen under `lib/ui` does.
  **Tone:** buttons, labels and
  settings copy are clear Modern Standard Arabic (negation is «لا يمكنك…», never
  «ما يمكنك…»), while a warm, human message — a notification, a congratulation, a
  nudge — may be Levantine, because that is how the app talks to a friend. Do not
  "correct" Levantine warmth into stiff MSA, and do not let a label drift into
  dialect. Generated
  `app_localizations*.dart` is gitignored; produced by `flutter pub get`.
- **Imports:** use absolute `package:khatwa/...` imports (never relative), and
  `package:material_ui/material_ui.dart` (not the deprecated
  `package:flutter/material.dart`); `package:cupertino_ui/cupertino_ui.dart`
  for Cupertino. Both are official `flutter.dev` packages since Flutter 3.47;
  `GlobalMaterialLocalizations` comes from `material_ui`,
  `GlobalCupertinoLocalizations` from `cupertino_ui`.
- **Codegen:** models are `freezed` + `json_serializable` (snake_case via
  `build.yaml`); providers are `@riverpod`. Edit annotated source, then run
  `build_runner`. Lints are `very_good_analysis` (strict) + `riverpod_lint`.
- **Backend:** `supabase/migrations/` holds the schema applied to the remote
  project, and `supabase/functions/` the Edge Functions (see
  `supabase/README.md`). Never hand-edit the remote schema without a migration.
- **Firebase/FCM:** the only entry point is `lib/logic/services/`. The device is
  addressed by its **Firebase Installation ID (FID)** — `getToken()` is
  deprecated — and the FID is only ever delivered through `onRegistered`
  (`register()` does not return it). `DeviceRegistration` subscribes to that
  stream for the whole session and uploads **every** FID it receives; at
  sign-in it first uploads the cached one, because the server's row can be gone
  (a restore, a wipe, a prune) while the phone still holds the id. Never make the
  upload depend on a single event: on an already-registered instance no new
  event is emitted, so `registrationId()` falls back to `unregister()` +
  `register()`, which reuses the same FID. The device registers its FID with
  Supabase on sign-in (`DeviceRegistration` + `ui/widgets/device_registrar.dart`)
  and the `send-notifications` Edge Function is the only thing that talks to
  FCM — it sends `message.fid`, never the deprecated `message.token`, and a
  member with no registered device still gets the row in the inbox instead of a
  silent `skipped`. The profile card shows whether notifications are ready.
- **Updates:** everything lives in `lib/features/updates/` (a self-contained
  feature, not part of ui/logic/data): the GitHub APK updater and the
  `flutter_patcher` OTA flow behind a `PatchEngine` interface. The `UpdateGate`
  sits above the router in `lib/app.dart`; `main.dart` arms crash protection via
  `PatchBootstrap` before `runApp`. Keep OTA fail-soft: it must never block a
  screen or crash the app. See `docs/OTA.md`.
- **Update catalogs go through mirror tiers, free mirrors first:** `update.json`
  and `patch.json` are read in order — **jsDelivr → Statically →
  `raw.githubusercontent.com` → GitHub Releases → Supabase** (`app_catalogs`) —
  by one shared fetcher (`data/mirrored_json.dart`), silently and with per-tier
  timeouts + backoff. The order is a product rule, not a preference:
  `github.com` is **blocked on some networks (Syria among them)**, so the
  authority being first left a blocked member with nothing while a good copy sat
  on a CDN they can reach (owner, 2026-12-16d). jsDelivr and Statically are not
  GitHub; `raw.githubusercontent.com` and `github.com` are. The cost is
  freshness: a CDN may serve the previous catalog for hours, so CI **purges the
  jsDelivr copy** as it commits the new one (`purge.jsdelivr.net`), and the
  remaining lag can only *delay* a notification, never name a wrong version.
  Only those few-KB JSON documents are mirrored: **the APK and the `.fptc`
  patch are never copied into Supabase** (free-tier egress), and jsDelivr cannot
  serve release assets anyway. CI keeps the committed `updates/*.json` copies
  and the `app_catalogs` rows in sync with each release/patch.
- **The binary has a second door, and it is always open.** `github.com` blocked
  means the APK URL the catalog names cannot be fetched, so the release is also
  posted by the owner to the Telegram channel **`https://t.me/khatwa_a`**
  (`AppConstants.telegramChannelUrl`, the same address on the website):
  the update dialog keeps «تحديث» and «لاحقاً» and **always** shows
  «تحميل من تيليجرام» beside them — never only after a failure, because whether
  GitHub answers on the member's own connection is not knowable from here —
  and the release run **fills the ready-to-paste channel post**
  (`tool/telegram_post.sh`, printed in the run summary), leaving the owner one
  manual step: upload the APK and paste it.
- **One long-lived HTTP client:** the update feature shares a single keep-alive
  `http.Client` and **never** closes it from a provider's `onDispose`. Closing
  the client while a request is in flight is what produced `Bad state: Client
  is closed`; providers come and go, the process owns the client.

## Design system

The design the app ships lives in `design_reference/`
(`khatwa-desingn.html` — the reference prototype — and
`khatwa-design-handoff.md`, the behaviour spec). It is the app's **design
identity** — the colours, type, spacing and components Khatwa is known by — and
screens are implemented **natively** against it, never by copying the
HTML/CSS/JS and never in a WebView.

**OpenCode is the design authority** (owner, 2026-12-15b). It designs,
redesigns, implements and improves the interface and its behaviour
independently, judging by the product requirements, the architecture, usability
and accessibility, Arabic typography and RTL behaviour, visual consistency, and
performance and maintainability. A specialised design tool or an **external
design approval is not required**, and a screen is never blocked waiting on
design sign-off.

- A design decision the product owner has **explicitly requested** is a
  requirement and is honoured as one; this authority never overrides a stated
  feature requirement or an accessibility/usability need.
- Keep the app recognisably Khatwa: extend the tokens and the shared widgets
  rather than inventing parallel ones, and hold the quality bar below.
- A redesign is allowed when it is the right engineering answer — it is no
  longer gated behind "a verified defect or an approved requirement", though a
  change that is only taste still earns its keep through the same bar as any
  other work.

- **Tokens:** `lib/core/theme/design_tokens.dart` is the single source of truth
  (`KhatwaTokens` light + dark, `KhatwaRadii`, `KhatwaSpace`, `KhatwaMotion`,
  `KhatwaText`). Widgets read them via `KhatwaTokens.of(context)` and never
  hardcode a colour, radius or size. `app_theme.dart` builds both `ThemeData`s
  from the same tokens, so light and dark can never drift apart. The flat
  semantic colours a screen needs by name (`KhatwaColors.heart`, `.gold`,
  `.freezeBlue`, …) live in `app_theme.dart` in light/dark pairs — add a pair
  rather than writing a literal in a widget. `KhatwaColors.hero` is frozen:
  the **native** launch ground is generated from it and
  `test/brand_ground_test.dart` holds the two together.
- **Fonts:** IBM Plex Sans Arabic (400/500/600/700) is **bundled** in
  `assets/fonts/ibm_plex_sans_arabic/` — never fetched at runtime (the app is
  offline-first). **Amiri** (400/700, OFL, `assets/fonts/amiri/`) is the Quranic
  naskh the app sets **print** in: a surah's name on the page and inside the
  approved band's cartouche, and the ayah quoted in the tafsir sheet — a mushaf
  page itself is drawn entirely in its own page font, and everything the member
  taps stays in the app's own face.
- **The bottom bar's third destination is «مجموعات», not «مجموعاتي».** The two
  used to share one string, so the tab and Today's own groups section read as the
  same thing. The tab now takes `l10n.groupsTitle` and the section keeps
  `l10n.myGroups` — a label is not a heading (owner, 2026-12-12). The tab's own
  screen still titles itself «المجموعات».
- **The prayer section is real, local, and opens from «عُدّة».**
  `lib/features/prayer/` holds the approved UI + pure-Dart engine (from the
  `khatwa-prayer-flutter` package) and every native service: GPS (`geolocator`),
  exact alarms through
  `flutter_local_notifications` (one shared response bus with the wird
  reminders — never re-initialise the plugin elsewhere), ordinary prayer
  notifications with the regular system notification tone, SharedPreferences
  persistence, IANA/DST resolution, WorkManager travel refresh, and a native
  timezone/clock receiver (immediate reschedule, background WorkManager
  one-off). **There is no call-to-prayer (adhan) audio, full-screen adhan
  screen, voice download, custom MP3/recording or adhan mode** (removed in
  1.3.3). The location
  permission is asked only when the section opens, with an Arabic rationale; a
  refusal opens the city picker, never silently wrong times. No Supabase table
  or query. The four hero images are licence-clear Pexels photos bundled in
  the APK (source/licence in `docs/prayer-screen.md` and About → «المصادر
  والتراخيص»). **Every surface uses the production `KhatwaTokens`** — the
  feature has no cream/paper palette and no hard-coded surface hex — so prayer,
  adhkar, «عُدّة» and the Mushaf read as one app in light and dark; only type
  over a photo may sit on a `KhatwaTokens.dark` scrim.
  The shell has **two tabs only**, المواقيت and صلاتي; the retired تدبّر tab and
  its copy are gone. صلاتي animates a completed prayer (pop + ring + a moving
  progress ring), never a static check. There is **no qibla/compass feature**: it
  was removed completely (screen, settings row, strings, route, compass channel
  and tests). Prayer notification settings expand «الأذونات» inline (no second
  route), and the city list shows all bundled cities, grouped and scrollable.
  **No adhan audio or voices:** prayer notifications are ordinary local
  notifications with the regular system notification tone. The **«الإقامة»**
  settings screen has a persisted **«تنبيهات الإقامة»** switch (default on):
  turning it off removes only the separate iqama-time notification from the
  plan and reschedules, cancelling any already-scheduled ones; the adhan,
  pre-prayer and Friday alerts and each widget's own «إظهار عدّاد الإقامة»
  switch stay independent. **Prayer widgets:**
  **eight** native AppWidgetProviders — one resizable provider per design
  (circular / glassBar / gridImage / grid / arc / list / minimal / timeDate) —
  in `tool/android_assets/`, driven by Dart's 32-day snapshot
  (`PrayerWidgetService`). **There is no size picker:** each design owns its
  canonical footprint (the provider's default cell size matches its shape); the
  member resizes on the home screen. Every design customisation screen also has
  a **«حجم المحتوى»** instrument card (70%–160%, default 100%, with −10 / 100 /
  +10 quick steps) that scales the widget's inner content — text, countdown and
  spacing — from the per-instance config (`contentScale`), with a live gallery
  preview and immediate save. Existing placed widgets default to 100%. **The
  rings of the two circular designs (transparent circle and time/date) never
  scale**: they belong to the frame, and only the content inside them changes;
  the day-arc marks still scale with the content. The native renderer uses dp
  (`TypedValue.COMPLEX_UNIT_DIP`), never sp or `fontScale`, so content size is
  independent of the phone's font setting; it shrinks-to-fit only as a last
  resort at the extremes so nothing clips. Saving a widget or pinning one shows
  the app's branded top toast (`KhatwaToast`), never a raw white bottom
  `SnackBar`.
  Every design except gridImage offers nine
  per-instance material backgrounds — transparent / glass / solid dark / solid
  light / liquid / night gradient / golden / mist / waves — with defaults
  preserving the previous fixed looks (transparent circular/minimal/timeDate,
  glass glassBar, dark grid/arc/list; gridImage keeps its photo). The
  materials are real painted surfaces, not flat fills: frosted glass with a
  bright edge and inner shadow, flowing emerald/teal/gold liquid with waves and
  blooms, deep green-black night with a glow, satin gold, pale mist, layered
  emerald waves, and finished dark/light cards. `widget_surface.dart` and
  `KhatwaWidgets.kt` mirror the same layers for gallery preview and home screen
  bitmap. The chosen surface is pre-rendered with dithering and cached per
  family/background/size (`surfaceCache`), never per second and only
  regenerated on resize/type change. Transparent has no panel, only a subtle
  text shadow on the text for legibility. Every element has
  its own colour in `PrayerWidgetConfig` (ring/highlight, countdown, prayer
  name, prayer time, title, plus timeDate's date, clock, prayer line,
  remaining), changed by a preset palette and a full colour wheel with lightness
  and hex preview; `withBackground` only follows white/black defaults while all
  colours are still default, never overwriting custom choices. The ninth design
  «الوقت والتاريخ» is a 2×2 circle: thick top-start clockwise arc with rounded
  ends over a faint track, Umm al-Qura Hijri day+month, thin 12-hour clock with
  ص/م, next prayer+time, compact remaining («5س 29د», «الإقامة …» during iqama,
  clamped at zero); the date card was removed in 1.3.1 instead. Circular and
  timeDate ring stroke is ~double (`0.05` vs `0.026`) in preview and native.
  The native `theme` accepts all nine background keys and mirrors the Dart
  default ink (black on light/mist/golden, white on the rest). Rounded chips
  keep their XML shape background and are tinted with the remote
  `setBackgroundTintList` ColorStateList call on Android 12+ (older launchers
  fall back to a solid colour), never by replacing the layout with a wrapper
  that breaks RemoteViews measurement; highlights are ImageView `android:src`
  drawables tinted with `setColorFilter`/`setImageAlpha`. **Widget layouts may
  use only
  RemoteViews-allowed classes** (FrameLayout / LinearLayout / ImageView /
  TextView / Chronometer) — never `Space` or plain `View`, which the launcher
  refuses to inflate and turns into «couldn't add widget»;
  `test/features/prayer/widget_layout_guard_test.dart` fails CI if one returns.
  `widget_preview.dart` mirrors the native composition for the gallery's live
  preview. Native updates use Chronometer + boundary AlarmManager ticks +
  boot/package/timezone/date receivers; the next alarm sleeps to the next real
  change (only a placed timeDate adds a minute tick), and removing the last
  widget cancels it. Per-widget-id config is saved natively
  (`widget_config_<id>`) so editing one placed widget never changes another; a
  placed widget's gallery edits save immediately. **A quiet in-app widget
  reminder** (`widget_reminder.dart`) appears after 1.2s as a centred pop-up
  window (`KhatwaDialogCard` via `showKhatwaDialog`), never an in-list card
  hidden by the navigation bar; it shows at least 3 days apart and at most 3
  times, never when any Khatwa widget is placed; «لاحقاً» defers it and «إضافة
  أداة» opens the gallery. On the
  **first prayer entry** the system location permission is requested
  immediately, then the combined permissions card reports what is granted and
  what still needs action (notifications, exact alarms, location); there is no
  full-screen permission row any more. Native extras are copied by
  `tool/patch_android_release.py` (never hand-edit generated android/).
- **The bottom bar's second destination is «عُدّة», a gateway — not the mushaf
  itself.** `lib/features/udda/presentation/udda_screen.dart` shows the approved
  arches design (`docs/udda-gateway.md`): title «عُدّة», a Hijri pill, and
  **three cards only** — المصحف wide on top, مواقيت الصلاة والأذكار side by side —
  each a 3D icon in a mihrab-arch panel with the section name below; **no
  subtitles, no counters, no progress, no times and no hadith card anywhere**
  (hadith is an unplanned future idea). The three PNGs in `assets/images/udda/`
  are used **verbatim** — never redrawn, recoloured, cropped or swapped — and
  their Vecteezy licence record (and the release stop-gate) is in
  `docs/udda-gateway.md`. Tapping المصحف pushes the **existing `MushafScreen`
  completely unchanged** on `KhatwaSubRoute` with its own scroll controller, so
  back returns to «عُدّة» as it was left; the prayer card opens the real prayer
  section (`PrayerEntryScreen`, `lib/features/prayer/`), and the adhkar card
  opens the real landing (`AdhkarLandingScreen`) with all six categories wired
  to the reading screen.
  Every other path that opens the mushaf (the wird and group `openMushafReader` calls, the pushed
  tab screen's own entries, notifications) still opens it directly and never
  lands on the gateway; there is no `_onTap(1)`. The tab icon is the one
  constant `kUddaTabIcon` (backpack by default) in
  `navigation_and_feedback.dart`. New bundled assets ⇒ a full APK release, never
  an OTA patch.
- **Icons:** Lucide everywhere except the **bottom bar**, which draws Hugeicons
  stroke-rounded glyphs (`HugeIcons.strokeRoundedHome01`, `kUddaTabIcon`
  (backpack), `HugeIcons.strokeRoundedUserGroup` and
  `HugeIcons.strokeRoundedTrophy` in `navigation_and_feedback.dart`). The
  single Lucide font is
  vendored at `assets/fonts/lucide/lucide.ttf` and mapped by codepoint in
  `lib/ui/widgets/design/lu_icons.dart`; extend it with
  `node tool/generate_lucide_icons.mjs <extracted lucide_icons_flutter dir>`.
  The `lucide_icons_flutter` package is also bundled and approved by the
  product owner (2026-12-10); use it for the design screens. Never use emoji
  as icons.
  > **Two confirmed exceptions, both "a filled shape the fonts do not have":**
  > the Onboarding slides keep two Material glyphs (`Icons.favorite`,
  > `Icons.local_fire_department`) because the approved design draws those two as
  > filled shapes and the product owner chose to keep them (2026-12-11); the
  > «رأيك مسموع» like button uses the same pair (`Icons.favorite` /
  > `Icons.favorite_border`) because that design asks for an outline heart that
  > fills, and every icon family the app ships is stroke-only (2026-12-12). Do
  > not "correct" either to Lucide — and do not extend the exception further.
- **The Adhkar screen is the one second icon family, and it hides behind one
  file.** `icon_monks` 0.4.3 is used **only** by
  `lib/ui/widgets/design/adhkar_icons.dart` — the sole importer, and a guard
  test fails the build if another appears. Screens ask for `AdhkarIcons.morning`,
  never for `IconMonks.sunHorizon`, the same way they ask `Lu` for Lucide. Only
  the **regular** weight, through the const shorthand: `IconMonks.fill.*` /
  `.bold.*` resolves against another font family and bundles a second ~1 MB font.
  Its dua glyph is `IconMonks.hands` (two open raised palms, the closest thing to
  🤲 the package has — no exact cupped-hands glyph exists), because the design
  forbids a pointing finger. See `docs/adhkar-screen.md`.
- **The router decides every entry, in one place.** `appRouter` is a
  `@Riverpod(keepAlive: true)` provider whose `redirect` runs **before any route
  is built**, so no wrong screen can ever flash: signed in → `/` (the first-run
  slides *and* login skipped outright), signed out with the slides unseen →
  `/onboarding`, signed out otherwise → `/login` — which is also what removes a
  member from the app's own screens the instant they sign out. It reads
  `session` (synchronous off the client, because the auth *stream* has not
  emitted on the first frame) and the `onboarding_seen` SharedPreferences flag.
  `_OnboardingRoute` owns only that flag; `_LoginRoute` only the button's own
  state. **Never navigate to the entry screens from a screen**, and never
  rebuild the router on an auth event — a new `GoRouter` throws away the
  member's place. See `docs/onboarding-and-login.md`.
  > **A placed deep link is a value, not a route.** A group's wird is a tab
  > *inside* the shell and the shown group is state there, so a tapped
  > notification writes `openTodayProvider` and asks the router for the shell;
  > the shell consumes it (in `build` while it is up, in `initState` on a cold
  > start) by switching to Today and, when the tap named a group, selecting it —
  > a tap that named none still opens Today. Never add a route that renders a
  > second `AppShell` for one of these, and never put the effect in a redirect,
  > which can be re-run into.
- **Shared widgets:** `lib/ui/widgets/design/` (`khatwa_ui.dart`:
  `RowsCard`/`SettingRow`/`SetLabel`/`IconTile`/`ValuePill`/`NewBadge`;
  `day_night_switch.dart`; `khatwa_group_avatar.dart` — the **one** group tile
  every screen draws (`GroupTile` delegates to `KhatwaGroupAvatar`). Its rule is
  fixed: an uploaded `picture_url` wins, then the group's stored `cover` +
  `icon_name`, and only a group that never chose falls back to an id-derived
  pair. Every read that feeds it (the group row, the Today chooser, My Groups
  **and** `public_groups_list` for Discover) must carry all three, or the same
  group wears different faces on different tabs;
  a **member** follows the same rule: every row that draws a `KhatwaAvatar`
  carries the name and `avatar_url` (roster, join requests, reports) — the
  admin's request and report lists once dropped the URL and showed initials
  where the roster showed the photo;
  `encourage_heart.dart` — `KhatwaHeart.burst`, the
  heart that flies out of **every** «شجّعه» button once the nudge is accepted.
  It rides the overlay on purpose: the button is replaced by its «شجّعته» state
  the moment the server accepts, so anything drawn inside it would vanish
  mid-flight).
- **The member card is one card, and the screen hands it the day.**
  `lib/ui/widgets/member_profile_sheet.dart` (`showMemberProfileSheet`) is what
  a group's roster and its ranking rows open, so the same member cannot wear two
  faces in one group; it reads `member_profile_summary` **once** and reads
  nothing else. A screen that already holds the day passes it as
  `MemberProfileExtras` — the wird's state, the pledge, the pages read today, the
  finish time through `finishedAtText`, which face the encourage control wears
  (`EncourageOffer`: available / settled by the server's own count / finished /
  off with its explanation), the link to one's own statistics, and the board's
  place. Never re-implement a local member sheet, and never let a screen decide
  the day's facts twice. The app-wide leaderboard card is still its own, because
  an app-wide report is a different reach from a group's; that one is a task of
  its own.
- **A photo is always a circle, and the press ink is never a shader.**
  `KhatwaAvatar` sizes itself through `Align(widthFactor: 1)`, so a
  `CrossAxisAlignment.stretch` parent can never turn it into an oval — that was
  the "the profile picture suddenly looks zoomed and cropped" report: the
  stretched circle became a wide ellipse and `BoxFit.cover` zoomed the photo into
  it, in the member sheet only (the list was fine). And the theme sets
  `splashFactory: InkRipple.splashFactory`: Material 3's Android default
  (`InkSparkle`) draws the press with a **fragment shader** that some GPUs
  composite as a black rectangle around the pressed control — the "black
  squares" seen on the bar and inside screens, on some devices only. Never put
  an `Opacity` on a per-frame animation either (the nav's travelling icon did):
  fade the ink's own alpha instead, so no `saveLayer` opens on every frame.
- **One dialog surface, and it follows the theme.** Every window is a
  `KhatwaDialogCard` (`navigation_and_feedback.dart`): the theme's card colour,
  26 radius, a real drop shadow, a 54px medallion in the **emerald pair**, the
  title in ink, one sentence in muted, then the content — opened through
  `showKhatwaDialog` (the route's own plain dim, a transparency `Material` so no
  `Text` ever inherits Flutter's error style, and the keyboard lifting the page).
  Its body is capped against the height that is *left* after an open keyboard and
  scrolls inside itself.
  It is **not** a fixed palette: the invitation modal and the ranking help window
  both used to carry a dark-green ground, which made them the only screens that
  ignored day/night — the owner called that out (2026-12-13) and they now read
  the same tokens as everything else. Emerald is the **emphasis** (medallion,
  link, primary button), never the ground. `RedeemInviteDialog` is the one
  invitation surface — opened by the first-run question **and** the Settings
  gift, with three faces (enter a code, your own code, the celebration) — and
  `RankingHelpDialog` explains the five boards on the same card. Never
  re-implement either inline in a screen.
- **The ranking screen's own controls live in its header.** The «؟» that
  explains the boards sits beside the filter at the top — the question belongs to
  the screen, not to one board's chips — and the periodic board's metric reads
  «نشاط اليوم», never a bare «N نقاط» that looks like the member's lifetime total
  (owner, 2026-12-13). A podium name is drawn **alone** through the shared
  `KhatwaFitName` (auto-shrink to a 10px effective readable minimum, then up to
  two centred lines, with ellipsis only for an extreme string); the member's own
  marker is a small gold «أنت» pill underneath, never a bracket inside the name,
  which ate the width the name needed and cut it in half. The new Ranking V2
  podium always shows for any non-empty board (1–3 people), adds the unit word
  + icon under each value, and has a finite staggered rise plus **few subtle
  golden stars that twinkle continuously** (gentle appear/fade/drift, painted
  opacity/offset only, reduce-motion → static subtle few). The period switch is
  a flat selected pill with no blur shadow spilling past its edge. The my-rank
  card shows the member's own value + icon on the left and uses the same
  name-fitting care; its empty state copy follows the selected classification.
  The chips row is a guarded horizontal scroller — a drag that starts there
  never changes tabs (see the tab-pager rule below).
- **Settings carries the invitation as an action, not as a card.** The gold
  **gift** beside the «حسابك ونشاطك» subtitle opens the redeem modal, and turns
  into a **checkmark for ever** once `has_redeemed_invite` is true (tapping it
  then says «لقد قمت بتفعيل كود دعوة مسبقاً» — never a form the server would
  refuse). The large invitation card is gone; its other job is «مشاركة التطبيق»,
  which sends the **same** message as the invitation system
  (`AppConstants.referralShareAr`, the one copy in the app) and waits for the
  member's code before opening the share sheet.
- **The four tabs are one swipeable `PageView`, and the swipe can never fight
  another screen.** `lib/ui/widgets/tab_pager.dart` holds the whole mechanism
  (`KhatwaTabPager` + `KhatwaTabController`): the shell hands it the four
  already-built screens, they are wrapped in a keep-alive so a tab that has been
  shown once stays mounted (state, scroll position and open providers — what the
  old `IndexedStack` guaranteed, now built on first visit instead of all four on
  the first frame), and a tab tap calls `goTo()` so the pages **animate** to the
  target over `kTabArrival` (340 ms, the bar's own spring beat) instead of
  swapping. The old `_tabTransition` fade/rise is gone: the slide *is* the
  arrival.
  **The gate is a fact, not a flag somebody must remember to clear.** The pager
  reads `ModalRoute.of(context).isCurrent` and sets
  `NeverScrollableScrollPhysics` whenever it is not the route on top — so the
  **reader**, whose horizontal gesture turns Quran pages, a bottom sheet, a
  dialog or any pushed screen owns every gesture while it is up, and gives the
  swipe straight back when it closes. The shell adds
  `KhatwaOverlays.blockingVisible` for its own overlays (a toast, the success
  card). Never replace this with a boolean someone has to set and unset.
  **The bar follows the finger.** While a finger drags the pages the pager
  publishes its fractional page (`KhatwaTabController.fingerPage`) and
  `KhatwaBottomNav`'s circle is *placed* at that position instead of springing;
  the moment the finger lifts, the spring takes over from exactly there. Only a
  real drag hands the pages over (`ScrollStartNotification.dragDetails`), and
  only the pager's own notifications count (`depth == 0`), so a list inside a
  tab — vertical today, horizontal if one ever appears — can never move the bar.
  And **a move the shell started is not reported back to it**:
  `KhatwaTabController.goTo` slides *through* the tabs in between while the
  shell has already moved its own index to the tab it aimed at, so those
  in-between pages are not news and the circle must not be pulled back on the
  way. The check is `shellDriving` — not "did a finger do this" — because an
  accessibility scroll moves the pages too, and that one *is* news.
  **A horizontal scroller inside a tab owns its own gesture.** Any horizontal
  `SingleChildScrollView`/`ListView` inside a tab page is wrapped in
  `KhatwaHorizontalSwipeGuard` with an enlarged opaque hit area and
  `AlwaysScrollableScrollPhysics`, so a drag that starts on it (or its padding)
  pauses the pager and cannot turn the tab — even when the content fits. Audit
  every horizontal scroller (the ranking chips, report status chips, reminder
  group chips); tab paging only moves from a deliberate swipe outside them.
  `test/ui/tab_pager_test.dart` holds the guard down.
  RTL is left to the ambient `Directionality` (never pinned LTR, and never
  `reverse`): tab 0 sits at the right, exactly where the bar mirrors it, so a
  left swipe lands on the tab whose icon is on the right.
  `test/ui/tab_pager_test.dart` holds all of it down.
- **A shared image proves itself before it leaves the phone.** Every export
  waits for a painted frame, checks the result (the exact size, and a complete
  PNG with its `IEND` chunk) and retries smaller if the GPU clamped it; the
  mushaf page's own boundary is captured (never the screen), and an export that
  does not come back whole fails with one clean sentence instead of sharing a
  half picture.
  See `docs/phase-6-khatmah-archive.md` and `docs/mushaf-reader.md`.
- **The loading engine is two shared widgets, and every wait goes through it.**
  `khatwa_load_gate.dart` (`KhatwaLoadGate` over an `AsyncValue`, and
  `KhatwaLoadingPlaceholder` where a screen already branches on `hasValue`) owns
  the three rules: **existing data always wins** (so a Realtime push or a
  refresh never flashes a skeleton), **nothing for the first 300 ms** (a quick
  read shows no loading UI at all), and **a failure states itself with
  «إعادة المحاولة»** instead of spinning forever. The swap is a 150 ms fade.
  `khatwa_skeleton.dart` (`KhatwaSkeleton`) is the shimmer, drawn at the **exact
  size and radius of the real widget** — each screen's skeleton lives next to
  the widget it mirrors and quotes its geometry, because a placeholder of the
  wrong height is the flash the engine exists to remove. Buttons that wait on
  the server take `busy`/`busyLabel` (`KhatwaButton`, `KhatwaGoldButton`, the
  admin save bar): dead, spinner **inside**, size unchanged. «أنهيت وردي» is the
  one deliberate exception — it is queued offline (PRD §15.4), so it shows
  «سيُزامَن» rather than a spinner. See `docs/loading-and-caching.md`.
- **Every empty list is `KhatwaEmptyState`, and every dynamic screen pulls to
  refresh.** One widget (illustration + title + one sentence + the action that
  ends the emptiness) lives in `lib/ui/widgets/khatwa_widgets.dart`; the art is
  monoline SVG under `assets/illustrations/`, tinted to the theme's own emerald
  with `BlendMode.srcIn`, so **one file** is correct in light and dark — never a
  second dark asset, never a bare line of small grey text. An empty state must
  offer the way out (create a group, search again, open a page). Pulling down on
  Today, the Groups tab, Rankings, Profile or the notifications sheet invalidates
  the providers that screen is made of and **awaits their `.future`**, so the
  spinner lasts exactly as long as the read; a failure is stated by the screen's
  own retry, never by the gesture. Static surfaces (the reader, admin settings,
  forms) are excluded on purpose. See `docs/loading-and-caching.md`.
- **No control is ever visual only.** A control that changes something must
  write it: a switch to Supabase or SharedPreferences, a stepper/field to its
  RPC, then invalidate what shows it. If the feature is not built, the control
  is **removed** — not drawn, not disabled, not "coming soon". A disabled state
  is only ever the *server's* answer (a finished member cannot be nudged, a
  save is in flight), and it is derived from a real fact (`onPressed == null`),
  never from a decorative bool. The group's "start page" stepper and its
  "join by code" switch were exactly this bug: one wrote nothing anywhere and
  the other only moved a local flag.
- **The Adhkar section is real, offline, and opens from «عُدّة».**
  `lib/ui/screens/adhkar/adhkar_landing_screen.dart` loads the bundled content
  (`lib/features/adhkar/data/adhkar_content.dart`, from
  `assets/adhkar_content/`) and shows the six categories with their real item
  counts — **411** items: morning 29, evening 30, sleep 15, after-prayer 13,
  waking 3 (Athkari 4.0.10's Hisn al-Muslim selection: exact order, prefix,
  count, notes/virtues, references and light selective tashkeel) and duas 105.
  The five adhkar categories open `AdhkarReadingScreen`
  (`lib/features/azkar_lab/reading/`) with their real items; **«الأدعية»** opens
  `DuaCategoriesScreen` — thirteen image-card doors with real counts, each
  opening its own supplications in the same reading screen. Back returns to the
  landing, then to «عُدّة». The reading screen's footer is a **floating** bar
  (margins, rounded, app surface), the font starts at the smallest step, and
  the counter shows the **remaining** number in a floating pill under the card
  (card or pill decrements; stored counts remain completed taps; one tap past
  complete resets; no «تكرار» or bottom share button). The card keeps the
  ornate artwork with a faded top prefix, centred Amiri dhikr, faded
  reference/note under it, a small corner share icon, press scale, rolling
  number, drawn completion check and a once-per-completion «أنهيته لليوم»
  `KhatwaCelebration` (dismissible, reduce-motion aware). Share renders the
  dhikr card as a high-resolution PNG with the app mark and collection/count
  footer; the share payload is the **image alone** — no caption, no subject
  and no dhikr text field (share targets that need text get it empty). The
  landing's reminder sits at the
  bottom of the viewport — no 122px dead strip after the grid.
  Nothing says adhkar is «قريباً». The eight owner-created images in
  `assets/adhkar/` are addressed only through `kAdhkarImageAssets` and the
  reading-card artwork lives in `assets/adhkar_lab/cards/` (owner-supplied,
  recorded in `docs/adhkar-screen.md`). **One theme only:** every colour comes
  from the production `KhatwaTokens` (light/dark) via
  `AdhkarPalette.fromTokens`; text over the photos may use a `KhatwaTokens.dark`
  scrim for legibility, never a second palette. No diamond/square/line
  decorative motifs. See `docs/adhkar-screen.md` and
  `docs/azkar-reading-screen.md`.
- **The Today screen carries the emerald Adhkar card, not a week strip.**
  `lib/ui/widgets/adhkar_today_card.dart` (`AdhkarTodayCard`) replaces the old
  «هذا الأسبوع» week container in its exact slot (below the three stat cards,
  above «مجموعاتي»). It shows morning after Fajr, evening after Asr, sleep at
  night (fixed-hour fallback when prayer times are unavailable), with **no
  timing label**, calm emerald gradients in light and dark, and the approved
  rounded/ClipRRect press containment with **no drop shadow**. Tapping opens the
  existing `AdhkarReadingScreen` for that category through
  `openAdhkarCategory`. Progress is saved per local day and category by
  `AdhkarProgressStore`/`AdhkarProgressService` over `SharedPreferences`;
  completed stays in place (gold check badge, «أتممتها اليوم، تقبل الله») and
  remains tappable, in-progress shows real «أكملت X من Y» with the gold line,
  and the next period starts fresh on its own category. The card refreshes on
  prayer-time/location changes and app resume.
- **Caching is hybrid, and the split is a rule.** Dynamic reads — today's wird
  and the group day view, the leaderboards, the member's groups — are
  **network-first and are never painted stale**; Realtime and `KhatwaInvalidation`
  keep them current. The member's own facts — profile name/photo, mushaf
  position and downloaded pages, appearance and reading direction, reminder
  times — are **cache-first** from local storage and refresh silently behind the
  first frame. `GroupDayStore` holds today's assignment as an **offline
  fallback only**, and only when the cached row is *today's*: a cached range from
  yesterday is a lie and is ignored. No third-party cache package, no TTL layer.

- **The wird card's states live in one place.** `lib/ui/widgets/wird_actions.dart`
  owns `WirdCardState` (fresh / bidBeforeFinish / doneNoBid / bidPending /
  allDone) and `WirdActionBlock`; اليوم and a group's الورد tab both render it, so
  the two screens cannot drift apart. The points it shows are the server's own
  day total (`TodayWirdView.pointsEarned`) — never a sum computed on the phone.
  Finished-with-a-pending-bid is the one state with two things in one row, and it
  **measures** that row (`_sideBySideWidth`, labels laid out with the member's own
  `TextScaler`): the completion box is never squeezed beside «أنهيت مزايدتي» —
  when the two do not comfortably fit (a narrow phone, a large system font) the
  step moves to its own row underneath. Never solve this with a smaller font or
  by hiding the step.
- **A stat card grows; it never clips.** اليوم's three cards (سلسلتك، سلسلة
  المجموعة، لم يُنهوا بعد) set `minHeight: 80` as a **floor**, and the row
  measures its tallest card (`IntrinsicHeight` + `CrossAxisAlignment.stretch`)
  so all three stay equal. A label that needs a second line — «سلسلة المجموعة»
  on a narrow phone, any label at a large text scale — makes the card taller
  instead of spilling out of a fixed 80px box. The same rule as the wird card:
  never shrink the font, never truncate, never clip. (For this to work nothing
  under the row may hold a `LayoutBuilder`: it cannot report an intrinsic size,
  which is why the avatar stack takes its width as a parameter.)
- **Day/night:** `lib/logic/providers/theme_mode_controller.dart` persists the
  choice (`system` by default). The app is built from **one** notifier,
  `khatwaThemeNotifier` (`app_theme.dart`): the Profile switch and the reader's
  ⋮ menu both move that instance, and `KhatwaApp` listens to it for `themeMode`
  *and* writes the choice back through the controller. Never give a screen its
  own path to the theme — the reader once wrote the preference provider that
  nothing painted, so its button did nothing. The switch cross-fades the whole
  app through
  `lib/ui/widgets/theme_transition.dart` (`ThemeTransition`): it freezes the
  outgoing frame to an image, swaps the theme with `themeAnimationDuration:
  Duration.zero`, then dissolves the frozen image — so the hardcoded
  `KhatwaColors` (which flip at the brightness midpoint) can never snap
  mid-fade. If the freeze cannot be taken it switches instantly. No
  expand/fill animation.
- **The two device permissions are asked for once, at the start of the first
  session.** `lib/ui/widgets/first_run_prompts.dart`
  (`presentFirstRunPermissionPrompts`, shown from `AppShell` once the member is
  signed in) explains the notification permission and then the exact-alarm
  access in the app's own words, and only after an agreement does it raise the
  OS dialog or open the system screen; `PermissionPromptStore` remembers that
  each explanation was shown, and a permission already granted skips its
  dialog. `firebase_bootstrap` never prompts silently, and the reminders
  sub-screen and the profile card only *report* the state — a system dialog in
  the middle of a settings screen is how a permission gets refused.
- **Overlay effects, and no blur anywhere:** `lib/logic/providers/effects_controller.dart`
  (`blurEffectsProvider`, **on** by default) is what Appearance →
  «تقليل التأثيرات» flips for weak devices. It used to gate the toast's reduced
  `BackdropFilter`; that filter is **gone**, because it sat under an **opaque**
  card (invisible) and cost a layer on every frame of the toast's entrance — one
  of the places a GPU painted a black rectangle. The switch now removes the
  toast's blurred drop shadow and its spring, which is a real effect and a real
  saving. **The app draws no `BackdropFilter` at all, and must not grow one
  back:** a blur is an offscreen layer, and blurring an *animating* scrim paints a
  black rectangle on the opening frames (the barrier is still transparent, the
  filter samples an empty backdrop) and forces a `saveLayer` every frame.
  **Dialog and sheet barriers are a plain dim, never a blur.**
- **There is one special-moment card, and it holds no per-frame layer.**
  `lib/ui/widgets/design/khatwa_celebration.dart` (`KhatwaCelebration`) is the
  whole of it: the dimmed backdrop, the springing card, the self-drawing ring
  around an icon, and (with `confetti: true`) the burst. It replaced **five**
  copies — itself, the `KhatwaSuccessFx`/`_SuccessFx` pair in
  `navigation_and_feedback.dart`, and local `_SuccessFx` / `_FinishFx` /
  `_FxOverlay`+`_FxCard` copies in the group, wird and admin-settings screens.
  Every fix for the «black square over the ring» landed on whichever copy the
  reporter was looking at, so it kept returning on another screen; a sixth copy
  is now a build failure (`test/ui/fx_single_implementation_test.dart`).
  Inside its tree there is **no `Opacity`, no `BackdropFilter` and no
  `ClipRRect`**: every fade is the alpha of the colour being painted (backdrop,
  icon, ring, and each confetti piece; all 28 pieces are one `CustomPainter`,
  clipped inside the painter), one `AnimationController` drives every phase as
  an interval of itself, and the card is wrapped in a `RepaintBoundary` with no
  animated shadow. The first frame is already right — card ground and ring
  **track** at progress 0, the icon at alpha 0 rather than absent — which
  `test/ui/fx_frames_test.dart` proves by sampling real pixels at 0/50/150/
  300/650 ms in light and dark. Use `KhatwaCelebration.show` for a confirmation
  (`confetti: false`) and a celebration (`confetti: true`); never add a local
  copy, and never put an `Opacity` back into an overlay.
- **The Impeller escape hatch is gone, and the native reader stays.**
  «إصلاح التشوهات البصرية» was a toggle in Appearance that started the app
  **without Impeller** on the devices where Impeller painted black squares; the
  owner removed it (2026-12-15) because nobody used it: no switch, no marker
  writer, no `DisplayFix` provider, no storage helper. **The `MainActivity` that
  `tool/patch_android_release.py` generates still checks for
  `<support>/display_fix.marker` and is left exactly as it is** — that generated
  `android/` tree is part of the installed host's identity, and changing it
  would make every installed build un-patchable (`PATCH_NATIVE_CHANGE`). Nothing
  writes the file any more, so the reader is inert: the engine's own default
  (Impeller on) is what starts. Never re-add a writer without deciding the whole
  contract again, and never "tidy" the reader away in a patch cycle.
- **«تقليل التأثيرات» stays**, and it is the switch Appearance keeps: it removes
  the toast's blurred drop shadow and its spring on weak devices. The two were
  neighbours in the same card and are not the same thing — do not remove this
  one with the other.

- **Nothing may overflow, ever.** An overflowing `Column`/`Row`/`Text` paints
  Flutter's yellow-and-black **overflow stripes** — which is exactly the «two
  yellow lines under the text» the owner reported in the leave window (owner,
  2026-12-12), and it only shows on a short screen or at a large text scale, so
  a developer's phone never sees it. Two rules, both mechanical:
  **a dialog body is `KhatwaDialogBody`** (capped at 85% of the screen and
  scrollable, see `khatwa_widgets.dart`), and **a button's height is a minimum**
  (`ConstrainedBox(minHeight:)`, label `maxLines: 2`) so a long label — a busy
  label, a big text scale — grows the control instead of spilling out of it.
  Never re-introduce a fixed height around text that comes from the server, a
  member's name, or a busy label.
- **A name in the other alphabet must never reorder the Arabic around it.**
  Every message that drops a member's or a group's own words into an Arabic
  sentence isolates them with `U+2068 FIRST STRONG ISOLATE` … `U+2069 POP
  DIRECTIONAL ISOLATE`: the ARB files carry the marks around `{name}`/`{group}`
  (so a call site cannot forget), and the `send-notifications` `fill()` wraps the
  user-authored keys (`name`, `group`, `group_name`, `reason`, `message`,
  `metric`). Without it a Latin name does more than render oddly — a leading one
  flips an Android notification's whole paragraph to left-to-right, because the
  platform picks the direction from the first strong character (owner's report,
  2026-12-12). Numbers are never isolated (it would break `12–15`), and a
  verbatim admin message is left alone: it is its own paragraph.
- **A dialog's dim lives on the ROUTE's barrier, never inside its page.** Draw it
  with `barrierColor:` (or via `_KhatwaDialogRoute` in
  `navigation_and_feedback.dart`). A full-screen `ColoredBox` painted inside the
  page swallows the outside tap, so `barrierDismissible: true` never fires and
  that one window cannot be closed by tapping away — while every other window
  can. Light mode takes a lighter dim than dark (`0x5905140F` vs `0x9905140F`) so
  it never reads as a black screen.
- **Every action that waits for the server disables its control and shows
  progress** — nothing is celebrated, closed or claimed before the answer
  arrives. The button (or the card's pill) goes dead, shows `KhatwaSpinner`
  (`khatwa_widgets.dart`) with the action's own wording — «جارٍ الإنشاء…»,
  «جارٍ الانضمام…» — and a second tap cannot resend it. A success is the only
  thing that then animates; a refusal re-enables the control and says **one
  clean sentence in place**, keeping what the user typed (the sheet stays open,
  the form keeps its values). The one deliberate exception is finishing the
  wird, which is queued offline on purpose (PRD §15.4) and shows its «سيُزامَن»
  state instead of blocking on the network.
- **Future features:** a screen that does not exist yet must not be reachable.
  Add its row/button anyway, styled, behind a `FeatureFlags` switch that is
  **off** by default (see `privacy`, `shareApp`, `ranking`). Never ship dummy
  data — bind every value to a real provider.
- OTA surfaces (`patch_banner.dart`, `update_dialog.dart`,
  `whats_new_dialog.dart`) are part of the design: restyle them freely, never
  their logic.

## Cloud resources (already created)
- Supabase project `khatwa`, ref `nauuumdjpdqnqgcdtwkb`, `eu-central-1`;
  `pg_cron` + `pg_net` enabled. URL/keys go in `.env`.
- Database backups: `tool/backup_db.sh` (weekly `pg_dump` of `public`, last 4
  kept, off-repo) and `tool/restore_check.sh` (restore into a scratch Postgres
  and print the core row counts) — run and verify once per the PRD §18.13 step.
- Firebase project `khatwa-quran`; Android app `com.hasan.khatwa`
  (`lib/firebase_options.dart` reads the SDK values from `.env`; the native
  `android/app/google-services.json` is gitignored and supplied by the
  `GOOGLE_SERVICES_JSON` secret at release time).
- GitHub `https://github.com/7sn-17/khatwa` (public). App id `com.hasan.khatwa`.
- ImageKit (images) `https://ik.imagekit.io/HASAN`: the app uploads from the
  device, signed by the `imagekit-auth` Edge Function; the key pair lives only
  in the service-role-only `public.app_secrets` table (or function secrets).
- `.env` is gitignored (copy `.env.example`). The publishable/anon key is
  client-safe; **never** commit the Supabase `service_role` key or a Firebase
  service-account JSON.

## Strict Golden Rules

These are not preferences. A change that breaks one is a change that must not
ship, and CI is expected to refuse it.

- **A release MUST ALWAYS be a patchable OTA host (`ota: true`). If CI fails to
  produce a patchable host, the release job must be aborted — never publish a
  non-OTA build** (owner, 2026-12-14). A release that cannot be hot-fixed forces
  every member to download a full APK for the next fix, which is exactly what the
  patch channel exists to prevent; the app's `PatchController` refuses to look for
  a patch on a host that is not one, so a non-OTA build silently has no fast
  channel at all. CI enforces it twice: the arm64 build step fails outright when
  `flutter_patcher` cannot produce a host (there is no plain-APK fallback any
  more), and a `Fail fast: the host must be patchable` step aborts before anything
  is signed or published if `ota` is not `true`. The one deliberate exception is
  the dual-track `platforms: arm32-only` run, which publishes no host **by
  design** and is never a normal release.

## Hard product constraints (easy to violate)
- **Codes are short, uppercase, and normalised on both sides.** A group invite
  code is **four** characters (letters and digits), and a member's personal
  referral code is **four** too (from an alphabet with no `O/0` or `I/1/L`, so it
  can be read aloud — the two are the same length on purpose, owner
  2026-12-13) — the server's own CHECK and generator are the rule, and every
  field that takes one uppercases and strips it as it is typed
  (`CodeTextInputFormatter`), with the same normalising on the server
  (`join_group_by_code`, `enter_referral_code`), so `abc1` and ` abc1 ` are the
  code they look like. Never let a code's shape be decided by a client.
- **A member is referred once, paid once, and counted only as a reader.** The
  `referrals` table is keyed by `invitee_id` (a second link is impossible, not
  merely refused), self-referral is refused by the RPC *and* by a CHECK, and the
  +5/+5 is a `points_ledger` row of its own `source` recomputed from the table,
  so a retry cannot pay twice. `profiles.has_redeemed_invite` is the app's copy
  of the fact (monotonic, written in the link's own transaction, read from
  `my_referral_stats()`, un-writable from a client) — it decides the gift vs the
  checkmark and is a **second witness, never the guard**: the RPC asks the flag
  *and* the row, and the primary key is the third lock. The **invitations board
  counts confirmed referrals only** — an invitee who finished their first wird,
  stamped by a trigger on
  `completions` — which is what keeps a farm of empty accounts off it. One
  modal redeems a code everywhere (`RedeemInviteDialog`: the first-run question
  comes **after** the two permission prompts, its «تخطي» is final, and the
  Settings gift opens the same widget), and **one message is shared**
  (`AppConstants.referralShareAr`, used by «مشاركة التطبيق» too).
  See `docs/referrals.md`.
- **Free tier by design:** cache aggressively, no polling, batch jobs, no
  `SELECT *`, paginate lists, precomputed leaderboards. Alerts at 70%/90% usage
  — **one per metric per day**, carrying the measurement itself (the metric in
  Arabic, the size in MB next to the limit), and the log keeps **ten days**,
  pruned in bounded batches with every dispatch
  (`notification_retention_days()` is the one place the number lives).
  **Never route heavy binaries (APK, `.fptc`) through Supabase** — catalogs and
  metadata only. Anything a user can scroll is bounded on purpose: one paged
  read, filtering on what is already loaded, and a scheduled prune rather than an
  ever-growing table (the group log is the worked example — trigger-recorded,
  one paged RPC, deleted nightly in bounded batches, and deliberately **not** in
  the Realtime publication so an insert broadcasts nothing).
- **The app-admin dashboard reads one row, never a scan.** `admin_stats` is a
  single row whose counters are moved by triggers (`profiles`, `groups`,
  `khatmahs`) and reconciled nightly by `refresh_admin_stats()`; the dashboard's
  statistics section reads it and nothing else. `groups.member_count` is the cached
  count every list uses — never a count per row. `recompute_day_points` writes only
  the rows that changed, and `leaderboard_days` is the precomputed ranking
  `group_leaderboard` reads. Every dashboard RPC opens with the `forbidden` guard
  and the tables behind it stay revoked from `anon`/`authenticated`, so the hidden
  entry row is convenience and never the guard. A ban is **phone + IP together**
  (`admin_ban_phone_ip`), the address is captured at device registration and never
  displayed, and the only in-app queue the app admin has is member-limit requests —
  a report never leaves its group.
- **Notifications have one switch table and one place that reads it.**
  `notification_prefs` holds a row per member per switch they changed; **a missing
  row means ON** (the product default), and `notification_pref_kind(type)` is the
  single mapping from a notification kind to the switch that owns it — `null`
  meaning no switch owns it, so it is always delivered. `notification_allowed` is
  the one question the enqueue path asks, and it is asked **before the row is
  written** (in `enqueue_notification` for the single-row enqueues, and as a
  predicate on the bulk recipient selects), so a kind the member turned off writes
  nothing at all. Add a kind → add it to that mapping, and never add a switch for a
  warning, an announcement, a join/leave/kick/ban or an app-admin decision: those
  are not the member's to silence. Both helpers are deliberately executable by no
  client role.
- **The device owns the reminders; the server owns the wird.** On «تذكيرات
  الورد» the group picker is a row of group cards (real avatar + name, gold
  check when selected), and the «توفير الطاقة» card disappears as soon as
  Android reports the app exempt from battery optimisation (read on open and on
  resume; tapping it still opens the system dialog). The afternoon nudge stays
  per group and per planned day; the merged device-wide warning is evening-only.
  The member picks
  three Damascus times per group and they are scheduled locally (`ReminderService`,
  `flutter_local_notifications` + `timezone`); the server sends **no** afternoon or
  evening reminder, and `groups.remind_afternoon` / `remind_evening` are gone. The
  06:00 wird assignment stays, because it is the day being handed out, not a
  reminder. **The 22:00 day-end warning is one notification per device, never
  one per group** (`kDeviceEveningKey` + `planDeviceEvening`): a member in two
  unfinished groups must not get two alerts for the same thing. Morning and
  afternoon remain per group. Reminder text sits off the l10n pipeline on
  purpose — a notification fires with no `BuildContext` — like
  `AppConstants.shareTextAr`.
- **A big group's news is delivered, not shouted.** `friend_finished` is queued
  once per other member, so only the day's **first three finishers** in a group are
  pushed; the rest are written with `push_enabled = false` and
  `send-notifications` renders them into the inbox **without calling FCM**. The
  weekly summary is in-app only for the same reason, and it is **one row per member
  per week**, never one per group. An achievement is personal, told once per member
  per milestone, and never sent to the group.
- **Honest update errors:** when a check fails, show **one** clean sentence
  derived from the final cause (no connection / timeout / server unavailable).
  In production, never blame the user's internet when a server answered with an
  error, and never expose internal fallback mechanics — no tier, mirror, CDN,
  host, URL or HTTP code in anything the user can see.
- **Supabase is the only source of truth** (Postgres, Google Auth, Realtime,
  Edge Functions, pg_cron). **Firebase = FCM/Analytics/Crashlytics only** — never
  Firestore, never Firebase Auth. **Cloudflare is never used.**
- **Images:** uploads go from the device straight to ImageKit with a signature
  from `imagekit-auth`; the ImageKit private key never goes in the app or this
  repo. Render every remote image through `KhatwaImage`/`KhatwaAvatar` (one
  year disk cache) — never a bare `Image.network`.
- **Every picture is framed before it is uploaded.** `lib/ui/widgets/image_cropper.dart`
  (`showImageCropper`) is the **one** editor: drag, pinch-zoom, rotate, a circle
  (or tile) guide, and a real high-resolution crop computed from
  `CropGeometry.sourceRect` — never a screenshot of the preview. The profile
  picture, the group picture in Admin Settings and the one in Create Group all
  go through it, and the square PNG it returns is what `KhatwaAvatar` masks, so
  the circle the member framed is the circle every screen shows. Never upload
  the picked file raw and let `BoxFit.cover` decide the framing.
- **The mushaf is the app's own download** — the page **fonts** (one small chunk
  per page, 604 of them) beside a bundled layout pack; the server never sends
  mushaf data. A font on the phone is served from the phone forever — never
  re-fetched by an open, a restart or an APK update — and a font that is not
  there yet downloads silently, with the page on screen always first in line.
  The sweep runs in a foreground service with a progress notification, and its
  queue is derived from the disk, so it resumes after a kill. No Wi-Fi
  rule, no prompt, no banner, no percentage outside the one Settings row and the
  notification, and one honest connection sentence
  only when an uncached page is opened with nothing reachable.
- **The push tiers are a function of the group's size, and they live in one
  place** (`push_tier` on the server, `kRealtimeMaxMembers` in the app — both 30
  for Realtime, 10 and 30 for pushes). «صديقك أنهى» is pushed to the day's first
  three finishers in a group of 1–30 and to nobody at 31+; a bid is pushed for
  the day's **first three bids at every group size** (owner's rule,
  2026-12-12) and only into the inbox from the fourth on; a group above 30
  members carries no Realtime
  stream at all (the ranking and the day view refresh by hand). Kinds a member
  must not miss — a nudge, a warning, an announcement, a join/report, a khatmah
  finishing, an app broadcast — are never tiered: they always push.
- **Every queued notification leaves at once, whoever wrote it.** A
  statement-level trigger on `notifications_log` (`notify_after_insert`) pokes
  the sender **once per transaction** — everything the transaction wrote is
  visible after the commit, so a bulk `insert … select` costs one HTTP call, not
  one per member — and a poke that cannot be made never rolls the row back.
  Before it, `place_bid`, the join and the kick/ban paths queued rows and forgot
  to poke, so a bid reached the phones two to fifteen minutes late (or waited
  for an unrelated nudge to flush it). A statement-level trigger is the rule:
  never add a per-row one, and never rely on a caller remembering `poke_notifier`.
- **The phone side has one channel and one live surface.** `send-notifications`
  addresses Android's `khatwa_activity` channel — created at startup by
  `ensureActivityChannel` («أخبار المجموعة», high importance) — so a push is a
  heads-up carrying the app's own name in Android's settings instead of the
  SDK's "Miscellaneous". While the app is open the system shows nothing, so the
  same news is shown as the app's own banner (`KhatwaToast` with the inbox's
  icon and «عرض»), never a bare snackbar.
- **The sender's deployment is part of the pipeline, and it is pinned in the
  repo.** `send-notifications` must be deployed with **`verify_jwt: false`**:
  `poke_notifier()` calls it from `pg_net` with **no `Authorization` header**,
  and the single-drain slot in the database (`claim_notifier_slot`) is the
  guard. `supabase/config.toml` pins the setting for the CLI; an MCP deploy must
  pass it explicitly, and after **any** deploy `list_edge_functions` must report
  `verify_jwt: false`. A redeploy with the default (`true`) is refused by the
  gateway (`401 UNAUTHORIZED_NO_AUTH_HEADER`) *before the function runs*: every
  push stops, rows pile up `pending`, and the inbox — which reads `sent` rows —
  goes empty. That is what silenced notifications from 2026-12-15 00:19 to
  2026-12-18 (deployed v21). The diagnosis is one query:
  `select * from net._http_response order by id desc limit 5;` — a `401` there
  is the setting, not FCM. **And a notification is never written `failed`:** a
  row that cannot be pushed — no device, a dead FID FCM answers `NOT_FOUND` for,
  or retries exhausted — is rendered into the **inbox** (`sent`, with the reason
  kept in `error`), because a `failed` row is invisible to the inbox and a
  member must never lose a notification to a stale device. Zero `failed` rows is
  the standing state (2026-12-15's 35 were repaired on 2026-12-18).
- **Group size is 10 by default and 300 at the ceiling.** A group admin
  self-serves 2–10 members (`update_group`); anything above 10 is an app-admin
  decision through a `member_limit_request` **with a written reason**
  (`admin_member_limit_requests` / `review_member_limit_request`). The app admin
  grants the **exact** number (it may differ from the request) and may add one
  short note; the write moves `groups.max_members` at once, and **every** cap
  read uses that column — `join_group_core`, `public_groups_list.is_full`,
  `unban_member`, the overview — so a raised cap is real on the very next read.
  Never raise a group's cap from the client, and never re-introduce a literal
  `10` in a cap check.
- **A member-limit decision answers the group's admins only — both ways.** An
  approval and a rejection each queue one in-app notification per group admin
  (`group_admin_ids`), and **members are never told**: they do not know a request
  was made and simply see the limit. A rejection must carry a reason
  (`reason_required`), and that reason is what the admins read, verbatim.
- **«رأيك مسموع» is anonymous to members, named to the app admin.** A
  suggestion is shown **publicly with no sender** — `list_suggestions` and
  `suggestion_public_row` return an explicit shape with no name, photo or date
  — so there is no «اقتراحك» badge and no member-side delete. The author is
  stored (`suggestions.author_id`, filled server-side from `auth.uid()`) but is
  returned **only** by `admin_list_suggestions`, which opens with the `forbidden`
  guard; the table has no client grants at all, so nothing leaks. **The admin's
  row is the public shape plus the author** — so it carries `liked_by_me` and
  honours `p_sort` exactly as `list_suggestions` does. It did not (until
  2026-12-17), and the cost was the owner's own board: every heart came back
  unliked after a refresh and the next tap *removed* the like. A like is written
  as the **state the member means** (`set_suggestion_like(p_suggestion, p_liked)`,
  idempotent in both directions), never as a flip, so a card whose view is stale
  can correct itself but can never invert the member's intent;
  `toggle_suggestion_like` stays for the builds already in the wild. Likes do
  know their member (one per member), because a vote is not an authorship. An admin's
  reply (`admin_reply_suggestion`) is public, appears in both card lists, and is
  the only way the board talks back. `created_at`/`completed_at` are for ordering
  only and are never displayed. Both tables are revoked from `anon`/`authenticated`, so the
  **server** refuses a non-admin: the admin panel and its per-card tools are not
  built at all for anyone else, and every admin RPC opens with the `forbidden`
  guard and appends its decision (delete, restore) to `app_admin_actions`. The
  ten-a-day creation cap is a counter keyed by `md5(member || Damascus day)`,
  pruned on every create, so no row names a sender. See
  `docs/suggestions-board.md`.
- **A report never leaves its group.** `report_member` → `group_reports` →
  `review_report` (`dismissed` / `reviewed` / `actioned`). There is no
  escalation status, no app-admin report queue, and no second channel: the ONLY
  thing that reaches the app admin from a group is a member-limit request. The
  app-admin panel is gated on the server flag (`my_app_admin`), never on local
  state, and is one queue read + one write per decision — no Realtime, no polling.
- **`profiles.is_app_admin` is set from the console, never from a client.** The
  grant excludes it, and a `BEFORE UPDATE OF is_app_admin` trigger refuses the
  change unless the statement runs as a privileged role. Every app-admin RPC
  (`admin_member_limit_requests`, `review_member_limit_request`,
  `admin_ban_user`, `admin_unban_user`, `admin_ban_ip`, `admin_unban_ip`,
  `admin_warn_user`, `admin_delete_account`) starts with the `forbidden` guard —
  add it to any new one, and never protect a panel by hiding it. Every decision
  appends one row to the insert-only
  `app_admin_actions`; the trail is never updated or deleted, by anyone.
  **An account deletion is two steps on purpose:** the RPC removes the data
  (leaving every group the way `leave_group` does, so no group is left without
  an owner) and the `delete-account` Edge Function removes the auth user — the
  RPC never touches `auth.users`, because only the service role may. The RPC
  refuses self and another app admin.
- **A group admin has exactly two ways to write to members, and both are gated.**
  `warn_member(group, member, body)` sends the admin's own text to **that one
  member** (one field, no hidden reason; never the owner/admin, never across
  groups); `send_group_announcement(group, body)` sends it to **every current
  member**, at most **2 per Damascus day per group**. Both bodies are required
  and sanitised server-side, both are insert-only (`warnings`,
  `announcements`), and neither adds a job, a poll or a Realtime subscription.
  The Admin Settings screens hide the controls for members, but the server is
  what refuses them.
- **A sanction's length is a server-side preset, and a suspension stops every
  write.** The admin names a preset (`mute` 24h/7d, `group_ban` 7d/30d,
  `app_ban`/`suspend` 7d/30d) and the server computes `ends_at`
  (`sanction_preset_interval`); a client-supplied `p_ends_at` is **refused**
  (`preset_required`), so no caller sets an arbitrary window, while a call that
  names no preset keeps the old indefinite behaviour so a shipped client is
  never broken. There is **no automatic escalation** — each decision is the
  admin's own. A `suspend` is enforced **server-side** by one BEFORE-trigger on
  every table a member-facing write lands in (`refuse_suspended`: `completions`,
  `bids`, `reports`, `suggestions`, `suggestion_likes`, `referrals`, `groups`,
  `group_members`, `join_requests`, and an UPDATE guard on `profiles`; nudging
  is caught in `assert_encourage_on`), with the one stable code
  `account_suspended` — reading (the wird, the mushaf, group and ranking views)
  is never touched, and no failed write leaves a partial row or a points
  side-effect. Expired sanctions stay recorded (`active` plus the server's own
  `expired` verdict); nothing prunes them and no job touches them. Every read
  that shows a sanction carries `server_now`, and every countdown is measured
  against the **server's** clock, never the device. See
  `docs/reports-penalties.md`.
- **Server `Asia/Damascus` time is the only time authority** (`AppConstants.timeZone`)
  — never the device clock. Exactly two jobs/day: 06:00 (wird) and 00:00
  (streaks/points).
- `personal_page_pointer` is independent of the group's `current_group_page`: a
  member's wird ends where that day's portion ends
  (`least(greatest(pointer, group_page) + pages_per_day, 604)`), so behind → the
  backlog + today in one range, ahead (after a bid) → their own next pages. Bids
  move the bidder's pointer only, never anyone else's portion; owed pages earn no
  points (`pages_read` still records them).
- **A khatmah has a start page, and the pointer is measured against it.**
  `groups.khatmah_start_page` is where the khatmah *begins*;
  `current_group_page` is where it has *reached*. Every path that seeds a
  pointer parks it one page before the start — `create_group` (whose
  `p_start_page` is a defaulted fourth argument, so `create_group(name, pages)`
  and `(name, pages, type)` still resolve) and `join_group_core` alike — because
  a pointer of `0` in a group that begins at 22 re-offered pages 1–21 as a
  backlog and produced the reported **1→26** instead of 22→26. Moving the start
  page re-bases in the same transaction: a member parked at the old beginning
  moves to the new one, a member who has read past it keeps their reading, and
  nobody is left behind a forward move; pending rows and their `start_pointer`
  follow, settled ones never do. `restart_khatmah` returns the start to page 1.
  `repair_khatmah_start_pointers()` is the one-time, idempotent version of the
  same rule for rows seeded before the column existed, and it only ever lifts a
  pointer below the khatmah or parks one with no completed wird, bid or reset
  behind it. Prove any change here with `supabase/tests/batch_13_*`.

## Logic that is load-bearing (do not "simplify" away)
- **A group has one owner and any number of admins.** `group_members.role` is
  `owner | admin | member`; `is_group_admin` means `role in ('owner','admin')`
  and `is_group_owner` means `role = 'owner'`. Exactly one owner per group (a
  partial unique index), and `groups.admin_id` is kept equal to that row by
  triggers — never write one without the other, and never learn "is this member
  an admin" from `groups.admin_id` (it names the *owner*). Promoting, demoting,
  handing the group over, and deleting it are the **owner's alone**; an admin
  removes plain members, never another admin or the owner; the owner is never
  removed — they hand the group over, or leave (`leave_group` passes ownership
  on). Hiding a control is never the guard: the server refuses the rest, and
  `supabase/tests/stage_d_group_roles.sql` is the live proof.
- Personal streak breaks on any missed day. Group streak **freezes** (not breaks)
  on exactly one miss; **breaks** on 2+ misses or the same person missing two
  days running.
- Bidding is future reading, **not days off**; the user still reads daily.
- **A bid is editable all day, and a completed one is a fact.** `place_bid`
  opens the member's next session after their own pointer, or reshapes the one
  still open — raising, lowering and cancelling are the same row, any number of
  times. A **completed** session is never rewritten: it cannot be touched by any
  call, and the next bid simply opens a new row (that rule replaced
  `bid_already_completed`, and closes the same loophole better — read 5,
  complete, bid 15 again is now two sessions, and the day still pays at most
  ten). The way back is `undo_wird`, which cancels a *measured* session, returns
  a *commitment* to `active` and recomputes the day. At most one open
  commitment at a time, clamped to the khatmah's end, so the `friend_bid`
  notice, the points and the pointer keep one source. The client stepper offers
  the whole remaining khatmah, not an arbitrary 20.
- **A mazayada can also be read, not pledged** (`docs/mazayada-sessions.md`).
  The reader finishes the wird and offers «إنهاء الورد» or «مزايدة»; a session is
  recorded with the pages it really showed (`record_mazayada_session`, its own
  `idempotency_key`, `started_at`), and «إنهاء مزايدة» ends it. A session may
  only count pages **above the member's pointer**, so nothing is ever counted
  twice, and it shrinks any open pledge past what was read. The day's sessions
  are **summed** and still capped at ten. One provider
  (`mazayadaSessionControllerProvider`) is the state the reader and اليوم share;
  an offline session is held on the device with its key and landed by
  `pendingMazayada`. «أنهيت مزايدتي» confirms the whole day in one call
  (`complete_mazayada`). Never add a second "extra reading" mode or a second
  board for it.
- «شجّعه» is **once per sender per recipient per Damascus day**, and a recipient
  takes at most **five** in a group per day; a recipient who turned «التشجيعات»
  off is refused outright. The three refusals keep their own names
  (`already_nudged_today`, `recipient_daily_limit`, `recipient_muted`) so the app
  answers each with one clean sentence — never a generic one. The button's settled
  state is the server's (`nudges_today`), and `can_nudge` says whether the member
  is taking encouragement at all.
- **Ranking V2 — the current points, ranking, badges and profile rules
  (2026-12-25)** (`docs/points-economy.md`, `docs/ranking-and-tiers.md`,
  `PRD.md` §10.4/§11). The older "10 + 1/page + before-noon + first-three" scale
  below is historical; days from 2026-12-25 use:
  - **Wird:** 2 points/counted page up to 20 + 10 completion (cap 50); an
    unfinished wird earns no page/streak points (adhkar still count).
    **Extra:** 1/counted page up to 15. **Adhkar:** morning 10 (Fajr–noon) /
    evening 10 (Asr–midnight), half of either 5, sleep or prayer group 5 once
    daily (cap 25). **Streak:** 1–10 on wird completion day. **Rewards:** +30
    full week (7/7 Friday), +100 completed khatmah. **Daily ceiling 100**
    (+rewards); **counted pages cap 60/day**; backlog still earns 0; freeze
    day earns no daily points. No before-noon or first-three bonus.
  - **Integrity:** a page counts only after **30s display**, once per
    user/day/page across all groups (`record_page_display`, 48h offline sync);
    a dhikr counts on item completion (`record_adhkar_item`), fast taps refused,
    idempotent; both write through `ReadingActivitySync`.
  - **Seasons/ranking:** fixed Saturday–Friday week, calendar month, all-time;
    five classifications Pages (default), Points, Khatmahs, Streak, Invitations
    («النشاط الدوري» gone); `get_ranking_board`/`my_ranking_position`/
    `ranking_season_clock`; movement from `ranking_places` snapshots; ties by
    metric then active days then pages, shared `rank()`. My-rank card is in-flow
    at the end of the list, emerald hero radius 18, avatar 44, gold «أنت», no
    progress bar or «ينقصك».
  - **Badges (16, server-side):** repeatable season counter badges, current
    `khatwa_leader` (transfers, never stays), one-time achievements; fixed
    season closing in the midnight job; real-history backfill (never invents
    past champions; no retroactive weekly bonus); `badge_celebrations` queue
    marked shown server-side; celebrated one at a time with badge artwork,
    plain dim + glow (never `BackdropFilter`), reduce-motion aware.
  - **Profile V2:** real streak and join date on general + group reaches; join
    date numeric `12 / 3 / 2026`; no role row on general; no sanctions section;
    no «شجّعه» anywhere in profile; red report button; name-only shared groups;
    Saturday–Friday labelled week strip (check/x/gold clock, no summary);
    earned-badges-only grid (×N / الآن). Statistics: five-source «مصدر النقاط»
    card with a **«يومي» / «الكل»** selector (daily from
    `my_points_sources_today`, current Asia/Damascus day, summing exactly to
    today's total; all-time from `my_points_sources`) + all 16 badges in three
    groups with locked/progress (`my_badge_stats`). The member profile avatar
    keeps top headroom so its gold ring and glow are never clipped.
  - **Invitations:** confirm after invitee completes **3 distinct days**
    (`referral_qualifies`); +5 link bonus and one-time paid once unchanged.
  - **Freeze:** stays `public.freeze_price()` (100) for now; recommendation to
    raise to 150 is pending owner approval — do not change it unasked.
  - **Migration order:** `20261225010000` points/pages/adhkar/referrals,
    `20261225020000` badges/seasons/ranking, `20261225030000` profile/badge
    reads/celebrations, `20261225040000` daily points source + admin users
    newest-first order. Tests: `supabase/tests/ranking_v2.sql` + full harness.
  - **App-admin lists/stats:** «المستخدِمون» is newest activity first
    (`coalesce(auth.users.last_sign_in_at, profiles.created_at)`), with compact
    rows (avatar, name, email, groups/pages counts) whose four actions expand
    under one tapped row at a time; search still runs on that sorted list.
    «الإحصائيات» uses the same hierarchy/tokens: hero khatmahs, users/groups
    pair, wide pages card, and the real `updated_at` footer; numbers scale down
    rather than clip and labels wrap.
- Completions carry an `idempotency_key`; offline syncs use real client time but
  server midnight still decides the day.
- Admin leaves without a successor → **oldest member becomes admin**.

## No-Action Register (already built — do not rebuild)
These systems are complete and must be extended, not replaced. A change may touch
one only through a roadmap task that names a verified defect.

- Backend schema, RLS policies, and RPCs (extend via migration only).
- Notification kind→switch mapping (`notification_pref_kind`) and
  `notify_after_insert`.
- Points economy (`recompute_day_points`, `points_ledger`).
- OTA patch pipeline, the golden-rule drill, and `tool/check_ota_gate.sh`.
- Dual-ABI release and mirror tiers.
- Device-local reminders (`ReminderService`).
- The single Mushaf reader and the account reading position.
- The single `SupabaseClient`.
- Shared UI engine: `KhatwaLoadGate`, `KhatwaSkeleton`, `KhatwaEmptyState`,
  `KhatwaDialogCard`, `KhatwaAvatar`/`KhatwaImage`, `KhatwaGroupAvatar`.
- `CodeTextInputFormatter` and the server-side code normalisation.
- Free-tier caching/bounding policy.
- `tool/preflight.sh` and `tool/check_ota_gate.sh`.

## Scope boundaries
- PRD is **back end only**; the **UI/UX design is OpenCode's** (see *Design
  system* above) — implemented natively against `design_reference/`, which is
  the design identity rather than an approval gate. Keep design specs out of the
  PRD.
- **Not in MVP (Phases 0–1):** bidding, points, freeze, public groups,
  reporting/banning, advanced admin, ImageKit, khatmah certificate. Those are
  `tasks.md` Phases 4–6.
- Out of scope entirely: iOS/Apple login, website/domain, monetization,
  audio/tafsir/translation in v1.
