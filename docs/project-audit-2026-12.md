# Khatwa — Master Project Audit

> **Historical snapshot at `0cd7300`.** Current `main` is `5f8a1ee`. Several
> findings are superseded — most importantly F1 (`referral_joined`, fixed in
> `fc811b8`) and the suggestions model (`author_id` added in `fc811b8`,
> `admin_reply` added in the same batch; public RPCs still return no author).
> Read this as the audit of the tree as it was, not as the current state.

**Scope:** architectural, functional, engineering, security, database, performance,
UI/UX, documentation and automation audit of the whole repository.

**Type:** AUDIT ONLY. No source, schema, configuration, dependency or behaviour was
changed. The only file written is this report.

**Date:** 2026-12-14
**Auditor:** automated principal-level review (architecture / Flutter / backend /
DB / DevOps / security / QA / docs).

---

## 0. Audit provenance and repository state

| Item | Value | Evidence |
|---|---|---|
| Remote | `https://github.com/7sn-17/khatwa` | `git remote -v` |
| Local branch | `step-isolated` (identical to local `main`) | `git rev-parse main step-isolated` → same SHA |
| Audited commit | `0cd7300` ("test(ci): make the golden-rule gate provable in one script") | `git log -1` |
| Remote `origin/main` | `720e921` — **1 commit ahead of the local checkout** | `git rev-list --count HEAD..origin/main` → 1 |
| Working tree | **clean** (`nothing to commit`) | `git status` |
| The missing commit | adds `AGENT_PROMPT.md` (+ edits `AGENTS.md`, `README*.md`, `tasks.md`) | `git show --stat origin/main` |
| App version | `1.0.4+11` | `pubspec.yaml:4`; matches `updates/update.json` and GitHub release `v1.0.4` |
| Dart source | 221 files under `lib/` | `find lib -name '*.dart' | wc -l` |
| Tests | 50 files under `test/` | `find test -name '*.dart' | wc -l` |
| DB migrations | 93 files; newest `20261214000000_rolling_period_boards.sql` | `ls supabase/migrations` |
| Edge functions | 3 (`delete-account`, `imagekit-auth`, `send-notifications`) | `ls supabase/functions` |

**Local vs remote:** the checkout is one documentation-only commit behind `main`.
Nothing was fetched into the working tree beyond the `git fetch` that updated
`origin/*` refs; **no local change was discarded or overwritten**. The audit is
against `0cd7300`, which is the code state of the running app.

**Environment limitation (declared):** this checkout has **no Flutter SDK, no
Android SDK and no resolvable analyzer** (AGENTS.md → *Environment reality*), so
`flutter analyze`, `flutter test` and `flutter build` **cannot be executed here**.
Findings that depend on those are marked *not locally executable* and were
instead verified by reading source, by the CI runs below, and by SQL/static
inspection.

**Automation actually observed running** (`gh run list`, authenticated as `hassanaljerk`):

| Workflow | Ref | Result |
|---|---|---|
| CI (push, `main`, `0cd7300`) | main | **success** (3m08s) |
| CI (workflow_dispatch, release drill) | main | success (5m24s) |
| CI (workflow_dispatch) | main | **failure** (17m58s, 2026-12-14 08:27) |
| CI (dependabot PR: `flutter_patcher 1.1.4`) | PR | **failure** |
| CI (dependabot PR: `cached_network_image 4.1.1`) | PR | **failure** |
| CI (dependabot PR: `actions/cache 4→6`) | PR | **failure** |
| Lockfile (`main`, `1.0.4+11`) | main | success (50s) |
| Latest GitHub release | `v1.0.4` (2026-12-13) | published |

---

## A. Executive Summary

### Overall condition
Khatwa is a **mature, unusually disciplined single-product repository**. The
core product — group daily wird, streaks, bidding/mazayada, points, five ranking
boards plus an app-wide board, notifications, reminders, public groups, reports,
an admin surface, referrals, the mushaf reader and an OTA/APK update channel —
is **implemented and wired end to end**, with a matching 93-migration backend
and a 44-file SQL test suite. The release pipeline (dual-ABI APK + `flutter_patcher`
OTA host) is real, runs on GitHub Actions, and is protected by a strict,
self-testing golden rule (`ota: true`).

The two structural weaknesses are **communication of truth** and **concentration
of responsibility**: a handful of ~5,000-line screens, a layer boundary that is
documented but not always respected, and documentation/version references that
have drifted out of sync with the shipped code. Nothing found is a blocker to the
app running; several findings are correctness/hygiene issues worth fixing.

### Architectural maturity
**High for a solo/small-team product.** Clean direction of dependency in the
majority of code, a real design-token system, typed domain errors per feature,
a single Supabase client, a bounded-and-cached network posture tailored to the
free tier, and an OTA channel most projects never build. The gaps are in
*enforcement* (nothing stops a UI file importing `data/`), *granularity* (god
screens), and *automated verification of the backend* (SQL tests exist but are
not run by CI).

### Main strengths
1. **Strict-golden-rule release integrity**: a release that cannot be hot-fixed
   is refused, and the rule is proven by a CI drill (`ota_gate_self_test`) that
   runs the *same* script as the release job (`tool/check_ota_gate.sh`).
2. **Free-tier engineering**: no `select('*')`, no client `.limit()` misuse,
   one size-gated Realtime channel, bounded notification load, catalog mirrors
   that never copy binaries into Supabase.
3. **Security posture of the backend**: all 45 tables have RLS; `anon` has no
   table grants; every `SECURITY DEFINER` function pins `search_path`; every
   app-admin RPC opens with the `forbidden` guard; `is_app_admin` and
   `has_redeemed_invite` are unwritable from clients (grant *and* guard trigger).
