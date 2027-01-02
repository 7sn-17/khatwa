# AGENTS.md

**Khatwa** (خطوة) — an Android-only, Arabic-first daily group Quran-wird app:
groups choose pages/day, the app hands out the wird, members mark it done, and
personal + group streaks keep everyone going. Free tier only, no monetization.
Flutter app + Supabase backend (Postgres, Auth, Realtime, Edge Functions,
pg_cron, pg_net); Firebase is FCM/Analytics/Crashlytics only.

`PRD.md` is the behavior authority; `tasks.md` is the historical build sequence;
`docs/tasks/POST_AUDIT_ROADMAP.md` is the post-audit work tracker (a plan, never
authorization). For a fresh session read **`AGENT_PROMPT.md`** (standing brief,
file reading order, traps) and the relevant `docs/*.md`. Treat `tasks.md` as
intent, not a contract: bring stale lines up to date rather than bending the
product to match them.

## Working rules

- **Docs follow every change.** Update the matching docs in the same change:
  PRD/tasks/roadmap for behavior, `supabase/README.md` for schema/RPC/jobs,
  `README.md`/`docs/SETUP.md`/`docs/RELEASING.md`/this file for setup/CI/release
  changes, and the step write-up in `docs/` for UI/design changes. Never leave
  docs stale or duplicate existing docs.
- **Branch isolation (permanent).** Never work on `main`. Branch from latest
  verified `origin/main` with a descriptive prefix (`fix/`, `feature/`,
  `improve/`, `test/`, `ci/`, `docs/`). Keep unrelated tasks separate; push
  branches, open a PR to `main`, and **never merge without explicit owner
  approval** (even with green CI). Never force-push/reset `main` or change
  GitHub protection settings. Roadmap/doc-only branches are the exception and
  are never implementation bases.
- **Validation.** Run `./tool/preflight.sh` (format + 80-char check), the SQL
  suites `./tool/sql_tests_isolated.sh`, inspect `git diff main...HEAD`, check
  for unintended files/secrets, and let CI run `flutter analyze`/`flutter test`
  (this checkout has no Flutter/Android SDK; see below). Never report a check
  passed that did not run. Before review, confirm CI is green.
- **Database engineering authority (owner, 2026-12-15).** Routine DB work is
  engineering, not an approval gate: create/modify migrations and apply them to
  the intended database when authorized by the task, then verify schema,
  migrations, tests and app agree. Safeguards: never leak secrets; never use
  production data as a test environment; verify target/environment; preserve
  user data; prefer backward-compatible reversible migrations; never silently
  drop data or run destructive bulk operations without a safe strategy; verify
  results; never hand-edit remote schema outside migrations. If target or
  credentials are unclear or integrity risk cannot be mitigated, stop only that
  operation and report the blocker.
- **Verification reality.** Termux checkout: Dart, git, gh, node, local
  Postgres; **no Flutter SDK, Android SDK, or working analyzer**. Do not try to
  run Flutter on the phone. `./tool/preflight.sh` checks formatting/parsing and
  the 80-char rule. `./tool/sql_tests_isolated.sh` builds a disposable local
  Postgres from `supabase/migrations/` + `supabase/tests/harness/` and runs all
  SQL suites (net/http no-op; safe). `android/` is generated, not committed:
  `./tool/bootstrap.sh` creates it and `tool/patch_android_release.py` patches
  it (minSdk 24, compileSdk 37, OAuth deep link, Arabic label, permissions, FCM
  meta-data/icon/color, reminder receivers, desugaring, battery-optimization
  permission, Google Services plugin). Bootstrap also runs
  `node tool/generate_brand_assets.mjs` (launcher/notification icons and the
  launch ground). The native launch ground must stay exactly
  `KhatwaColors.hero`, matching the Flutter splash first frame;
  `test/brand_ground_test.dart` guards it. Console-only setup (OAuth clients,
  `google-services.json`, FCM) is in `docs/SETUP.md`.
- **Owner tests on device; the report does not apologise.** Never write "not
  tested on device" or "screenshots blocked". End every report with a concrete
  **manual verification list** (exact taps in order). Automated bar still
  applies: preflight, analyze, tests, SQL suites.
- **Release/patch notes are mandatory.** APK release: bump `version: X.Y.Z+N`
  in `pubspec.yaml`, write the Arabic body in `release_notes/ar.txt`; OTA
  patch: `release_notes/patch_ar.txt`. **Write for the member:** a very short
  plain introduction of one to three short lines, with no title, no headings,
  no bullet symbols and no emoji; the introduction is the whole note (no
  separate lead line, items or closing formula). No repetition, no external
  app/source names (e.g. never name Athkari), no internal/developer detail.
  Body only — never repeat a «ما الجديد» heading; no internal words
  (migration/RPC/CI/OTA/Edge Function/database/admin/penalty/code);
  `tool/check_release_notes.sh` enforces the forbidden list. **Owner approves
  notes before any publication.** No release/patch without explicit approval.

## Commands (where Flutter exists; same as CI)
```
./tool/bootstrap.sh                 # android/, brand assets, .env, pub get
dart run build_runner build --delete-conflicting-outputs
dart format lib test
flutter analyze                     # very_good_analysis + riverpod_lint
flutter test
./tool/preflight.sh
./tool/sql_tests_isolated.sh
```
`*.g.dart`/`*.freezed.dart` and `app_localizations*.dart` are gitignored; run
codegen/pub get after model/provider/l10n changes. CI `.github/workflows/ci.yml`:
`verify` (format → pub get → build_runner → analyze → test), `detect`, `release`.
Adding/removing/upgrading a dependency or editing `pubspec.lock` needs a stated
reason and green Lockfile run; owner approval for lockfile/build-size/runtime/
patchability changes. `flutter_patcher` stays pinned exactly (`1.1.3`).

## Releases & OTA (condensed; full detail in `docs/OTA.md`)
- **Strict Golden Rule:** every release must be a patchable OTA host (`ota:
  true`); if `flutter_patcher` cannot produce a host, abort — never publish a
  non-OTA build. Only `platforms: arm32-only` is exempt by design.