4. **No tracked secrets**; `.env.example` keys exactly match the keys the code reads.
5. **Zero `TODO`/`FIXME`/`HACK`/`@deprecated` markers in `lib/`** and no empty
   `catch {}` blocks.

### Main weaknesses
1. **Backend invariants are not verified by CI** — 44 SQL test suites exist and
   none is executed automatically (HIGH).
2. **Documentation drift** — README says referral code is "six characters" (it is
   four); AGENTS/PRD claim "exactly two jobs/day" (there are six); PRD still
   specifies removed server reminders, "twice-a-day" nudges, 70-point freeze,
   6-digit codes; `tasks.md` recounts a 1.2.x/1.3.0 history that does not exist
   in the tree (MEDIUM–HIGH).
3. **Three god screens** (`group_screen` 5,609 · `admin_settings_screen` 5,572 ·
   `wird_screen` 4,600 lines) with 26/67/38 `setState` calls and no screen tests
   (MEDIUM, structural).
4. **Layer violations** — 13 files under `lib/ui/` import `data/`, and 7 screens
   call `*RepositoryProvider` directly, bypassing `logic/` (MEDIUM).
5. **A functional notification gap** — `referral_joined` is enqueued and allowed
   by the DB CHECK but has **no render case** in `send-notifications`, so an
   accepted invitation lands as an empty «خطوة» inbox row (HIGH, confirmed).
6. **Token discipline drift** — ~635 raw colour references bypass the design
   tokens; `statistics_screen.dart` ships 13 hardcoded Arabic strings outside
   l10n (MEDIUM).

### Critical risks (ranked)
1. **Referral notification renders empty** — user-visible, confirmed, trivial fix.
2. **SQL verification not wired to CI** — silent regressions possible.
3. **Migration history not authoritative** — applied via MCP `execute_sql`;
   `schema_migrations` stops at a timestamp matching no file; no `config.toml`.
4. **Docs/version contradictions** — public README advertises a stale release and
   a wrong code length.

---

## B. Project Inventory

### B.1 Flutter application

| Subsystem | Location | Purpose | Status |
|---|---|---|---|
| App entry / bootstrap | `lib/main.dart`, `lib/core/bootstrap/app_bootstrap.dart` | dotenv, prefs, Supabase/Firebase init, crash surfaces, 2.6 s min launch | Implemented |
| Router / shell | `lib/core/router/app_router.dart`, `lib/ui/widgets/tab_pager.dart` | one `GoRouter`, redirect gate, 4-tab swipeable shell | Implemented |
| Data layer | `lib/data/{models,repositories,services,supabase}` | models (freezed/json), repositories, one `SupabaseClient` | Implemented |
| Logic layer | `lib/logic/{providers,services}` | Riverpod providers/controllers + domain services | Implemented |
| UI layer | `lib/ui/{screens,widgets,models}` | 29 screens, 38 widgets, presentation models + mappers | Implemented |
| Design system | `lib/core/theme/{design_tokens,app_theme}.dart` | `KhatwaTokens` light/dark, radii/space/motion/text, `KhatwaColors` | Implemented |
| Mushaf feature | `lib/features/mushaf/` | 604-page PNG download + one reader + share-image | Implemented |
| Updates feature | `lib/features/updates/` | GitHub APK updater + `flutter_patcher` OTA behind `PatchEngine` | Implemented |
| Localization | `lib/l10n/*.arb` | Arabic-first ARB, `flutter generate: true` | Implemented |
| Firebase/FCM | `lib/logic/services/` | FID registration, push channel, analytics/crashlytics | Implemented |

### B.2 Backend (Supabase)

| Subsystem | Location | Notes |
|---|---|---|
| Schema + RLS + RPC + jobs | `supabase/migrations/` (93 files) | 45 tables, all RLS-enabled |
| Edge functions | `supabase/functions/` | `delete-account`, `imagekit-auth`, `send-notifications` |
| SQL test suites | `supabase/tests/` (44 files) | **not wired to CI** |
| Backend reference | `supabase/README.md` (98 KB) | schema/RPC/job catalogue |

### B.3 Delivery & tooling

| Subsystem | Location | Notes |
|---|---|---|
| CI/release | `.github/workflows/ci.yml` (858 lines) | `verify` → `detect` → `release`; `ota_gate_self_test` drill |
| OTA patch | `.github/workflows/patch.yml` | `workflow_dispatch`, publishes `.fptc` + `patch.json` |
| Lockfile | `.github/workflows/lockfile.yml` | resolves/commits `pubspec.lock` on `pubspec.yaml` change |
| Scripts | `tool/` (8 files) | bootstrap, preflight, OTA gate, backup/restore, android patch, brand/lucide generators |
| Mirrors | `updates/{update,patch}.json` | committed CDN copies; Supabase `app_catalogs` rows |
| Assets | `assets/{fonts,illustrations,icon,images}` | IBM Plex Arabic, Lucide, monoline SVG empties |

### B.4 Documentation

`AGENTS.md` (71 KB), `tasks.md` (184 KB), `PRD.md` (75 KB), `README.md`/`README.ar.md`,
`CONTRIBUTING.md`, `SECURITY.md`, `supabase/README.md` (98 KB), and **25 files under
`docs/`** (design/pass notes, per-phase specs, OTA/setup/releasing). Full doc-vs-code
review is in §J and §K.

---

## C. Feature Implementation Matrix

Status legend: **A** fully implemented & verified · **B** implemented, needs
improvement · **C** partially implemented · **D** documented/planned only ·
**E** broken · **F** deprecated/unused · **G** not verifiable here.

| Feature | Status | Implemented where | Backend | Tests | Incomplete / evidence |
|---|---|---|---|---|---|
| Google sign-in / session / onboarding gate | A | `router/app_router.dart`, `logic/providers/auth_provider.dart`, `ui/screens/login`, `onboarding` | Supabase Auth | `startup_error_screen_test` | Router redirect untested (see §E) |
| Groups: create/join/code/looks/limit | A | `ui/screens/{create_group,groups,group}`, `data/repositories/group_repository.dart` | `groups`, `join_group_by_code` | `group_controller_test`, SQL suites | — |
| Daily wird assignment + finish (offline queue) | A | `ui/screens/wird`, `logic/providers/wird_provider.dart`, `logic/services/pending_completions_store.dart` | `distribute_daily_wird`, `complete_wird` | `wird_controller_test`, `phase_1_core_mvp.sql` | — |
| Personal + group streaks | A | providers + `group_day_results` | streak triggers, midnight job | `phase_1_core_mvp.sql` | — |
| Freeze (personal) | A | freeze UI + `freeze_price()` | `freezes`, `points_economy.sql` | `points_economy.sql` | Shipped one intermediate migration where purchase was refused (§I) |
| Bidding (pledge, edit, cancel) | A | `place_bid`/`undo_wird`, wird screen | `bids` | `phase_4`, `batch_*` SQL | — |
| Mazayada (extra reading sessions) | A | `mazayadaSessionControllerProvider`, reader | `record_mazayada_session`, `complete_mazayada` | `mazayada_sessions.sql` (21 checks) | — |
| Points economy | A | server-recomputed | `recompute_day_points`, `points_ledger` | `points_economy.sql` | Rules churned across 3 same-day migrations (§I) |
| Ranking: 5 boards + app-wide | A | `ui/screens/ranking`, `globalLeaderboardProvider` | `group_leaderboard`, `leaderboard_days`, `global_totals` | `stage_d3_tiers_ranking.sql` | `tasks.md:554` still claims it "stays empty" (stale) |
| Notifications: FCM push + inbox + prefs | B | `send-notifications`, `notification_provider.dart`, inbox screen | `notifications_log`, `notification_prefs` | `stage_c_*` SQL | **`referral_joined` render case missing** (§F) — fixed on `main` in `fc811b8` |
| Reminders (device-local) | A | `logic/services/reminder_service.dart`, `reminders_screen.dart` | none (by design) | manual | PRD/§12 still describes server reminders |
| Khatmah archive + certificate | A | khatmah screen, `certificate_sheet` | `khatmahs`, `khatmah_members` | `phase_6*.sql` | — |
| Public groups / discover | A | groups screen | `public_groups_list`, `public_groups` suite | yes | — |
| Reports & bans (group-scoped) | A | admin settings | `report_member`, `review_report`, `blocked_*` | `phase_5` SQL | — |
| Join approval | A | groups/admin screens | `join_requests` | `phase_5b` SQL | — |
| Group admin settings (warn/announce/roles/delete/hand-over) | A | `admin_settings_screen` | `warn_member`, `send_group_announcement`, `group_roles` | `stage_d_*` SQL | `tasks.md:715` vs `:149` contradiction |
| App-admin dashboard | A | `ui/screens/app_admin` | `admin_*` RPCs, `app_admin_actions` | `stage_d2`, `stage_d_app_admin_security.sql` | — |
| Suggestions board («رأيك مسموع») | A | `ui/screens/suggestions` | `suggestions*` | `batch_7_suggestions.sql` (29) | Model changed on `main`: `author_id` (admin-only) + `admin_reply` added in `fc811b8` |
| Referrals / invite | B | `redeem_invite_dialog.dart`, referral provider | `referrals`, `enter_referral_code`, `has_redeemed_invite` | `referrals.sql`, `stage_e_invite_redeem.sql` | Invite notification renders empty (§F) |
| Mushaf reader (604 PNGs) | A | `lib/features/mushaf/` | app download; no server data | 6 tests | One route path bypasses `openMushafReader` (§D) |
| Reading position (account-wide) | A | `reading_position_repository.dart` | `reading_positions` | `reading_position.sql`, test | — |
| OTA patches (`flutter_patcher`) | A | `lib/features/updates/`, `patch.yml` | catalogs in `app_catalogs` | 11 update tests | — |
| APK updater (dual-ABI) | A | `lib/features/updates/` | GitHub Releases + mirrors | tests | — |
| Theme day/night + effects | B | `app_theme.dart`, `theme_transition.dart`, `effects_controller.dart` | prefs | — | Global mutable `khatwaThemeNotifier` (§D) |
| Display-fix marker (Impeller off) | A | `display_fix_marker.dart`, `patch_android_release.py` | marker file | `display_fix_row_test` | — |
| Image pick/crop/upload (ImageKit) | A | `image_cropper.dart`, `imagekit-auth` | `app_secrets` | `crop_geometry_test` | No dedicated doc (§K) |
| i18n / ARB | B | `lib/l10n/*.arb` | — | — | `app_en.arb` still holds Arabic; 56 stray literals in `lib/` (§H) |
| Feature flags (hidden future screens) | F | `lib/core/config/feature_flags.dart` | — | — | **Unreferenced anywhere** — dead mechanism (§D) |

---

## D. Architecture Assessment

### Existing architecture (accurate description)
Strict intended layering **ui → logic → data**, with `lib/core` for
config/theme/router and two self-contained features (`mushaf`, `updates`).
Models are freezed + json_serializable (snake_case via `build.yaml`); providers
are `@riverpod` (107 annotations: 44 `keepAlive`, 63 auto-dispose); the router is
one `@Riverpod(keepAlive: true) GoRouter` whose `redirect` runs before any route
builds. State flows through a `ProviderScope` in `main.dart` with three lazy
overrides.