- Releases ship arm64 `Khatwa.apk` (OTA host) + 32-bit
  `Khatwa-armeabi-v7a.apk`; `update.json` has `apkUrls` authoritative when
  present, legacy `apkUrl` = arm64. Never hand a 32-bit device a 64-bit APK.
  A failed/killed 32-bit build never sinks the release (own `arm32` job,
  continue-on-error, artifact, cache, 3×12min retries with tee'd logs); arm64
  publishes alone with no `armeabi-v7a` entry. Never add per-ABI patch catalogs;
  only arm64 hosts are patchable.
- **Default to OTA for patchable Dart/UI/asset changes** (no version bump;
  `patch.yml` on `main`). Bump only for native/plugin/lockfile/removed-asset
  changes. A commit without a version bump does not trigger an APK release.
- **Cumulative OTA rule (owner, 2026-12-29):** every new OTA patch must be
  built from the latest cumulative `main` and include every previous patch's
  changes, never from the official release alone. Before publishing, verify and
  list explicitly the previous patches included in the new cumulative batch;
  never let a new patch drop an earlier fix.
- APK updater/OTA live in `lib/features/updates/` behind `PatchEngine`;
  `UpdateGate` above router; `PatchBootstrap` in `main.dart`; fail-soft. OTA
  resumes `.part` with Range, retries + jitter, size-gated parallel chunks,
  applies next launch with rollback, one «ما الجديد» card, APK supersedes patch,
  no foreground service. Update load is bounded: APK catalog ≤1/foreground
  session and ≤1/60min; OTA catalog ≤1/resume and ≥30min apart, cold start
  skips if run within 5min + per-process jitter; conditional `If-None-Match`
  requests; shared long-lived `http.Client` never closed by providers.
- **OTA crash protection & silent recovery (2027-01-02):** `PatchBootstrap`
  initializes `flutter_patcher` with `maxCrashCount: 3` (native default 1
  blacklisted a healthy patch after one transient failed start / process kill
  / missing file) and `verifyAfter: 5s`; `main.dart` installs its
  `FlutterError.onError` before init so the plugin wraps it. On every boot
  `PatchController` records the native boot status/message/crashCount/recordedAt
  plus the staged-file presence in persisted `patch_diagnostic_v1` and
  `PatchState`; `classifyPatchBoot` explains `healthy` / `noPatch` /
  `missingPatch` / `missingFile` / `circuitBreaker` / `bootFailed` /
  `hookFailed` / `versionMismatch` / `unknown`. Any unhealthy/missing known
  patch (or a missing staged `.fptc`) sets `_recoveryPending`, and the same
  cold start (and resume) bypasses the cold-start floor/cooldown and runs a
  **completely silent** recovery check: no banner (`PatchState.silent` removes
  `shouldShowBanner`), no toast/dialog/notification, no pending announcement.
  Recovery clears the local blacklist when the boot reason is circuit breaker
  (or on a `blacklisted` apply result), reuses the staged `.fptc` when it still
  matches size, otherwise re-downloads it, and reapplies the catalog's latest
  cumulative patch for this build (including a sequence already accepted while
  the native active candidate still exists, repairing missing native files).
  Native `flutter_patcher` stores the active patch in internal
  `filesDir/flutter_patcher_<strategy>` and state/blacklist/high-water in
  `shared_prefs/flutter_patcher_<strategy>.xml`; Android "clear cache" does not
  remove them, "clear data"/reinstall does, and low storage does not normally
  delete app-private files. The staged `.fptc` lives in app-support `ota/`
  (not cache); a missing staged file is detected on boot and restored. Native
  `clearBlacklist()` resets bad/crash flags but keeps the accepted sequence
  high-water mark; a hard circuit-breaker rollback of the same sequence is
  therefore recoverable by a newer published sequence, while missing files and
  transient failures are repaired in place. The diagnostics card
  (`OtaDiagnosticsCard`) is hidden from Profile and every visible surface for
  every account; it opens only through the secret gesture: **five consecutive
  long presses on the version number at the bottom of About within 6 seconds**
  (reset window) push `OtaDiagnosticsScreen`. The About version footer shows the
  ordinary current version only. Anyone taught the gesture can open the full
  diagnostics; it shows persisted boot reason/crash count/message/time,
  staged-file presence, recovery reason/result/time, known/running/accepted
  seqs and expandable engine details. Tests: `patch_controller_test.dart`,
  `patch_diagnostics_test.dart`, `patch_bootstrap_test.dart`,
  `ota_diagnostics_gate_test.dart`.
- Catalogs read order: jsDelivr → Statically → raw.githubusercontent → GitHub
  Releases → Supabase (`app_catalogs`), free mirrors first because GitHub is
  blocked on some networks. CI purges jsDelivr on publish. Never mirror APK or
  `.fptc` through Supabase; only tiny JSON catalogs. Committed `updates/*.json`
  and `app_catalogs` stay in sync.
- Update dialog always offers «تحديث»/«لاحقاً» plus «تحميل من تيليجرام»
  (`https://t.me/khatwa_a`); release run fills `tool/telegram_post.sh` text.
- OTA health: CI jobs pinned `ubuntu-24.04`; `flutter_patcher` exact +
  committed `pubspec.lock`; `flutter pub get --enforce-lockfile`; never pass a
  strategy to `patch`; release runs one `patch` (expect `PATCH_NO_CHANGES`) and
  reports OTA health. Full triage in `docs/OTA.md`.

## Confidentiality
Public repo. Never commit `.env`/real keys, Supabase `service_role`, Firebase
service-account JSON, `google-services.json`, keystores (`*.jks`/`*.keystore`),
`key.properties`, `FLUTTER_PATCHER_KEYS`, or tokens. Real values stay in
gitignored `.env`; commit only `.env.example` placeholders. Release keystore:
`~/keys/khatwa/khatwa-upload.jks`; OTA keys: `~/keys/khatwa/flutter_patcher_keys.txt`.

## Architecture
Strict downward dependency **ui → logic → data**. `lib/ui/` never imports
`data/` or `supabase_flutter`; `lib/logic/` holds Riverpod providers/services;
`lib/data/` is the only layer touching Supabase/Firebase; `lib/core/` config,
theme, router. `lib/ui/models/` holds presentation models + pure mappers. The
demo/placeholder layer is gone — never reintroduce it; bind to real providers.
Absolute `package:khatwa/...` imports; `package:material_ui/material_ui.dart`
(not Flutter material); `package:cupertino_ui/cupertino_ui.dart` for Cupertino.

- **Mushaf** (`lib/features/mushaf/`, `docs/mushaf-reader.md`): one text reader
  (bundled QCF layout pack + downloaded per-page QCF v2 fonts; two bundled
  tafsir books; no page images). Every entry goes through `openMushafReader`.
  Never draw app text on a page; surah band images verbatim in their cartouche;
  two strips only (surah/juz top with theme-accent gradient underlines, page
  number bottom between two accent marks) clearing system bars; one script size;
  basmala image tinted; page turns under finger (cancel warm-up on gesture
  start; chrome steps aside during a drag; no downloader queue/rebuild work on
  the gesture path; commit on settle). **Computed reading position vs
  browsing:** only a page that completed its continuous 25s dwell writes
  `reading_positions`/`MushafReadingPosition` (scope = assignment id or `free`;
  device first, account second, offline pending retry; legacy unscoped rows
  become browsing); page turns/pauses/exits write only the local
  `MushafBrowsingPosition` used by the Mushaf tab «تابع من حيث وقفت». Fast
  flipping/search never moves «اقرأ الآن»; a counted page from another
  assignment (new day/group/khatmah) falls back to the new start, while the same
  assignment keeps backward rereads and mazayada pages. Reading an assignment's
  page also calls
  `record_reading_page` only after five continuous seconds on it so pages/points
  move live before «أنهيت وردي» (completion still credits its full range);
  live pages outside the assignment count as extra pages and survive turning
  back; surah
  band and ayah share cards as documented; page share is the clean page alone
  (no footer, margin or QR); no second reader/WebView/image viewer. Reader
  chrome is a calm light glass (small chrome only: BackdropFilter sigma 18, no
  drop shadows, thin luminous border; 6dp title/tools gap); **large overlays**
  (bookmarks, go-to, reciters, tafsir, settings, menu/theme/go-to panels) and
  the recitation card use flat theme-tinted surfaces with **no BackdropFilter**
  so opening sheets and ticking recitation stay smooth; close circle, title
  capsule, tools capsule (bookmark/share/three-dot) and floating progress pill
  (page number updates live while dragging) compose the top/bottom chrome.
  Three-dot menu items all functional (appearance, go-to picker with field/
  surah+juz/slider, bookmarks, tafsir, recitation toggle, copy page, reading
  settings); go-to panel stays visible above the keyboard
  (`resizeToAvoidBottomInset: false`). Reciter list is lazy-built, carries a
  portrait for every reciter; saved ayahs use the sheet design and navigate
  from both the tab and reader. Sixteen reader-only themes (فاتح، كريمي، رملي،
  وردي هادئ، أخضر ناعم، زيتوني هادئ، بحري فاتح، بني ورقي، داكن، أزرق ليلي،
  أرجواني ليلي، أسود نقي، أزرق سماوي، نعناعي، فحمي دافئ، عنابي) recolour page/ink/underlines/chrome and persist in
  `mushaf_reader_theme_v1`; default follows app brightness. Tafsir sheet v4:
  content-sized glass sheet, one ayah at a time in Amiri with gold number
  medallion, top source selector capsule + copy/share, highlighted
  emerald/gold tafsir (ayah font scales smoothly by length: 27.5 short → 16
  compact for Ayat al-Kursi/2:282, system text scale still applies); bottom nav
  shows ALL ayah numbers of the current page in one horizontal row of tappable
  circles (current highlighted), with prev/next arrows on the right/left
  crossing pages and surahs; copy/share is the clean plain text «سورة …، الآية … / ﴿…﴾ /
  التفسير الميسّر:|التفسير المختصر: / … / من تطبيق خطوة» with no source or
  edition footer; bookmarked ayah taps navigate
  and select (including same-page seed update).
- **Mushaf text selection/recitation** (`docs/mushaf-reader.md`): whole-ayah
  selection with two taps, handles snap to ayah boundaries; a handle drag
  targets whole ayah spans (reaching the middle suffices) and commits on
  release; plain `text` field
  only; recitation follows word/ayah timings from the source (never invent a
  word), streams from Quran.com QDC/MP3Quran (no blocked hosts), timings cached
  only, native Media3 `KhatwaPlaybackService` owns the only player and media
  notification (`addSession` required; fresh `khatwa_media_playback` channel;
  custom prev/next surah commands; no Dart AudioPlayer; no server audio; no
  caching except member downloads). Ayah-by-ayah reciters use MP3Quran's own
  `ayah-timings` with the matching audio (Aziz Alili stays on verified QuranCDN
  timings), so the chosen ayah always starts exactly there. Whole-reciter
  download resumes `.part` with Range and trusts the transfer, not catalog
  sizes; progress counts surahs.
- **Recitation card:** floating, draggable, position kept; header shows the
  surah on the right and ayah number beneath it with a Lucide headphones circle
  (no repeated reciter name); named pill (RTL: listen icon right, centered
  name, chevron left); transport previous/next icons are mirrored for RTL
  (previous right/right-pointing, next left/left-pointing); only the last
  chosen reciter id is persisted
  in `mushaf.recitation.reciter` (never a verse/location; a new verse always
  seeks to itself and ignores stale old ticks); word-timed reciters keep the
  last word through pauses instead of flashing the whole ayah, while
  ayah-timed reciters use a continuous per-line wash; page wash listens to
  `RecitationController.cursor` only.
- **Reader search:** `parseMushafQuery` handles words, surah name/number, ayah
  references (folded Arabic/Latin digits, hamza/ta marbuta), juz, page; one
  direct-result card. Search field lives in the tab; `الأجزاء` is the only road
  to ajza', its three tools are separate cards, page grid is 604 text-only tiles.
- **Mushaf download:** Settings → القراءة row starts a foreground-service sweep
  with working pause/resume/cancel via `khatwa/download_service`; queue derived
  from disk; `fetchNow` bypasses sweep for current page; no Wi-Fi rule/prompt/
  banner/percentage outside the row/notification; one honest offline sentence.
- **Prayer** (`lib/features/prayer/`, `docs/prayer-screen.md`): real local
  engine, GPS, exact alarms via the one shared `flutter_local_notifications`
  response bus, ordinary prayer notifications (no adhan audio/screen/voice/MP3/
  adhan mode; removed 1.3.3), SharedPreferences, IANA/DST, WorkManager travel
  refresh, native timezone/clock receiver. Location permission asked only when
  section opens with Arabic rationale; refusal opens city picker. No Supabase.
  Four licensed Pexels hero images. All surfaces use `KhatwaTokens` (no second
  palette/hardcoded surface hex; only dark scrim over photos). Shell tabs:
  المواقيت and صلاتي only; no qibla/compass. «الإقامة» settings has persisted
  «تنبيهات الإقامة» switch (default on) removing only the separate iqama
  notification; other alerts/widget switches independent. Eight native
  `AppWidgetProviders` (circular/glassBar/gridImage/grid/arc/list/minimal/
  timeDate) driven by 32-day snapshot; no size picker; per-design «حجم المحتوى»
  70–160% (default 100%; rings of circular/timeDate never scale); native uses
  dp not sp, shrink-to-fit only last resort; branded top toast on save/pin.
  Nine material backgrounds (except gridImage) as real painted layers mirrored
  in Dart/Kotlin; cached per family/background/size; per-element colors with
  preset palettes + wheel + hex; `withBackground` only follows defaults until
  custom. timeDate is 2×2 circle with Umm al-Qura date, 12h clock, next prayer,
  compact remaining; ring stroke ~double. RemoteViews layouts only allowed
  classes (FrameLayout/LinearLayout/ImageView/TextView/Chronometer; never
  Space/View; guard test). Chronometer + boundary alarms + boot/package/
  timezone/date receivers; next alarm sleeps to real change (minute tick only
  with placed timeDate); removing last widget cancels. Per-widget-id native
  config (`widget_config_<id>`). Quiet widget reminder (`widget_reminder.dart`)
  after 1.2s as centred `KhatwaDialogCard`; ≥3 days apart, ≤3 times, never when
  widget placed; «لاحقاً»/«إضافة أداة». First prayer entry requests location
  immediately then combined permissions card; no full-screen permission row.
  Native extras copied by `tool/patch_android_release.py` (never hand-edit
  generated `android/`).
- **«عُدّة» gateway** (`docs/udda-gateway.md`): title, Hijri pill, three cards
  only (المصحف wide, مواقيت الصلاة والأذكار side by side), approved 3D PNGs
  verbatim in mihrab-arch panels, no subtitles/counters/times/hadith. Mushaf
  card pushes existing `MushafScreen` on `KhatwaSubRoute`; prayer/adhkar open
  their real entries. Other mushaf paths open reader directly. Tab icon
  `kUddaTabIcon` (backpack default) in `navigation_and_feedback.dart`. New
  bundled assets ⇒ full APK release, never OTA.
- **Adhkar card schedule/points/windows (2026-12-31, windows 2027-01-01):**
  Today card shows waking (Fajr–09:00), morning (secondary after waking to
  18:00), evening (from 18:00), sleep (after Isha's display window until Fajr),
  and per-prayer after-prayer display windows (Fajr→sunrise, others
  adhan+60min) via pure `adhkarCardSlotFor`; time-specific windows outrank
  waking/sleep and secondary morning/evening; completing shows the completed
  look ~2.2s then advances. **Counting windows** (`adhkar_windows.dart`,
  `adhkar_window_for`): waking Fajr–09:00, morning Fajr–18:00, evening
  18:00→next Fajr, sleep Isha→next Fajr, each after-prayer prayer→next prayer
  (Fajr→Dhuhr→Asr→Maghrib→Isha→next Fajr); each window anchors to the date it
  starts so sleep/Isha/evening completed before midnight stay complete after
  midnight until Fajr; after Fajr a new window starts. Local progress is keyed
  by window anchor; readings outside the agreed window are not saved/recorded
  or counted; partial progress resumes in the same window; crossing a prayer
  boundary in the open screen drops the old prayer's partial and starts the
  new prayer. After-prayer local keys `after_prayer:<prayer>` send
  `<prayer>:<item>` and pay 1 point per completed prayer set (max 5/day,
  idempotent; pre-prayer readings never count for that prayer, and retries in
  the same window never pay twice). Sleep 5, morning/evening 10/10, adhkar cap
  30. `record_adhkar_item` human floor 50ms/repeat, stores `window_key` and
  window anchor `day`, offline sync uses real completion time/window;
  `my_adhkar_stats` today flags are active-window based (sleep/Isha before Fajr
  use yesterday's anchor), streaks/days count completed anchors; local merge
  uses window anchors. Itemized `my_points_sources(_today)` name every source
  incl. adhkar groups, streak, rewards, invitations, adjustments, losses,
  backlog and any legacy remainder, total = adjusted ranking total and exact
  itemized sum. Backlog pages = 1 point per two completed backlog pages per day
  (odd waits same day).
- **Adhkar** (`docs/adhkar-screen.md`, `docs/azkar-reading-screen.md`): bundled
  content `assets/adhkar_content/` (411 items: morning 29, evening 30, sleep 15,
  after-prayer 13, waking 3 from Athkari 4.0.10; duas 105 in 13 doors; daily
  216). Landing six categories with real counts; «الأدعية» opens pure-Dart
  `DuaCategoriesScreen` (13 library-icon cards, Khatwa token gradients, no
  photos; door header also pure gradient). Reading screen: floating bar
  (progress + Aa size + font-type picker), remaining-count pill wide (~48% card
  width, min 140/max 220, large number, tight shadow), press contraction/spring
  on card+pill, rolling number, drawn completion check, once-per-group
  `KhatwaCelebration`; reduce-motion respected. Card artwork/prefix/ref/note,
  corner share, no bottom share button. Bundled fonts: Amiri (Quranic naskh,
  default adhkar text) + IBM Plex Sans Arabic; font picker registry
  `kAdhkarFontOptions` (`adhkar_fonts.dart`), persists
  `khatwa.adhkar.font.v1` via `AdhkarProgressService`, applies to card/share;
  future font = one registry entry. Share renders high-res PNG with app mark +
  collection/count footer; image alone, no caption/subject/text. One theme:
  `AdhkarPalette.fromTokens`; no second palette; no diamond/square/line motifs.
  Today's emerald `AdhkarTodayCard` replaces week strip; per-day/category
  progress in SharedPreferences; completed stays tappable; refreshes on
  prayer-time/location/resume. Eight owner images via `kAdhkarImageAssets` only.
- **Firebase/FCM** (`lib/logic/services/` only): device addressed by Firebase
  Installation ID (FID; `getToken` deprecated), delivered only via
  `onRegistered`; `DeviceRegistration` uploads every FID, sign-in uploads cached
  first, `registrationId()` falls back to unregister+register; only
  `send-notifications` talks to FCM with `message.fid`; no device still writes
  inbox row. `send-notifications` deployed `verify_jwt: false` (pinned in
  `supabase/config.toml`; check `list_edge_functions` after deploy). A 401 in
  `net._http_response` means setting, not FCM. Notifications are never written
  `failed` — render into inbox `sent` with reason in `error`. One Android
  channel `khatwa_activity` (startup `ensureActivityChannel`); foreground shows
  app banner (`KhatwaToast` + «عرض»), never bare snackbar.
- **Offline mode (2026-12-31, `docs/offline-mode.md`):** every user action works
  without internet and is saved in one ordered durable queue
  (`OfflineQueueStore`, SharedPreferences; `OfflineSyncEngine`) with its real
  time/idempotency key: pages, wird finish/undo, bid place/increase/decrease/
  cancel/confirm, measured mazayada session, adhkar (plus legacy queues are
  adopted once). Sync drains strictly in order, stops at the first retryable
  failure (partial progress persisted), drops only permanent server refusals,
  removes legacy entries on success, and never duplicates a replay. Server
  accepts offline actions up to 7 days on their own assignment day/time,
  rejects future >15min/too-old, repairs a frozen/missed day (restores freeze,
  clears absence penalty, re-finalizes group day) and refreshes today's pending
  assignment when a late pointer moved. Foreground: adaptive single DNS retry
  while confirmed offline (8/16/32/60s, cancelled on pause/online), auto sync +
  provider invalidation on reconnect; WorkManager periodic 15min only while the
  queue is non-empty and cancelled when empty. **There is no offline card and
  no offline announcement toast/strip:** first app entry shows the skeleton
  while loading; success paints real data, failure paints the saved data on the
  exact same screen and design. The only marker is a centred label at the top
  of Today's/Group's wird card: «وضع عدم اتصال بالإنترنت (آخر بيانات محفوظة
  تُعرض الآن)» (removed immediately on reconnect, without interrupting the
  reader). `MyGroups` is network-first with saved-group fallback on failure;
  group bids cache + overlay optimistic bid state; pulls reload network-first
  and show «تعذّر تحديث البيانات» on failure while keeping old data; group/day/
  week caches back offline opens; sign-out clears the queue. **Reading position
  is one source for every reader entry:** the reader always resumes the saved
  page for read-now/continue (not wird/bid start), explicit navigation still
  opens its exact page, every exit saves the page locally immediately and
  uploads it (retried on reconnect/next launch/background), newest timestamp
  wins across devices, and a new day skips yesterday's page if it is before
  today's wird start. **Mazayada closes on leaving the reader/app:** back,
  close, pause, kill (recovered on next open) record the session immediately;
  the last page counts only if its 25s dwell completed. Tests:
  `offline_sync.sql`, `offline_sync_test.dart`, `offline_saved_label_test.dart`,
  `reading_position_test.dart`, `reader_dwell_test.dart`.
- **Caching/loading/empty:** hybrid — dynamic reads (wird/day view/leaderboards/
  groups) network-first, never stale; own facts cache-first, silent refresh.
  `GroupDayStore` offline fallback only for today's row. First app entry shows
  the skeleton while the network read runs; a failed read paints saved data
  with the offline label. `KhatwaLoadGate` / `KhatwaLoadingPlaceholder` /
  `KhatwaSkeleton`: existing data wins, nothing first 300ms, failure states
  «إعادة المحاولة», 150ms swap; skeletons mirror geometry. Buttons waiting on server take `busy`/`busyLabel`, dead + spinner
  inside; only exception «أنهيت وردي» offline queue shows «سيُزامَن». Every
  empty list uses `KhatwaEmptyState` (SVG tinted emerald; action way out);
  dynamic screens pull-to-refresh awaiting providers: Today, Groups, Group
  (all three tabs: members/done, bids, group streak, khatmah), Ranking, Profile,
  Statistics, Mushaf tab and the notifications/group-log sheets; a failed pull
  shows one clear toast and keeps the old data. See
  `docs/loading-and-caching.md`.
- **No visual-only controls:** every control writes server/SharedPreferences
  and invalidates; unbuilt features are removed or behind off-by-default
  `FeatureFlags`. Disabled state only from real server/in-flight fact.
- **Server time** `Asia/Damascus` only; exactly two jobs/day: 06:00 wird and
  00:00 streaks/points. Client times never trusted for day boundaries;
  completions idempotent/offline-safe.

## Design system (OpenCode is design authority)
Design identity in `design_reference/` (HTML reference + handoff); implement
natively, never WebView/HTML copy. Owner-stated decisions are requirements;
otherwise extend tokens/shared widgets and keep Khatwa recognisable. Details in
`docs/*.md` and `docs/adhkar-screen.md`.

- **Tokens** `lib/core/theme/design_tokens.dart`: `KhatwaTokens` light+dark,
  `KhatwaRadii`, `KhatwaSpace`, `KhatwaMotion`, `KhatwaText`. Widgets use
  `KhatwaTokens.of(context)`; no hardcoded colors/radii/sizes; semantic colors
  in `app_theme.dart` as light/dark pairs. `KhatwaColors.hero` frozen (launch
  ground + `brand_ground_test.dart`).
- **Fonts:** IBM Plex Sans Arabic bundled 400/500/600/700; Amiri 400/700 OFL
  bundled for Quranic print (surah names, cartouche, tafsir quote). The adhkar/
  dua default is the exact Athkari 4.0.10 reading font `Muhannad` (file
  `assets/fonts/adhkar/muhannad/Muhannad.ttf`, internal family Droid Naskh Shift
  Alt, Apache 2.0 per its name table) with Athkari's card metrics (weight 400,
  line-height 1.6, justified, prefix/note size ratios). Text, prefix, reference
  and note follow the picked font; counters/UI stay IBM Plex. The picker keeps all
  existing faces and adds 8 more OFL faces (22 total), shown to members only as
  neutral numbered labels «خطوة 1»…«خطوة 22» (never font names in the picker;
  licences remain in the ARB copy for the website; the in-app About sources
  section was removed on owner request). See
  `lib/features/azkar_lab/reading/adhkar_fonts.dart` and `docs/adhkar-screen.md`.
  Never fetch app fonts at runtime.
- **Icons:** Lucide (`lucide_icons_flutter` + vendored `assets/fonts/lucide/
  lucide.ttf` via `Lu` in `lu_icons.dart`) everywhere except bottom bar
  Hugeicons stroke-rounded (`HugeIcons.strokeRoundedHome01`, `kUddaTabIcon`,
  `strokeRoundedUserGroup`, `strokeRoundedTrophy`). Never emoji. Two confirmed
  Material exceptions: onboarding `Icons.favorite`/`local_fire_department` and
  «رأيك مسموع» `Icons.favorite`/`favorite_border` — do not extend.
  Adhkar second family: `icon_monks` only through
  `lib/ui/widgets/design/adhkar_icons.dart` (sole importer, guard test); regular
  weight only via `AdhkarIcons.*`; `duas` = `IconMonks.hands`; no pointing
  finger.
- **Shared widgets** (`lib/ui/widgets/design/`): `khatwa_ui.dart`
  (RowsCard/SettingRow/SetLabel/IconTile/ValuePill/NewBadge),
  `day_night_switch.dart`, `khatwa_group_avatar.dart` (the one group tile:
  picture_url → cover+icon_name → id fallback; every group read carries all
  three), `encourage_heart.dart` (`KhatwaHeart.burst` on every accepted nudge),
  member avatar rules (`KhatwaAvatar` circles; roster/requests/reports carry
  name+avatar_url), `member_profile_sheet.dart` (one member card; reads
  `member_profile_summary` once; `MemberProfileExtras` carries day facts incl.
  `finishedAtText`; no local copies; app-wide leaderboard card separate).
  `KhatwaAvatar` uses `Align(widthFactor: 1)` so stretch parents never ovalize.
  Theme uses `InkRipple.splashFactory` (never InkSparkle shader; black-square
  bug). Never per-frame `Opacity` on animations; fade color alpha.
- **Dialogs/overlays:** one dialog surface `KhatwaDialogCard` via
  `showKhatwaDialog` (theme card, 26 radius, shadow, compact medallion/title/
  subtitle/content, body capped to remaining height after keyboard and
  scrollable, close overlaid top-end not a dead row). No fixed palette; emerald
  emphasis not ground. `RedeemInviteDialog` is the one invitation modal (first
  run + Settings gift; enter/mine/celebration; the first-run prompt hides the
  own-code link). `RankingHelpDialog` explains
  boards. `showKhatwaConfirm` for confirmations; `KhatwaCelebration` is the one
  special-moment card (`confetti` true/false; no Opacity/BackdropFilter/
  ClipRRect; single controller; first frame correct; pixel test
  `fx_frames_test.dart`; single-implementation guard test). `KhatwaToast` top
  toast. **All dialogs/popups/celebrations/sheets/cards must size to content
  with balanced compact padding — no dead empty space/oversized boxes, no
  clipped content, light/dark, large fonts; buttons use minHeight + maxLines 2;
  no nested `KhatwaDialogBody`.** Dim on route barrier (barrierColor), never
  full-screen box inside page; light/dark dims 0x5905140F/0x9905140F. No
  `BackdropFilter` anywhere except small mushaf chrome (sigma 18, no drop
  shadows); large reader overlays and the recitation card use flat tinted
  surfaces; no blur barriers. OTA surfaces
  (`patch_banner.dart`, `update_dialog.dart`, `whats_new_dialog.dart`) restyle
  freely, never logic. See `docs/adhkar-screen.md` → dialog sizing.
- **Badge explanation:** every badge shown anywhere in the app (Statistics 16-badge grid, profile/member earned grids, celebration) is tappable and opens `BadgeInfoDialog`: artwork, meaning, how-to-earn text, earned/locked state and (when the server provides a target) real progress + remaining. Badge definitions carry `howTo`; no dead badge taps.
- **Verification badges:** three SVG assets under `assets/verification_badges/` rendered via `flutter_svg`; gray/blue are verbatim, gold is flattened to flat `#D9A514` like gray/blue (no gradient/shadow, check stays a transparent cut-out). Gold = app owner (`profiles.is_verified_owner`, server-owned; `verified_owner()` kept for old builds), gray = admin/moderator, blue = verified/tier **plus automatic `khatwa_leader` grant** (all-time points leader; additive, so gold+blue and gray+blue can show together, moved on leader change via `sync_leader_verification_badge()`/`evaluate_leader_badge()`, switchable off/on in the dashboard). `profiles.verification_badge` (`none`/`gray`/`blue`) and `profiles.verification_badge_auto` are protected by trigger; `verified_badges()` returns every effective row per member (rows ordered for old single-value builds); `verification_badge_config` holds the editable tier names/descriptions and `auto_blue_enabled` (default on), read via `get_verification_badge_config()` and edited app-admin-only via `admin_update_verification_badge_config` audited as `verification_badge_config_updated`. `admin_set_verification_badge` stays app-admin-only, refuses gold, audits `verification_badge_set`, and enqueues a `verification_badge` notification (inbox + phone push) when a member's manual badge changes. `VerificationBadge` sits beside member names everywhere (multiple glyphs side by side); tapping opens a compact bottom sheet with a top-corner close X (no bottom button; X has padding/Clip.none so it is never clipped), badge glyph first, title below it, then short Twitter-style meaning read from the live server config on each open (fallback l10n gold «مالك التطبيق ومطوّره», gray «فريق الإدارة», blue «شارة توثيق», never mentioning automatic/manual assignment). Admin users expanded row has gray/blue toggles (owner shows gold, not togglable); the dashboard «شارات التوثيق» section edits all three tiers' name/description and the automatic-blue switch. Achievement badges are separate.
- **Prayer widgets tap:** single tap refreshes the widget immediately and shows the basic system toast «جاري التحديث» after the double-tap window; a second tap within 380ms opens the prayer screen and cancels the pending toast.
- **Prayer share image:** compact 1080×1180 offline PNG with date/Hijri/location (location-pin icon kept) and a compact times panel: time on the left, prayer name flush right, no prayer glyph discs; smaller unified QR badge at the bottom; still image-only and verified complete before sharing.
- **Overlays/effects:** `blurEffectsProvider` (default on) gates toast shadow/
  spring via Appearance → «تقليل التأثيرات»; no blur. Reduce-motion via
  `MediaQuery.disableAnimations` honored by celebrations/adhkar/cards.
  Impeller escape hatch removed; generated `MainActivity` still reads inert
  `display_fix.marker` — never change generated host or re-add writer.
- **Router** (`docs/onboarding-and-login.md`): `appRouter` keepAlive redirect
  before build: signed in → `/`; signed out unseen slides → `/onboarding`; else
  `/login`. Never navigate to entry screens from screens; never rebuild router
  on auth event. Deep links are values (`openTodayProvider` consumed by shell),
  not routes/redirects; no second AppShell.
- **Tabs:** one swipeable `PageView` in `lib/ui/widgets/tab_pager.dart`
  (`KhatwaTabPager` + `KhatwaTabController`): keep-alive, `goTo()` animates
  (`kTabArrival` 340ms), pager gates on `ModalRoute.isCurrent` (never boolean
  flag), overlays add `KhatwaOverlays.blockingVisible`, bar follows finger via
  `fingerPage`, only real drags (`ScrollStartNotification.dragDetails`,
  `depth==0`), shell-driven moves not echoed (`shellDriving`), horizontal
  scrollers wrapped in `KhatwaHorizontalSwipeGuard`; RTL ambient (never pinned/
  reverse); `test/ui/tab_pager_test.dart`. Bottom bar labels: tab «مجموعات» vs
  Today section «مجموعاتي».
- **Settings:** invitation is gold gift action in header (checkmark forever
  after redeemed; tap says already redeemed); share app uses same
  `AppConstants.referralShareAr`. Day/night persisted `theme_mode_controller`,
  one `khatwaThemeNotifier`; cross-fade via `ThemeTransition` frozen frame.
- **Permissions:** first-run prompts explain notification then exact alarms
  before OS dialog; `PermissionPromptStore`; never prompt silently in
  `firebase_bootstrap`; settings/reminders only report. «توفير الطاقة» card
  hides when Android reports battery exemption (read on open/resume).
- **One-group UI (2026-12-28, device-test round):** Today's wird card has
  **no** group-selector pill; it is shorter with a resized arc and shows the
  surah name in gold beside the count (e.g. «البقرة · 70 صفحات»). Groups tab
  restores the original title row with the plus (create) and hash (join by
  code) icons, the search bar directly under the title with a compact gap to
  the first section (same with or without a group), then «مجموعتي» (name/
  members/wird progress, absent with no heading when groupless), then
  «مجموعات يمكنك الانضمام إليها», then a polished green bottom card with a
  centered group icon and the clear line «إن كنت تبحث عن مجموعة ولم تجدها،
  اضغط على الرمز وأدخل الكود، أو أنشئ مجموعة.» above two side-by-side buttons
  for «إنشاء مجموعة خاصة» and «الانضمام برمز». The group card progress
  percentage is always labelled «14% من الختمة» (and the statistics group row
  is labelled the same; existing group-screen/admin labels stay).
  Confirmation modal buttons match the Edit Name dialog buttons
  (soft `TextButton` cancel, emerald `ElevatedButton` confirm, radius 16,
  minHeight 48, 15/w700, maxLines 2); «حسناً» in the refusal matches the same
  button shape. Joining/creating while in a group shows
  `showLeaveCurrentGroupConfirm` (concise centred popup: auto-leave line +
  «صفحاتك ونقاطك وسلسلتك سوف تبقى معك.» + تأكيد/إلغاء); ahead-of-group refusal
  shows the distinct danger `showAheadBlockedDialog` with reason and one
  «حسناً» button. About has six feature cards (original four + adhkar + prayer
  times) in the same tile design. `AdhkarTodayCard` vertical padding is 12
  top/bottom (18 for in-progress bottom) while the 18 sides are unchanged.
- **Today/Adhkar/stat cards:** emerald `AdhkarTodayCard` replaces week strip.
  `wird_actions.dart` owns `WirdCardState`/`WirdActionBlock` for Today and group
  الورد; server day total only; side-by-side pending-bid row measured with
  `TextScaler` (stack when narrow/large font; never shrink/hide). Stat cards
  minHeight floor + `IntrinsicHeight`/stretch, grow never clip.
- **Overflow/name/RTL:** nothing overflows ever (dialog body `KhatwaDialogBody`;
  button height minimum; labels maxLines 2). Isolate user/group names in Arabic
  messages with U+2068…U+2069 in ARB/`fill()`; never isolate numbers; verbatim
  admin message unisolated. **12-hour clock** via `clockLabel`; stored/sent/
  scheduled stay `HH:mm`; finish times only via `finishedAtText`
  (`raw_clock_guard_test.dart`). Tone: clear MSA for UI labels/buttons/settings
  (negation «لا يمكنك…»), warm Levantine allowed for notifications/
  congratulations/nudges. Strings in `lib/l10n/*.arb` Arabic-first.
- **Ranking screen:** header «؟» explains boards; periodic metric reads «نشاط
  اليوم»; podium names via `KhatwaFitName` (min 10px, up to 2 lines, ellipsis
  last resort); the only gold «أنت» badge is inside the in-flow «ترتيبك» card
  (never on the podium or under the chips); ties at 1st/2nd/3rd use avatars-only
  steps with balanced avatar heights and the same tied sheet, and **any tie of
  two or more** (including exactly two) opens that sheet on tapping the tied
  step/avatars; Ranking V2 podium
  for any non-empty board,
  unit word+icon, finite rise + few subtle twinkling stars (reduce-motion
  static); flat period pill; my-rank card in-flow emerald radius 18 avatar 44
  no progress bar; chips guarded horizontal scroller; ranking defaults to all-time (first in the period switch: all-time, monthly, weekly).
- **Image/share rules:** uploads go device → ImageKit via `imagekit-auth`; private
  key never in app/repo; render remote images through `KhatwaImage`/
  `KhatwaAvatar` (1y disk cache), never bare `Image.network`. Every picture
  framed via `image_cropper.dart` (`showImageCropper`: drag/pinch/rotate/guide,
  real high-res crop from `CropGeometry.sourceRect`), never raw upload +
  `BoxFit.cover`. Shared exports wait for painted frame, verify exact size and
  complete PNG `IEND`, retry smaller; mushaf page boundary captured not screen;
  fail with one sentence. **Shared image exceptions:** the mushaf page share is
  the full clean page alone (no footer, margin or QR); every other shared image
  (adhkar card, ayah card, prayer times, khatmah certificate) carries the
  unified Khatwa QR badge (`lib/core/share/share_qr_badge.dart` + pure-Dart
  `qr_code.dart`, version 3-H, 29×29 blocks, `https://7sn-17.github.io`):
  classic square blocks with a vertical emerald gradient, solid rounded
  finders, no border, wave or app name, two-module quiet zone and compact 7×7
  centre clearing holding a large app icon (96% of the clearing); light
  palette white ground + black finders with the dark-mode emerald fading into
  deep emerald, dark palette deep pine ground + pale finders and vivid
  emerald-to-mint blocks (`ShareQrPalette.of`; light cards use light, dark
  cards use dark). Adhkar share puts the category title big and
  bold centred at the top with the repetition count beneath it, and the QR at
  the bottom-right; prayer share drops the prayer glyph discs, uses a compact
  panel with prayer names flush right and the location pin kept. Every share
  payload is image-only (no caption/subject/text). The QR encoder has zero
  imports/dependencies; adding it is OTA-safe.
- **Invitation copy:** `AppConstants.referralShareAr` is the owner's exact
  message (one constant for «مشاركة التطبيق» and «دعوة الأصدقاء»): the emerald
  title line, the short app intro, ` *أهم المزايا:*` with the five bullets,
  `استخدم كود الدعوة الخاص بي: *<code>*`, and
  `🌐 *زُر موقعنا لتحميل التطبيق:*` + `https://7sn-17.github.io` (never an APK
  link, no extra «انضم إليّ» line); `AppConstants.shareInviteAr` is the group
  invitation with group name/code and the same website link.
  `AppConstants.websiteUrl` is the one website constant.

## Cloud resources
- Supabase project `khatwa`, ref `nauuumdjpdqnqgcdtwkb`, `eu-central-1`;
  `pg_cron` + `pg_net` enabled; URL/keys in `.env`.
- Backups: `tool/backup_db.sh` (weekly `pg_dump` public, keep 4, off-repo);
  `tool/restore_check.sh` (scratch restore + core counts) — verify once per PRD
  §18.13.
- Firebase `khatwa-quran`; Android app `com.hasan.khatwa`;
  `lib/firebase_options.dart` reads SDK values from `.env`; native
  `google-services.json` gitignored from `GOOGLE_SERVICES_JSON` secret.
- GitHub `https://github.com/7sn-17/khatwa` (public), app id `com.hasan.khatwa`.
- ImageKit `https://ik.imagekit.io/HASAN` (uploads signed by `imagekit-auth`;
  keys in service-role-only `public.app_secrets` or function secrets).

## Hard product constraints (condensed; details in docs)
- **Codes:** 4 uppercase chars (invite and personal referral; alphabet excludes
  O/0/I/1/L); server CHECK/generator is authority; client normalizes typed
  input via `CodeTextInputFormatter`; server normalizes too. Never let client
  decide shape.
- **Referrals** (`docs/referrals.md`): `referrals` keyed by `invitee_id`;
  self-referral refused by RPC+CHECK; +5/+5 `points_ledger` source recomputed
  from table (idempotent); `profiles.has_redeemed_invite` monotonic second
  witness, server-written, read via `my_referral_stats()`; invitations board
  counts confirmed referrals only (invitee completes **first wird**, stamped
  on completions trigger); one `RedeemInviteDialog`; one
  `AppConstants.referralShareAr` message; first-run invite after permission
  prompts, skip final.
- **Free tier:** cache aggressively, no polling, batch jobs, no `SELECT *`,
  paginate, precomputed leaderboards. Usage alerts 70%/90% one/metric/day with
  metric+size, log keeps 7 days (`notification_retention_days()`), pruned
  bounded. No heavy binaries through Supabase. Bounded scrollable data + prune
  (group log trigger-recorded, paged RPC, nightly bounded delete, not Realtime).
- **App-admin dashboard:** `admin_stats` one row maintained by triggers
  (profiles/groups/khatmahs) + nightly `refresh_admin_stats()`; `groups.
  member_count` cached; `recompute_day_points` writes changed rows only;
  `leaderboard_days` precomputed. Every admin RPC starts `forbidden` guard;
  tables revoked from clients. Ban = phone+IP (`admin_ban_phone_ip`; IP captured
  at device registration, never shown). Only in-app admin queue = member-limit
  requests; reports never leave group.
- **Notifications:** `notification_prefs` row per changed switch; missing = ON;
  `notification_pref_kind(type)` single kind→switch mapping (null = always
  delivered); `notification_allowed` asked before row write (single enqueue and
  bulk predicates); warnings/announcements/join/leave/kick/ban/app-admin
  decisions have no switch; helpers not client-executable. **Group notification
  push rules (2026-12-31):** by current group size — ≤10 members: every
  finisher/bidder is pushed; 11–15: first 5 finishers/first 5 bidders; ≥16
  (to ceiling): first finisher/first bidder only; everyone else still gets an
  inbox row (`push_enabled=false`). First-bid rank is each person's first bid
  that day; increases keep that rank (delta only), decrease/cancel silent.
  Undo removes unsent finish rows and sent rows stay deduped. **Daily winner and
  weekly-summary notifications are removed** (no rows generated; hidden from
  inbox/unread; settings copy cleaned). Instead weekly/monthly top-three points
  are one in-app popup (`season_announcement`) on first entry after period end,
  combined with month first when both end together, idempotent per period/user,
  kept in inbox, using the existing ranking podium/tie sheet; «عرض التصنيف»
  switches to the live all-time points ranking. Announcement copy uses the
  standard Gregorian Arabic months (يناير…ديسمبر) with year and week dates
  (`أوائل شهر ديسمبر 2026`, week range) and never «الشهر المنتهي» or Levantine
  month names; penalty notification dates also use those month names.
  **Deduction notices:** title exactly «تم خصم من نقاطك», body
  «تم خصم <مقدار بالعربية> بسبب <السبب>» (no review sentence), one notice per
  negative `member_adjustments` row, and partial report deductions emit only
  the `points_deduction_admin` notice (no duplicate legacy penalty row).
  **Encouragement limit:** ≤10
  members unlimited received per recipient/day; >10 members first five senders
  delivered, later refused with `recipient_daily_limit`. Retention is **7 days**
  (`notification_retention_days()`), bounded batches. Achievements personal once
  per member/milestone. Every queued notification pokes sender once per
  transaction via statement-level `notify_after_insert`; poke failure never
  rolls back. Device reminders: three Damascus times per group local
  (`ReminderService`, `flutter_local_notifications`+`timezone`); server sends
  no afternoon/evening reminder (06:00 assignment stays); device-wide 22:00
  warning once per device (`kDeviceEveningKey`/`planDeviceEvening`),
  streak-aware from the per-group snapshot when today's wird is unfinished;
  server `streak_broken`/`group_broken` ride the `streak` switch beside
  `group_frozen`/`achievement`; reminder text off l10n pipeline like
  `AppConstants.shareTextAr`.
- **Group size:** default 10, ceiling 300. Self-service 2–10 (`update_group`);
  above 10 via app-admin `member_limit_request` with written reason
  (`admin_member_limit_requests`/`review_member_limit_request`), exact grant may
  differ + one short note, moves `groups.max_members`; every cap read uses that
  column; never client-raised; never literal 10 in cap checks. Decision queues
  one notification per group admin only both ways; rejection requires reason
  read verbatim; members never told.
- **Suggestions** (`docs/suggestions-board.md`): public rows have no
  sender/date/name/photo; author stored server-side, returned only by
  `admin_list_suggestions` (forbidden guard; tables revoked). Admin row = public
  shape + author + `liked_by_me` + honors `p_sort`. Like written as intended
  state (`set_suggestion_like`, idempotent; `toggle_suggestion_like` kept for
  old builds); likes know member. Admin reply public appears in both lists;
  `created_at`/`completed_at` ordering only never displayed. Ten/day cap keyed
  `md5(member||Damascus day)` pruned on create; admin actions appended to
  `app_admin_actions`; panel/tools built only for app admin.
- **Admin totals adjustment** (`docs/reports-penalties.md`): `admin_adjust_user_totals` (app admin only, global, reason + audit) adjusts lifetime pages/points up or down; page reductions delete newest credited pages and recompute (optional automatic points or preserve/explicit points), additions/points-only changes are durable `member_adjustments` rows folded into totals/rankings/balance/sources; reset clears them.
- **Reports** (`docs/reports-penalties.md`): **application-administration
  only** (owner, 2026-12-28). `report_member` and `report_user_global` notify
  every `profiles.is_app_admin` via `notifications_log` type `report_received`
  (push-enabled inbox+phone notice; tapping the phone notice opens the reports
  desk); group admins have no report queue/surface and receive no report
  notices.
  App-admin RPCs `admin_report_list` / `admin_report_resolve` /
  `admin_report_delete` (audited `report_deleted`, unlinks `penalties.report_id`,
  removes that report's `report_received` rows) serve group + global reports.
  Report form asks only reason + details (classification dropdown removed;
  server keeps the compatible `'other'` bucket and still accepts old clients'
  five categories); form copy names «إدارة التطبيق». Penalty designer offers
  varied sanctions; `pages_reset` calls `admin_reset_user_pages`,
  `points_deduction` with `params.amount` deducts durably via
  `admin_adjust_user_totals` (legacy empty params resets), `streak_reset`
  zeroes `streaks`/`user_progress`/`group_members`, and penalty notices carry
  type/amount/preset/ends_at. `member_profile_summary` returns `member_group`
  only to app admins (the profile Group row is app-admin only, never the
  member's own profile); `admin_users_list` orders by auth account creation
  (join date, never last sign-in). `profiles.
  is_app_admin` console-only (grant excludes, BEFORE UPDATE trigger refuses
  non-privileged); every app-admin RPC forbidden guard + append
  `app_admin_actions` (insert-only). Account deletion two steps: RPC removes
  data (leaves groups like `leave_group`, no ownerless group) then
  `delete-account` Edge Function removes auth user; RPC refuses self/other app
  admin. Group admin writes: `warn_member` one member, `send_group_announcement`
  all current members max 2/Damascus day/group; bodies required/sanitized
  server-side; insert-only; no extra job/poll/Realtime. Warnings queue
  `app_warning`; broadcasts queue `app_announcement` (sent in-app) or
  `app_broadcast_push` (pending push) — both rendered + inbox fallback by
  `send-notifications` v30. Create Group privacy has **no default**: the three
  choices (public / private by invite code / private by approval) start
  unselected and one is mandatory before creating.
- **Sanctions:** server preset only (`mute` 24h/7d, `group_ban` 7d/30d,
  `app_ban`/`suspend` 7d/30d) via `sanction_preset_interval`; client `p_ends_at`
  refused `preset_required`; no automatic escalation; `suspend` enforced by
  `refuse_suspended` BEFORE trigger on member writes (`completions`, `bids`,
  `reports`, `suggestions`, `suggestion_likes`, `referrals`, `groups`,
  `group_members`, `join_requests`, profiles UPDATE; nudges in
  `assert_encourage_on`) stable `account_suspended`; reads untouched; no partial
  writes/points. Expired sanctions stay (`active` + server `expired`); nothing
  prunes. Reads carry `server_now`; countdowns server clock.
- **Honest update errors:** one clean sentence from final cause (no connection/
  timeout/server unavailable); never blame user internet when server errored;
  no tier/mirror/CDN/host/URL/HTTP code user-visible.
- **Sources of truth:** Supabase only (Postgres, Google Auth, Realtime, Edge
  Functions, pg_cron); Firebase only FCM/Analytics/Crashlytics (never Firestore/
  Firebase Auth); Cloudflare never used.
- **Pictures:** device → ImageKit with `imagekit-auth` signature; private key
  never in app/repo; remote images via `KhatwaImage`/`KhatwaAvatar`; frame via
  `image_cropper.dart` before upload.
- **Mushaf download:** page fonts only beside bundled layout pack; phone serves
  forever once landed; missing font downloads silently with current page first;
  foreground service sweep with progress notification; disk-derived resumable
  queue; no Wi-Fi rule/prompt/banner/percentage outside Settings row and
  notification; one honest connection sentence for uncached unreachable page.
- **Push tiers:** see notifications above.
- **Queued notifications:** statement-level trigger once per transaction;
  never per-row; never rely on caller poke.
- **Phone notification channels (2026-12-26):** fresh MAX-importance identities so every push/local alert is heads-up even on existing installs: `khatwa_activity_v2` (sender v27 + Dart `ensureActivityChannel()`; the 1.3.4+35 host adds the deferred manifest default-channel meta-data naming it because an OTA patch cannot change `AndroidManifest.xml`), `wird_reminders_v2`, `prayer_notifications_v2`, `adhkar_reminders_v1`, `return_reminders_v1`; foreground in-app banner stays. Local adhkar reminders: three fixed Damascus times (07:00/17:00/21:30), one persisted «تذكير الأذكار» switch (default on), payload taps open that reading screen; Profile shows `my_adhkar_stats()` morning/evening streaks + completed days. **Return reminder (2026-12-29):** `ReturnReminderService` on `return_reminders_v1` («تذكير بالعودة», system settings only, never in app settings) arms 30 one-shots on every app open/resume from a signed-in state: first after 2 days at 6:00 PM device local time, then every 3 days, cycling the three fixed Arabic texts from the first; every open cancels the old batch and resets rotation; tap opens Today; existing icon/sound/receivers/permissions only, no new prompt. Prayer header share draws today's compact image-only PNG (1080×1180, verified complete) with date/location/five times and the unified QR badge. Mushaf tab `_Pressable` uses `StackFit.passthrough` so page/surah/juz cards fill their press cell. Duas gateway/category screens use clean borderless centred `DuaScreenHeader` (no image/header) and door cards share the `.985` press spring; door cards wrap their decorative circle in `ClipRRect` (`Clip.antiAlias`) inside the card's 22 radius so no square corner edge shows; ranking chips order النقاط، الصفحات، الختمات، السلسلة، الدعوات.
- **Sender deployment:** `send-notifications` `verify_jwt: false` pinned
  `supabase/config.toml`; check `list_edge_functions` after deploy; 401 in
  `net._http_response` = setting; never write `failed` rows (inbox `sent` with
  reason in `error`; zero failed standing state).
- **Group size:** see above.
- **Member-limit decisions:** admins only both ways, rejection reason required.
- **Suggestions/reports/sanctions:** see above.

## Logic that is load-bearing
- **One group per user (2026-12-28, `docs/one-group-system.md`):** a member
  belongs to exactly one active group; pages read, points, streak, completed
  khatmas and the personal pointer (`user_progress.page_pointer`,
  `personal_streak`, `cycle_id`) are the member's own and survive leaving,
  joining, migration and group deletion. Creating/joining while in a group
  leaves the old one atomically (admin → oldest remaining member + notified;
  sole member → group deleted); ahead of every target member/bid is refused
  server-side (`ahead_of_group:USER:GROUP`) with a bidder exception; the
  unique partial index `group_members_one_active_per_user_idx` backs it. Joining
  a group ahead owes the full backlog from the pointer (no cap); backlog/late
  pages count in the pages total/ranking and earn **1 point per two completed
  backlog pages per day** (odd leftover waits for the same day; due points stay
  due-only otherwise). The displayed backlog start (`daily_assignments.current_page`, with
  `start_page` mirrored for compatibility) follows the reader's current page
  **both ways** (turning backward moves it back; offline older shown_at never
  overwrites newer); the personal pointer (`user_progress.page_pointer` /
  `group_members.personal_page_pointer`) is the furthest legitimately reached
  page and never regresses on sync, migration or group edits (admin reset,
  undo and new-cycle restart are explicit exceptions). The next day's
  assignment starts from the last stopped page (a prior pending/missed/frozen
  row's `current_page`, else `start_page - 1`; a completed day keeps the
  trusted pointer), and a wird reader opens the server's page, never a stale
  saved/account Mushaf position — so a page merely opened can never erase the
  backlog. Every settled page turn
  records live immediately (the opening page still waits 5s) and invalidates
  Today/group surfaces through the event's group id. `page_reads`/
  `page_credits` are cycle-keyed and claimed before page_reads: no double
  credit across a transfer, bid exception or re-read, while `restart_khatmah`
  issues a new cycle so the new khatmah's pages count as new reading (604 + 5
  = 609) and hands out page 1 today when none exists. `migrate_to_one_group()`
  is idempotent and keeps each multi-group user in the last group where they
  finished a wird (else oldest joined), reporting counts; tests
  `one_group_system.sql`, `one_group_migration.sql`, `device_test_fixes.sql`.
- **Group roles:** one owner + any admins; `role` owner/admin/member;
  `is_group_admin` = owner/admin; `is_group_owner` = owner; one owner partial
  unique index; `groups.admin_id` kept equal to owner by triggers; promote/
  demote/handover/delete owner-only; admin removes plain members only; owner
  never removed (handover or leave passes ownership); server refuses rest;
  `stage_d_group_roles.sql` proof.
- **Streaks:** personal breaks on an unprotected missed day; an earned freeze
  protects it automatically at midnight (10-point absence deduction, floor 0).
  Group streak (owner, 2026-12-29) succeeds when at least 70% of expected
  members completed their wird that day (`completed * 100 >= participants * 70`)
  and breaks below that; no individual freeze can rescue or block the group.
  New freeze system (migration `20261229150000_new_freeze_system.sql`): earned
  by actual commitment days (7,14,21,28 then ×1.5: 42,63,95,142,213,320…),
  automatic consumption on absence, lifetime earned kept while cycle
  difficulty resets on complete break; UI is the animated Statistics freeze card
  only (manual Today/Group freeze UI and per-group freeze switch removed;
  profile keeps the available count). Frozen streak shows snowflake instead of
  flame wherever the member's streak is drawn. Freeze earned/used push notices
  ride the «السلسلة» switch.
- **Bids/mazayada** (`docs/mazayada-sessions.md`): bidding is future reading,
  still reads daily. `place_bid` opens next session after own pointer or reshapes
  open one; completed session immutable (next bid = new row; day pays at most
  15 extra Ranking V2); `undo_wird` cancels measured session, returns
  commitment to active, recomputes; one open commitment at a time clamped to
  khatmah end; client stepper offers whole remaining khatmah. Mazayada can be
  read not pledged: reader finishes wird offers «إنهاء الورد»/«مزايدة»; session
  records exact pages shown (`record_mazayada_session`, own idempotency key,
  started_at); «إنهاء مزايدة» ends; only pages above pointer count (never
  twice); shrinks open pledge past read; day sessions summed with NO daily cap
  (every mazayada page pays 1 point; pages also uncapped); first bid announces
  its pages, an increase announces only the added delta, a new session after a
  completed one announces as an addition, decrease/cancel stay silent; one
  provider `mazayadaSessionControllerProvider` shared by reader
  and Today; offline held with key and landed by `pendingMazayada`; «أنهيت
  مزايدتي» confirms whole day (`complete_mazayada`); no second extra mode/board.
  Leaving the reader/app (back, close, pause, kill) closes the open session
  immediately; the last page counts only if its 25s completed; a killed app's
  open session is recovered/closed at next launch (`recoverOpenMazayadaSessions`).
- **«شجّعه»:** once per sender/recipient/Damascus day; ≤10 members unlimited
  received/group/day; >10 members max first five senders/day; recipient muted
  refused; distinct codes `already_nudged_today`, `recipient_daily_limit`,
  `recipient_muted` each one clean sentence; settled state server
  `nudges_today`; `can_nudge` says whether taking encouragement.
- **Ranking V2/V3 — current points, ranking, badges, profile (2026-12-25/26)**
  (`docs/points-economy.md`, `docs/ranking-and-tiers.md`, PRD §10.4/§11). Older
  "10 + 1/page + before-noon + first-three" scale is historical; days from
  2026-12-25 use:
  - **Wird:** 2 points per **due** page up to 20 (cap 40; no completion bonus
    since owner removed it 2026-12-26 evening). Completion still unlocks extra
    and streak points; adhkar still count while unfinished. Backlog/late pages
    count in the pages total (no daily cap) and earn **1 point per two backlog
    pages per day** (odd page waits for the same day); due points use only the
    due portion (or the member's own next pages when ahead). **Extra:**
    1/counted page, **no daily cap**. **Adhkar:** morning 10 (Fajr–noon)/evening 10 (Asr–midnight),
    half 5; sleep 5 once daily; after-prayer 1 per prayer ×5 max; cap 30. **Streak:** unlimited,
    sublinear `ceil(sqrt(streak days))` on wird completion day (never flat
    1/day). **Rewards:** +15 full week (7/7 Friday), +100 completed khatmah.
    **Base without mazayada 65** (wird 40 + adhkar 25) + unlimited mazayada +
    unlimited streak + rewards; counted pages have no daily cap; a completed assignment credits its full
    range for pages, due-only for points; freeze day no daily points; no
    before-noon/first-three bonus.
  - **Integrity (V3 + live reading):** completing/marking the wird and
    completing a bid credit their pages immediately, however the member read;
    `record_reading_page(assignment, page, shown_at)` is called after **25
    continuous seconds** on a page (one cancellable timer per page; leaving
    cancels and returning restarts; the page behind the completion card does
    not count, and «مزايدة» starts the 25s from that press) and claims
    `page_credits` first so a page is never double-counted
    in the cycle; live pages and due-page points move before completion; a live
    page outside the
    assignment range counts as an extra page on the pages board/ranking and is
    not deleted when turning back; undo keeps live pages and drops
    completion-credited pages; finishing still credits the full assignment
    immediately; no 30-second page-display rule (`record_page_display` legacy
    no-op); only valid assignment/bid pages earn points, once per user/day
    across groups; frozen day
    cannot be completed; streak counters live on board whenever day/streak
    recomputed; dhikr counts on item completion (`record_adhkar_item`),
    canonical category totals, fast taps refused, idempotent;
    `ReadingActivitySync` queues adhkar and live pages offline. Past
    30s-blocked completions and missing backlog pages from 2026-12-25 repaired
    by `backfill_completion_pages()` (counts in `ranking_backfill_log`;
    closed-season badges reconciled where correctable). `20261226050000`
    applies the backlog-no-points / extra-30 / streak-sqrt / weekly-15 /
    invite-first-wird rules and repairs launch days; `20261226060000` extends
    `my_adhkar_stats()` to all dhikr categories except du'a; `20261226070000`
    removes the +10 completion bonus and recomputes launch days;
    `20261226080000` adds live reading progress; `20261226130000` adds live
    dwell and extra live pages (client timer updated to 25 seconds by
    `20261231100000`); `20261226120000` keeps ranking
    movement inside the current season.
  - **Seasons/ranking:** fixed Sat–Fri week/calendar month/all-time; five
    classifications النقاط (default), الصفحات, الختمات, السلسلة, الدعوات
    («النشاط الدوري» gone); `get_ranking_board`/`my_ranking_position`/
    `ranking_season_clock`; weekly/monthly movement compares live place with the current
    season's start-day `ranking_places` snapshot (never the previous week or
    month); all-time keeps yesterday's snapshot; late writes refresh snapshots;
    historical all-time snapshots use dated facts;
    ties metric → active days → pages, shared `rank()`; my-rank card in-flow emerald hero
    radius 18 avatar 44 gold «أنت», no progress bar/«ينقصك».
  - **Badges (16, server-side):** repeatable season counters, current
    `khatwa_leader` (transfers), one-time achievements; fixed season closing in
    midnight job; real-history backfill (no invented champions/no retroactive
    weekly bonus); `badge_celebrations` marked shown server-side; one at a time
    with badge artwork, plain dim+glow (never BackdropFilter), reduce-motion.
  - **Profile V2:** real streak/join date general+group; numeric join date
    `12 / 3 / 2026`; no role row general; no sanctions section; no «شجّعه» in
    profile; red report button; shared groups name-only; Sat–Fri labelled week
    strip (check/x/gold clock, no summary); earned-badges-only grid (×N/الآن).
    Statistics: redesigned «مصدر النقاط» with sliding «يومي»/«الكل» selector,
    animated donut + centre total, non-zero rows only (library circular icons,
    coloured values), gold total bar, light/dark and reduce-motion. Daily reads
    `my_points_sources_today`, all-time `my_points_sources`; rows sum exactly
    to total and ranking classification. Rewards appear once and open
    `my_points_reward_details` (achievement khatmah/legacy speed, encouragement
    full week; reason/value/Damascus date; sum equals rewards); deductions show
    explicit `−N` and open `my_points_deduction_details` (absence/freeze/admin
    adjustment; today vs all; sum equals losses). Any negative
    `member_adjustments` insert queues one immediate deduped notice
    (`points_deduction` absence/freeze on streak switch, `points_deduction_admin`
    always), inbox + push, tap opens Statistics → points source on deductions;
    clearing a deduction removes its notice. + compact «انتظام الأذكار» table for all
    dhikr categories except du'a (morning, evening, sleep, after prayer, waking)
    + all 16 badges in three groups with
    locked/progress (`my_badge_stats`). Profile avatar header keeps top
    headroom so ring/glow never clipped.
  - **Invitations:** confirm after invitee completes their **first wird**
    (`referral_qualifies`); +5/+5 link bonus unchanged; existing pending
    referrals re-evaluated.
  - **Freeze:** new commitment-day system (2026-12-29) supersedes the old
    100-point purchase; old `buy_freeze`/`use_freeze` and `freezes` stay for
    compatibility/tests, while the new client uses `user_progress.freeze_*` and
    `my_freeze` new columns. Group streak migration:
    `20261229140000_group_streak_70_percent.sql`; freeze migration:
    `20261229150000_new_freeze_system.sql`.
  - **Migrations:** `20261225010000` points/pages/adhkar/referrals,
    `20261225020000` badges/seasons/ranking, `20261225030000` profile/badge
    reads/celebrations, `20261225040000` daily points source + admin users
    order, `20261226010000` completion-credit V3 + backfill,
    `20261226020000` streak break notifications,
    `20261226030000` `my_adhkar_stats`, `20261226070000` no completion bonus,
    `20261226080000` live reading progress. Tests:
    `ranking_v2.sql`, `ranking_v3_completion_pages.sql`,
    `backlog_pages_and_ranking_movement.sql`, `live_reading_progress.sql`,
    `streak_break_notifications.sql`, `adhkar_profile_stats.sql` + full harness
    (migration `20261226120000` ranking movement inside the season;
    `20261226130000` dwell + extra live pages).
  - **App-admin lists/stats:** «المستخدِمون» newest activity first
    (`coalesce(auth.users.last_sign_in_at, profiles.created_at)`), compact rows
    (avatar/name/email/groups/pages) with four actions expanding under one row
    at a time; search on sorted list. «الإحصائيات» same hierarchy/tokens: hero
    khatmahs, users/groups pair, wide pages card, real `updated_at` footer;
    numbers scale down, labels wrap.
- **Completions** carry idempotency key; offline sync uses real client time but
  server midnight decides day. Admin leaves without successor → oldest member
  becomes admin.
- **Khatmah pointer/start:** `groups.khatmah_start_page` is start;
  `current_group_page` is reached; every pointer seed parks one before start
  (`create_group` defaulted 4th arg `p_start_page`; `join_group_core`) because
  pointer 0 in group starting at 22 re-offers 1–21 as backlog (reported 1→26
  instead of 22→26), except a joiner with existing personal progress keeps it
  and gets the full backlog to the group's wird end. Moving start page re-bases
  same transaction: parked member moves, past reader keeps reading, nobody
  behind forward move; pending rows and `start_pointer` follow, settled never;
  `restart_khatmah` returns start to 1, resets pointers, issues a fresh reading
  cycle and creates today's page-1 assignment when none exists;
  `repair_khatmah_start_pointers()` idempotent one-time fix only lifts pointer
  below khatmah or parks with no completed wird/bid/reset behind it. Prove with
  `supabase/tests/batch_13_*`, `one_group_system.sql`.

## No-Action Register (already built — extend, don't rebuild)
- Backend schema/RLS/RPCs (extend via migration only).
- Notification kind→switch mapping + `notify_after_insert`.
- Points economy (`recompute_day_points`, `points_ledger`).
- OTA pipeline, golden-rule drill, `tool/check_ota_gate.sh`.
- Dual-ABI release and mirror tiers.
- Device-local reminders (`ReminderService`).
- Single Mushaf reader + account reading position.
- Single `SupabaseClient`.
- Shared UI engine: `KhatwaLoadGate`, `KhatwaSkeleton`, `KhatwaEmptyState`,
  `KhatwaDialogCard`, `KhatwaAvatar`/`KhatwaImage`, `KhatwaGroupAvatar`.
- `CodeTextInputFormatter` + server code normalization.
- Free-tier caching/bounding policy.
- `tool/preflight.sh` and `tool/check_ota_gate.sh`.

## Scope boundaries
PRD is back-end behavior; UI/UX design is OpenCode's (implement natively against
`design_reference/`, not an approval gate; keep design specs out of PRD). Not in
MVP (Phases 0–1): bidding, points, freeze, public groups, reporting/banning,
advanced admin, ImageKit, khatmah certificate (later phases). Out of scope: iOS/
Apple login, website/domain, monetization, audio/tafsir/translation in v1.