### Strengths
- **Correct dependency direction in the bulk of the code**: 0 relative imports,
  0 `package:flutter/material.dart`, `supabase_flutter` confined to `data/` except
  one file.
- **Typed, per-feature error mapping**: repositories translate `PostgrestException`
  /`TimeoutException`/`SocketException` into domain errors (`GroupException`,
  `PointsException`, `SuggestionException`, `WirdException`, …) —
  e.g. `group_repository.dart:554–568`.
- **One Supabase client** (`data/supabase/supabase_service.dart:36`), one image
  cache (`core/media/image_cache.dart:17`), one group-avatar rule.
- **Deliberate global singletons** where they earn it (`khatwaThemeNotifier` so the
  reader and Profile share one theme path; `KhatwaOverlays.blockingVisible` as the
  pager's gesture gate).

### Weaknesses (evidence)
1. **Layer boundary not enforced.** 13 files under `lib/ui/` import `package:khatwa/data/…`
   (e.g. `ui/models/ui_mappers.dart:13–24`, `ui/screens/suggestions/*`,
   `ui/screens/ranking/ranking_screen.dart:5`); and 7 screens call
   `ref.read(<repo>Provider)` directly and orchestrate writes/invalidations
   (e.g. `admin_settings_screen.dart`, `wird_screen.dart`, `notifications_screen.dart`).
   `lib/logic/providers/auth_provider.dart:3` re-exports Supabase `AuthState`/`User`/`Session`.
   Nothing in `analysis_options.yaml` or a test prevents this — the rule is
   documentation-only.
2. **God screens.** `group_screen.dart` (5,609), `admin_settings_screen.dart` (5,572),
   `wird_screen.dart` (4,600) are single `ConsumerStatefulWidget`s mixing layout,
   business rules, copy and error tables; 26/67/38 `setState` calls respectively.
   A single `setState` rebuilds thousands of widgets, and none is unit-testable.
3. **Duplication of small logic.** Two implementations of `showKhatwaSheet`/
   `showKhatwaConfirm` (`widgets/navigation_and_feedback.dart` vs the **dead**
   `widgets/design/sheets.dart`); byte-identical `_firstString/_firstInt/_firstBool`
   in both update manifests; `_joinError` duplicated in `groups_screen.dart` and
   `wird_screen.dart`; five separate `GroupError → sentence` switches.
4. **Global mutable state outside Riverpod**: `khatwaThemeNotifier`
   (`app_theme.dart:97`, written from both `app.dart` and the reader),
   `_themeSeeded` (`app.dart:148`), `KhatwaOverlays.blockingVisible`,
   `KhatwaImageCache.instance`, `rootNavigatorKey`.
5. **Dead code retained**: `ui/widgets/design/sheets.dart`, `day_night_switch.dart`,
   `nav_icons.dart`, `data/models/group_member.dart`, and the whole
   `core/config/feature_flags.dart` mechanism (itself referenced by AGENTS.md as
   the intended pattern for hidden features).
6. **Broad catch clauses.** 134 `on Object {` clauses exist in `lib/` (top:
   `admin_settings_screen.dart` 15, `wird_screen.dart` 10, `group_screen.dart` 10,
   `reminder_service.dart` 10). Many are deliberate offline fallbacks with
   comments, but catching `Object` (not `Exception`) also swallows programming
   `Error`s, and only one path reports a failure to Crashlytics
   (`notification_provider.dart:87`).
7. **`typedef Invalidate = dynamic;`** (`logic/providers/invalidation.dart:14`)
   disables compile-time checking on every mutation's invalidation call.

### Justified improvements
- Add an **architecture test** (or a lint) that fails when `lib/ui/**` imports
  `data/**` or `supabase_flutter`; allow-list the sanctioned mapper file.
- Split the three god screens along their existing private sub-widgets (the code
  already contains the seams) — no behaviour change.
- Delete the dead files/widgets and either wire `FeatureFlags` into the screens
  it was meant to gate or remove it.

---

## E. Automation and Testing Assessment

### What exists and works
- **CI** (`.github/workflows/ci.yml`): `verify` (format → pub get → build_runner →
  analyze → test on `ubuntu-24.04`), `detect` (skip an already-released versionCode),
  `release` (dual-ABI build, sign+verify, `update.json`, OTA health check, publish,
  mirror). Latest `main` push: **green**.
- **OTA gate self-test** (`ota_gate_self_test`, `-f drill_ota_gate=true`): proves
  `tool/check_ota_gate.sh` refuses a non-OTA catalog and accepts a patchable one.
- **Lockfile workflow**: resolves and commits `pubspec.lock` (keeps OTA patching
  possible against `PATCH_NATIVE_CHANGE`).
- **Patch workflow**: publishes signed `.fptc` + merged `patch.json`.
- **Local preflight** (`tool/preflight.sh`): format + parse + 80-col, exit-code
  based — usable without a Flutter SDK.
- **Flutter tests**: 50 files covering time/clock, mushaf, updates, several logic
  controllers, and 16 UI/widget contracts (including `raw_clock_guard_test` and
  `tab_pager_test`, which guard documented invariants).

### Gaps
| Gap | Severity | Evidence |
|---|---|---|
| **44 SQL test suites never run in CI** | HIGH | `.github/workflows/ci.yml` has no `psql`/`supabase`/`.sql` step; `supabase/README.md:28-29` says they run manually via MCP/psql |
| No `data/repositories` tests | MEDIUM | no `test/data/**`; 25+ repositories exercised only indirectly |
| Router/redirect untested | MEDIUM | `lib/core/router/app_router.dart` has no test, though the auth gate is load-bearing |
| No screen/integration tests | MEDIUM | 29 screens; only extracted widgets are tested; the 4 giant screens have none |
| No coverage reporting | LOW | no coverage artifact/lint threshold |
| Dependabot PRs failing CI | MEDIUM | 3 open bump PRs (`flutter_patcher 1.1.4`, `cached_network_image 4.1.1`, `actions/cache 6`) all red |
| Generated `.g.dart`/`.freezed.dart` gitignored | LOW (by design) | freshness cannot be checked in this checkout; CI runs build_runner |

### Recommendation
Wire the SQL suites into CI against an ephemeral Postgres (or `supabase db start`)
**before** touching the schema further. This is the single highest-value automation
gap, because the backend holds every invariant the app trusts.

---

## F. Security Assessment

### Verified controls (no action)
- **RLS everywhere**: all 45 `create table public.*` have `enable row level security`.
- **`anon` has no table grants** except `select on app_catalogs` (intentional).
- **No `FOR ALL` policy, no write `USING(true)`**; the only `USING(true)` is the
  read-only public catalog (`app_catalogs.sql:29-33`).
- **Every `SECURITY DEFINER` function pins `search_path`**; the four
  `SECURITY INVOKER` triggers are deliberate caller-role guards.
- **App-admin flag is unwritable from clients**: column-scoped grants + a
  `BEFORE UPDATE OF is_app_admin` trigger (`protect_app_admin_flag`).
  `has_redeemed_invite` is protected identically and monotonic.
- **`app_admin_actions` is insert-only**, revoked from clients, with an
  `BEFORE UPDATE OR DELETE` guard.
- **No secrets tracked**: `git ls-files` shows only `android/key.properties.example`;
  no `*.jks`, real `key.properties`, `google-services.json`, `.env` or service
  account. `.gitignore` blocks them. **No secret value appears in this report.**
- **`.env.example` matches code exactly** (9 keys ↔ 9 reads in `app_config.dart`).
- CSRF/USE surface: `send-notifications` is intentionally unauthenticated but
  drains a claim-slotted queue and returns no data.

### Findings
| # | Finding | Severity | Confidence | Evidence |
|---|---|---|---|---|
| F1 | `referral_joined` has no render case in `send-notifications` → empty «خطوة» inbox row | HIGH (functional) | HIGH | type CHECK `referrals.sql:1179`; enqueued `:1115,1125`; no `case "referral_joined"` in `send-notifications/index.ts` (fixed on `main` in `fc811b8`) |
| F2 | `is_app_admin(uuid)` granted to `authenticated` with default `auth.uid()` — any member can probe whether an arbitrary account is an app admin | LOW | HIGH | `20261209180000_…:1112`, def `:130` |
| F3 | `freeze_price()` granted to `anon` (harmless constant, inconsistent with the anon-free surface) | LOW | HIGH | `20261212290000_points_economy.sql:45` |
| F4 | `member_limit_requests.reviewed_by` FK has **no `ON DELETE`** (only such FK in the schema); deleting/self-deleting an app admin who reviewed a request fails on the FK | MEDIUM | HIGH | `20261210240000_…:333` vs sibling `reports.reviewed_by … on delete set null` |
| F5 | Redundant pokes: statement trigger `notify_after_insert` **and** explicit `poke_notifier()` calls → up to 2 Edge invocations per interactive enqueue | MEDIUM (cost) | HIGH (both paths exist) | trigger `20261212260000_…:57-61`; manual `enqueue_notification` `20261212240000_…:61-67`, `dispatch_notifications` `20261212120000_…:360-362` |
| F6 | `send-notifications` is world-reachable with no JWT; its `verify_jwt` lives only in the deployed config (no `supabase/config.toml`) → repo/live config can drift undetected | MEDIUM | HIGH for behaviour | `send-notifications/index.ts:501-513`; no `config.toml` |
| F7 | `suggestion_sends` has no PK/unique constraint (relies on pruning for dedup) | LOW | HIGH | `20261212220000_…:78-84` |

### Infrastructure risks requiring external verification (not verifiable here)
- Whether the deployed functions' JWT settings match intent (§F6).
- Whether `schema_migrations` on the live project reflects the 93 files (§I).
- Supabase advisors (security/performance) were **not** queried to avoid any
  remote side effect; this is a deliberate read-only posture.

---

## G. Performance Assessment

No runtime profiling was possible (no device/SDK). All items are **theoretical
risks** unless marked measured.

| Area | Finding | Type | Evidence |
|---|---|---|---|
| Rebuild cost | 26/67/38 `setState` in the three god screens; one call rebuilds huge subtrees | Theoretical (MEDIUM) | `group_screen.dart`, `admin_settings_screen.dart`, `wird_screen.dart` |
| Startup | Critical path awaits Supabase (30 s) and Firebase (30 s) after a 2.6 s min splash; a slow network holds the splash | Theoretical (MEDIUM) | `app_bootstrap.dart:143,154` |
| Realtime | Exactly one channel on `daily_assignments`, **gated to ≤30 members** (`kRealtimeMaxMembers`) | Good (measured by code) | `group_realtime_repository.dart:26`, `group_provider.dart:42,50-57` |
| Network reads | 0 `select('*')`; explicit column lists and RPC paging; one unbounded read (`fetchMyGroups`) | Low | `group_repository.dart:30,38` |
| Images | 0 bare `Image.network`; all remote images via `KhatwaImage`/`CachedNetworkImage` (1-year disk cache) | Good | `khatwa_image.dart:54,175` |
| Lists | 16 non-builder `ListView(` sites (short columns today); paged lists use builders | Low | `mushaf_tab_screen.dart:237`, `admin_settings_screen.dart:1129` |
| Background work | Device-owned reminders reschedule in loops (local I/O, no network) | Low | `reminder_service.dart:155-161` |
| Battery | No foreground service by design (patch resumes after kill) | Good | AGENTS.md / `docs/OTA.md` |
| APK size | Two ABIs shipped separately; patcher host arm64-only | Good | `ci.yml:531-606` |

**Measurement gaps:** no frame-time, memory, cold-start or battery telemetry was
available from this environment. Recommend profiling the three god screens and the
cold start on a low-end device before/after any refactor.

---

## H. UI/UX Assessment

### Design-system maturity
Strong foundation: `design_tokens.dart` defines a full `ThemeExtension`
(27 semantic colours × light/dark, radii, spacing, motion, ~16 text roles) with
`lerp` so a theme switch animates; `app_theme.dart` builds both `ThemeData`s from
the same tokens and sets `splashFactory: InkRipple.splashFactory` (the documented
black-square fix). Shared widgets exist for avatars, images, load-gate, skeleton,
empty state, buttons, sheets.

### Consistency issues (evidence)
1. **Token bypass**: **405** `Color(0x…)` literals in `lib/ui` + `lib/features`
   plus **230** `Colors.white/black` — ~635 raw colour references. Worst:
   `admin_settings_screen.dart` (45), `navigation_and_feedback.dart` (40),
   `group_screen.dart` (40), `wird_screen.dart` (34).
2. **Loading engine used in only 4 screens** (`groups`, `profile`, `ranking`,
   `wird`); `KhatwaLoadGate`/`KhatwaSkeleton` are the documented standard, but
   `group`, `admin_settings`, `statistics`, `mushaf_tab`, `suggestions` and
   `app_admin` bypass them. 7 hand-rolled spinners vs `KhatwaSpinner`.
3. **Fragmented dialog/sheet layer**: four wrappers
   (`showKhatwaModalBottomSheet` 24, `showKhatwaConfirm` 14, `showKhatwaSheet` 8,
   `showKhatwaDialog` **only 2**) plus **47 private `_*Sheet`/`_*Dialog`** classes
   re-implementing chrome.
4. **Dead shared widgets**: `MemberAvatar`, `HeroCard`, `SectionTitle`,
   `SettingsRow` have 0 call sites; two button families coexist
   (`KhatwaButton` vs `KhatwaGoldButton`/`KhatwaOutlineButton`).
5. **l10n leakage**: **56** non-comment Arabic literals in `lib/` outside
   `lib/l10n`; worst `statistics_screen.dart` (13 — month/week labels) and
   `patch_controller.dart` (12 — OTA status). `lib/l10n/app_en.arb` still carries
   Arabic values (English is a declared future pass).
6. **Accessibility**: ~26 `Semantics` uses and ~20 tooltips across ~37k lines of
   screens; `KhatwaImage`/`KhatwaAvatar` carry **no `semanticLabel`**; text-scaling
   is explicitly handled in exactly one widget (`wird_actions.dart:489`).

Nothing here justifies a redesign — the screens satisfy the approved design. The
findings are about **drift, duplication and coverage**, not look.

---

## I. Database Assessment

### Structure
45 tables, every one RLS-enabled; 93 migrations (newest
`20261214000000_rolling_period_boards.sql`); all timestamps unique and well-formed;
no duplicate or malformed filenames. Privileges are pinned table-by-table in
`phase_1_8_trust_surface.sql` and later migrations.

### Scheduled jobs (verified)
Six distinct `pg_cron` jobs (8 `cron.schedule(` calls because some are
re-scheduled): `distribute_daily_wird` `0 3 * * *`; `khatwa_midnight_job`
`0 21 * * *`; `khatwa_notify_dispatch` `5,20,35,50 * * * *` (every 15 min);
`prune_group_events` `20 21 * * *`; `refresh_admin_stats` `15 21 * * *`;
`refresh_global_totals` `25 21 * * *`.

### Findings
| # | Finding | Severity | Confidence | Evidence |
|---|---|---|---|---|
| I1 | **Migration history is not authoritative**: applied via MCP `execute_sql`, which does not write `supabase_migrations.schema_migrations` (README says it stops at `20261210141340`, matching no file); no `supabase/config.toml` | HIGH (operational) | HIGH | `supabase/README.md:12-18`; `ls supabase/config.toml` absent |
| I2 | An intermediate migration shipped an **unusable freeze purchase** (`points_economy` priced 100 while `freezes` still `CHECK(points_spent=70)`) | MEDIUM | HIGH | `20261212301000_…:1-19` header documents it |
| I3 | Points rules rewritten by three same-day migrations, each recomputing *today's* groups → sort depends on which had landed | MEDIUM | HIGH | `20261213003000/…004000/…005000` |
| I4 | `member_limit_requests.reviewed_by` FK without `ON DELETE` (see F4) | MEDIUM | HIGH | `20261210240000_…:333` |
| I5 | `suggestion_sends` lacks PK/unique (see F7) | LOW | HIGH | `20261212220000_…:78-84` |
| I6 | Docs claim "exactly two jobs/day" vs six real jobs | LOW | HIGH | AGENTS.md:900-902; job list above |

### Positive integrity notes
Data-ownership delete paths were reviewed and are sound: `delete_my_account` and
`admin_delete_account` hand groups on (oldest member becomes owner) and drop the
day's **pending** assignment so a removal is not a miscount; `admin_delete_group`
detaches `points_ledger.group_id` so members keep their reading history. Uniqueness
is enforced where duplicates matter (`completions`, `daily_assignments`,
`notifications_log.dedupe_key`, `join_requests`/`member_limit_requests` one-pending
partials, one-owner partial index, `freezes(user_id,period)`).

---

## J. Technical Debt Register (prioritized)

Severity: S1 critical · S2 high · S3 medium · S4 low. Effort: S/M/L.

| ID | Debt | Sev | Effort | Evidence | Recommended solution |
|---|---|---|---|---|---|
| J1 | `referral_joined` renders as an empty inbox row | S1 | S | no render case in `send-notifications/index.ts` (**fixed on `main` in `fc811b8`**) | add the case (and a test) |
| J2 | SQL suites not run by CI | S1 | M | `ci.yml` has no SQL step | add an ephemeral-Postgres job |
| J3 | Migration history/config not reproducible | S2 | M | `supabase/README.md:12-18` | add `config.toml` + a baseline migration; adopt `db push` |
| J4 | Docs/version drift (README v1.0.2; "six-character" code; PRD stale rules; tasks 1.2/1.3) | S2 | M | see §K | correct in one docs pass |
| J5 | Three god screens, no tests | S3 | L | 5,609 / 5,572 / 4,600 lines | split along existing private widgets; add screen tests |
| J6 | Layer boundary unenforced (13 ui→data files, 7 direct-repo screens) | S3 | M | §D | add an architecture test; move calls behind controllers |
| J7 | ~635 raw colour references; 56 stray Arabic literals | S3 | L | §H | add missing token pairs; move strings to ARB |
| J8 | Duplicated helpers (`_firstString/_firstInt/_firstBool`, `_joinError`, 5 error switches, dead `sheets.dart`) | S3 | M | §D | extract one shared implementation; delete dead file |
| J9 | Dead code: `sheets.dart`, `day_night_switch.dart`, `nav_icons.dart`, `group_member.dart`, `FeatureFlags`, 4 unused widgets | S3 | S | §D/§H | delete or wire |
| J10 | 134 `on Object {}` catches; only one reports to Crashlytics | S3 | M | `grep -rc` | narrow to `Exception`; log/report the unexpected |
| J11 | Redundant pokes double Edge invocations | S3 | S | F5 | rely on the trigger; drop manual pokes |
| J12 | `member_limit_requests.reviewed_by` FK no `ON DELETE` | S3 | S | F4 | add `on delete set null` in a migration |
| J13 | Restart holds splash up to 30 s on a slow network | S4 | S | `app_bootstrap.dart:143,154` | shorter timeout / non-blocking after frame |
| J14 | Dependabot bump PRs failing CI | S3 | S | `gh run list` | triage the three red PRs |
| J15 | `typedef Invalidate = dynamic;` | S4 | S | `invalidation.dart:14` | type it |
| J16 | `is_app_admin(uuid)` probe; `freeze_price()` to `anon` | S4 | S | F2/F3 | revoke/narrow grants |
| J17 | No `data/repositories` / router / screen tests | S3 | L | §E | add coverage for the load-bearing paths |

*Not treated as debt:* stylistic preferences, the free-tier caching policy, the
single-reader mushaf rule, and the OTA architecture — all are deliberate and sound.

---

## K. Existing vs Missing Capabilities

Documentation drift is the largest "capability that exists but is mis-described".
The table distinguishes implementation from documentation.

| Capability | Existing implementation | Status | Missing part | Recommended action |
|---|---|---|---|---|
| Backend SQL test suite | 44 files in `supabase/tests/` | **EXISTING** | CI wiring | add a CI job (no rebuild) |
| App-wide ranking | `global_totals`, ranking screen | **EXISTING** | `tasks.md:554` still says "empty" | correct the doc |
| Device-local reminders | `ReminderService` | **EXISTING** | PRD §12 still describes server reminders | correct PRD/§12 and `docs/SETUP.md:110` |
| Four-character codes | `CodeTextInputFormatter`, server CHECK | **EXISTING** | README says "six-character" (`README.md:86`) | correct README |
| Feature flags for hidden screens | `feature_flags.dart` | **DEAD** | nothing references it; ranking/share ship ungated; no privacy screen | wire it or delete it |
| Image cropper | `image_cropper.dart`, `showImageCropper` | **EXISTING** | no `docs/` page | add a short doc |
| Crash/startup surfaces | `app_bootstrap.dart`, startup screens | **EXISTING** | no dedicated doc | add a short doc |
| Account deletion (2-step) | RPC + `delete-account` | **EXISTING** | no single doc | add a short doc |
| 12-hour clock rule | `clock_label.dart` + guard test | **EXISTING** | only in AGENTS.md | optional doc |
| SQL test runner in CI | — | **MISSING** | the job | **add (P0)** |
| `supabase/config.toml` | — | **MISSING** | committed config | add (P1) |
| Architecture-enforcement test | — | **MISSING** | the test/lint | add (P2) |
| Backend coverage of repositories/routes | — | **MISSING** | tests | add (P2) |
| Server-side render for `referral_joined` | — | **MISSING** | code case | add (P0) |

---

## L. Improvement Roadmap

Each item: reason · benefit · dependencies · risk · effort · files likely affected.
**Nothing is scheduled by this audit; it awaits owner approval.**

### P0 — Critical (do first)
1. **Render `referral_joined` in `send-notifications`.**
   Reason: F1, a user-visible empty notification. Benefit: invites read correctly.
   Deps: none. Risk: very low. Effort: S.
   Files: `supabase/functions/send-notifications/index.ts` (+ a render test).
2. **Run the 44 SQL suites in CI.**
   Reason: J2 — the only proof of RLS/RPC invariants is manual.
   Benefit: silent backend regressions caught at PR time.
   Deps: a Postgres service (ephemeral) or `supabase db start`.
   Risk: medium (new job, secrets not needed). Effort: M.
   Files: `.github/workflows/ci.yml`, possibly `supabase/config.toml`.

### P1 — High
3. **Make the backend reproducible.** Add `supabase/config.toml`; snapshot the live
   schema into a baseline migration; adopt `db push` for future work (I1/J3).
4. **Correct the documentation drift in one pass.** README ("six-character"→four,
   v1.0.2→current), PRD §12/§18 (removed reminders, once-a-day nudge, 100-point
   freeze, 4-char codes), AGENTS "two jobs"→"six", `tasks.md` version history,
   `docs/SETUP.md:110`/`:107`, `docs/phase-4-*.md` "superseded" banner (J4).
5. **Triage the three red Dependabot CI runs** and either merge with a lockfile
   refresh or close with a reason (J14).

### P2 — Medium
6. **Add an architecture-enforcement test** for `lib/ui` → `data`/`supabase_flutter`,
   allow-listing `ui/models/ui_mappers.dart` (J6).
7. **Split the three god screens** along their existing private widget seams; add
   screen tests for the wird card, admin tab and group day view (J5/J17).
8. **Consolidate duplicated helpers/error tables and delete dead widgets/files**
   (`sheets.dart`, `day_night_switch.dart`, `nav_icons.dart`, `group_member.dart`,
   `FeatureFlags` or its wiring, 4 unused widgets) (J8/J9).
9. **Reduce broad catches** from `on Object` to `Exception`, and report unexpected
   failures to Crashlytics via the one existing path (J10).
10. **Fix redundant notification pokes** (J11) and the `reviewed_by` FK (J12).
11. **Token/string sweep**: add missing colour token pairs and move the
    `statistics_screen.dart`/`patch_controller.dart` literals into ARB (J7).

### P3 — Optional
12. Lower the startup network timeout or move the Supabase/Firebase awaits off
    the splash critical path (J13).
13. Narrow the `is_app_admin(uuid)` and anon `freeze_price()` grants (J16).
14. Type `Invalidate` (J15).
15. Add docs for the cropper, startup/crash surfaces and account deletion (§K).

---

## M. No-Action Register (already built — do not rebuild)

| Capability | Why no action |
|---|---|
| Supabase schema, RLS, RPCs, triggers | Complete, consistent, secured; extend via migration only |
| Notification kind→switch mapping (`notification_pref_kind`) | Single source; change only by adding a kind |
| Points economy + `recompute_day_points` | Matches PRD §10.4 and `points-economy.md` |
| OTA patch pipeline + golden rule + drill | Working, self-tested; do not add a second patch path |
| Dual-ABI release + mirror tiers | Working; `apkUrls` authoritative by design |
| Device-local reminders | Deliberate (server sends none) |
| One mushaf reader / one reading position | Deliberate single-source design |
| One `SupabaseClient`, one image cache, one group-avatar rule | Deliberate single-source design |
| `KhatwaLoadGate`/`Skeleton`/`EmptyState`/`KhatwaDialogCard` | The right shared engine — **extend adoption, do not replace** |
| `CodeTextInputFormatter` + server normalisation | Correct two-sided rule |
| Free-tier caching/bounding policy | Sound; do not add polling or a cache package |
| `notify_after_insert` statement trigger | Correct pattern; remove only the *redundant manual* pokes |
| `tool/preflight.sh`, `tool/check_ota_gate.sh` | Reuse; do not fork |

---

## Evidence & confidence summary

- **HIGH confidence** findings are read directly from source, migrations, workflow
  files, or the CI API (e.g. F1, F4, F5, I1, J2, layer violations, colour counts,
  six cron jobs). Each cites a file path and line.
- **MEDIUM** findings rest on partial evidence or documentation (e.g. live
  `verify_jwt` state, exact production Edge-invocation counts, the practical impact
  of `reviewed_by`).
- **LOW** findings are inferences or require runtime verification (performance
  costs, accessibility impact).
- No file, test, metric or status was invented. Where a claim could not be
  verified locally, it is labelled.

## Commands executed (all read-only)

```
git status / branch / log / ls-remote / fetch / rev-list / show --stat
git ls-files (sensitive-name scan)
grep/searches over lib/, supabase/migrations, supabase/functions, .github/workflows, docs/
find (inventory), wc (counts)
gh auth status ; gh run list --limit 12 ; gh release list --limit 5   (CI evidence)
```

`flutter analyze`, `flutter test`, `flutter build` were **not** run — no Flutter or
Android SDK exists in this checkout (AGENTS.md → *Environment reality*). No SQL was
executed against any database; no Supabase MCP tool was called.

## Could not be verified here (and why)

1. Live runtime behaviour, frame times, memory, cold start (no device/SDK).
2. Whether the deployed Edge functions' JWT settings match intent (no
   `config.toml`; not queried to stay read-only).
3. Whether the live `schema_migrations` table matches the 93 files (not queried).
4. Supabase security/performance advisors (deliberately not called).
5. The 44 SQL suites' current pass/fail (no Postgres; not run by CI).

## Confirmation

**No application functionality, source file, database schema, RLS policy,
configuration, dependency or secret was changed.** The working tree was clean
before and after; the only new file is this report
(`docs/project-audit-2026-12.md`). The remote fetch updated only `origin/*` refs;
no local commit or uncommitted change was discarded.
