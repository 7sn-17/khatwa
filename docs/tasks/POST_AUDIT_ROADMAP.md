# POST_AUDIT_ROADMAP.md — Khatwa post-audit development tracker

> **Purpose.** The dedicated execution checklist and progress tracker for every
> improvement agreed after the December 2026 project audit. It is kept
> **independent of `tasks.md`** (which holds the historical, pre-audit build
> sequence). This file is the single, traceable memory for post-audit work.
>
> **Status of every task here is `NOT_STARTED` until independently verified.**
> Adding a task is not doing it. A task is `COMPLETED` only when its acceptance
> criteria are met and the evidence is recorded below it.

---

## A. Project Overview

| Field | Value |
|---|---|
| Project | **KHATWA** (خطوة) — daily group Quran wird (Android, Arabic-first, free tier) |
| Repository | `https://github.com/7sn-17/khatwa` (public) |
| Stable branch | `main` (production; never developed on directly) |
| Development branch | `development/post-audit-roadmap` (branched from `origin/main` @ `720e921`) |
| Reference audit | `docs/project-audit-2026-12.md` |
| Governance | `AGENTS.md` → *Repository & branches* (Branch isolation / Validation / Documentation policies) |
| Supabase project | `nauuumdjpdqnqgcdtwkb` (`eu-central-1`) |
| Firebase project | `khatwa-quran` (FCM / Analytics / Crashlytics only) |
| Current app version | `1.0.4+11` (`pubspec.yaml`) |

### Purpose of this roadmap
Turn the audit's verified findings into a small number of **ordered, testable,
owner-approved** changes, without rebuilding anything that already works. Every
task below traces to a concrete audit finding; nothing here is invented.

### Core development rules (short form)
1. Never work on `main`. 2. Isolated branches only. 3. PR + explicit owner
approval before any merge. 4. Preserve and extend existing systems. 5. Verify
before closing.

### How to read a task
Each task has an ID, status, priority, branch, description, reason, audit source,
dependencies, expected result, acceptance criteria, files, required tests, and a
tracking block (commits/PRs, test results, blockers, completion date). Update only
the tracking block as work moves; never erase prior entries.

---

## B. Global Development Rules

These apply to **every** task in this roadmap.

1. **Never develop directly on `main`.**
2. **Use isolated branches for all development** (`fix/…`, `feature/…`,
   `improve/…`, `test/…`, `ci/…`, `docs/…`), branched from the latest verified
   `origin/main` or an approved base.
3. **Open a Pull Request for review** — never push development work to `main`.
4. **Require explicit owner approval before merging.** Never auto-merge, even
   when CI is green.
5. **Preserve existing functionality**; no task may regress a working feature.
6. **Extend existing systems rather than rebuilding them** (see the No-Action
   Register in §E).
7. **Test every meaningful change**; add regression tests for fixed defects.
8. **Update project documentation and engineering memory** in the same change
   (`AGENTS.md` rules; `docs/`; this file; `tasks.md` where appropriate).
9. **Respect free-tier infrastructure limits** (no polling, no unbounded reads,
   no binaries through Supabase, bounded notification load).
10. **Never expose secrets and never run destructive database operations**
    without explicit approval; never print secret values.

---

## C. Complete Development Roadmap

Phases run **in order**. Later phases depend on earlier ones where noted. The
per-task detail is in §D.

| Phase | Title | Tasks | Gate to leave the phase |
|---|---|---|---|
| 0 | Preparation and Governance | KH-P0-01 … 05 | Repo synced, branch isolated, policies written, baseline recorded |
| 1 | P0 Critical Fixes | KH-P1-01 … 04 | Referral notification fixed + SQL suites run and block in CI |
| 2 | P1 Backend Reliability | KH-P2-01 … 04 | Reproducible migrations + config; docs corrected; Deps triaged |
| 3 | P2 Architectural Improvements | KH-P3-01 … 09 | Boundary enforced; screens split; duplicates/dead code removed |
| 4 | Performance and Stability | KH-P4-01 … 08 | Measurements taken; no free-tier regression |
| 5 | UI/UX Improvements | KH-P5-01 … 06 | Consistency/a11y/states verified against the design |
| 6 | Continuous Engineering Intelligence | KH-P6-01 … 08 | Automated quality/security/debt signals live |
| 7 | Final Verification and Release Readiness | KH-P7-01 … 08 | Full regression + build + OTA + security reviewed |

---

## D. Task Detail

### Phase 0 — Preparation and Governance

#### KH-P0-01 — Repository synchronization
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** development/post-audit-roadmap
- **Description:** Confirm the local checkout matches the latest verified
  `origin/main`; record branch, HEAD, working-tree state and the local/remote
  relationship. Preserve any untracked user work.
- **Reason:** Development must start from the correct, current base.
- **Source:** audit §0; AGENTS.md → Repository & branches.
- **Dependencies:** none
- **Expected result:** A recorded diff between local and `origin/main`; base is known.
- **Acceptance criteria:** `git rev-parse origin/main` recorded; `git status` clean
  except intended artifacts; no change discarded.
- **Files/modules:** —
- **Required tests:** none (inspection).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P0-02 — Development branch setup
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** development/post-audit-roadmap
- **Description:** Create/verify `development/post-audit-roadmap` from the latest
  verified `origin/main`, not from a stale local commit.
- **Reason:** Isolation from `main` before any change.
- **Source:** owner directive; AGENTS.md → Branch isolation policy.
- **Dependencies:** KH-P0-01
- **Expected result:** Branch exists, based on `origin/main`.
- **Acceptance criteria:** `git merge-base <branch> origin/main` == `origin/main`.
- **Files/modules:** —
- **Required tests:** none (git inspection).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P0-03 — Branch isolation policy in AGENTS.md
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** development/post-audit-roadmap
- **Description:** Record the permanent branch-isolation policy (12 rules) in
  `AGENTS.md`.
- **Reason:** Governance must be explicit and durable.
- **Source:** owner directive.
- **Dependencies:** none
- **Expected result:** Policy present in the existing AGENTS.md section.
- **Acceptance criteria:** Rules 1–12 present; `main` protected by policy.
- **Files/modules:** `AGENTS.md`
- **Required tests:** none (docs).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P0-04 — Engineering governance (validation & documentation policies)
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** development/post-audit-roadmap
- **Description:** Add the permanent Validation and Documentation policies to
  `AGENTS.md`.
- **Reason:** Every change needs a consistent pre-review and docs standard.
- **Source:** owner directive.
- **Dependencies:** KH-P0-03
- **Expected result:** Both policies written next to the branch policy.
- **Acceptance criteria:** Policies name tests, analysis, format, diff review,
  secret check, CI result, and doc updates.
- **Files/modules:** `AGENTS.md`
- **Required tests:** none (docs).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P0-05 — Baseline verification (toolchain inventory)
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** development/post-audit-roadmap
- **Description:** Inspect the available toolchain and record which checks can and
  cannot run in this checkout; run only safe, non-destructive checks.
- **Reason:** Honest baselines prevent claiming unexecuted tests passed.
- **Source:** AGENTS.md → Environment reality; audit §0.
- **Dependencies:** KH-P0-02
- **Expected result:** A recorded list of available/missing tools and the checks run.
- **Acceptance criteria:** `dart format` check and `tool/preflight.sh` run; missing
  SDKs named; no dependency installed.
- **Files/modules:** `tool/preflight.sh`
- **Required tests:** `bash tool/preflight.sh`; `dart format --output=none
  --set-exit-if-changed lib test`.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

### Phase 1 — P0 Critical Fixes

#### KH-P1-01 — Fix `referral_joined` notification rendering
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** `fix/referral-joined-render`
- **Description:** Add the missing render case for the `referral_joined`
  notification kind in `send-notifications` so an accepted invitation no longer
  lands as an empty «خطوة» row.
- **Reason:** Confirmed user-visible defect: the kind is in the DB CHECK and is
  enqueued, but the render switch has no case, so title defaults to «خطوة» and the
  body is empty.
- **Source:** audit §F (F1), §J (J1), §L (P0-1), §K.
- **Dependencies:** KH-P1-02 (test first is preferred).
- **Expected result:** An accepted invite produces the intended Arabic invitation
  message (inviter and invitee), never an empty row.
- **Acceptance criteria:** A `case "referral_joined"` exists; rendered title/body
  are non-empty and correct; no other kind changes behaviour.
- **Files/modules:** `supabase/functions/send-notifications/index.ts`.
- **Required tests:** a render unit test for `referral_joined` (see KH-P1-02).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P1-02 — Regression tests for the referral notification
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** `test/referral-joined-render`
- **Description:** Add a regression test that fails if `referral_joined` renders
  empty and passes once fixed.
- **Reason:** The defect existed silently; a test prevents recurrence.
- **Source:** audit §F (F1), §E.
- **Dependencies:** none (can precede KH-P1-01).
- **Expected result:** A test covering the render switch for every allowed kind,
  including `referral_joined`.
- **Acceptance criteria:** The test fails on the current code and passes after the
  fix; runs in CI.
- **Files/modules:** `supabase/functions/send-notifications/` test +
  `supabase/tests/` as appropriate.
- **Required tests:** the new test itself.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P1-03 — Integrate the 44 SQL suites into CI
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** `ci/sql-tests`
- **Description:** Add a CI job that runs the existing `supabase/tests/*.sql`
  suites against an ephemeral Postgres (or `supabase db start`).
- **Reason:** 44 suites exist and none runs automatically; backend invariants can
  regress undetected.
- **Source:** audit §E (gap), §J (J2), §K.
- **Dependencies:** KH-P2-01 (a runnable, reproducible schema) is the safe precursor.
- **Expected result:** A green CI job that fails when a SQL suite fails.
- **Acceptance criteria:** Job runs the suites against a throwaway DB; a deliberately
  broken suite turns the job red; no secret or production DB is used.
- **Files/modules:** `.github/workflows/ci.yml`, possibly `supabase/config.toml`.
- **Required tests:** the CI job itself (green + a negative drill).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P1-04 — Failed SQL tests block approval
- **Status:** NOT_STARTED
- **Priority:** P0
- **Branch:** `ci/sql-tests`
- **Description:** Make the SQL job a required gate, not advisory.
- **Reason:** A suite nobody must pass provides no protection.
- **Source:** audit §E, §L (P0-2).
- **Dependencies:** KH-P1-03
- **Expected result:** A red SQL job blocks the PR from approval/merge.
- **Acceptance criteria:** Branch protection / required-check configuration or the
  documented release gate refuses a red run.
- **Files/modules:** `.github/workflows/ci.yml`; repository settings (owner).
- **Required tests:** negative drill.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

### Phase 2 — P1 Backend Reliability

#### KH-P2-01 — Reproducible Supabase migration management
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `improve/migrations-reproducible`
- **Description:** Reconcile the repo migrations with the live
  `supabase_migrations.schema_migrations`; snapshot the live schema into a
  baseline so a fresh environment can be built from the repo alone.
- **Reason:** Migrations were applied via MCP `execute_sql`, so history is not
  authoritative and applied order ≠ filename order.
- **Source:** audit §I (I1), §J (J3).
- **Dependencies:** none.
- **Expected result:** A fresh `supabase db push` reproduces the schema; history
  matches the repo.
- **Acceptance criteria:** Baseline + config committed; a scratch apply succeeds;
  no change to production without a reviewed migration.
- **Files/modules:** `supabase/migrations/`, `supabase/README.md`.
- **Required tests:** apply on a scratch DB; SQL suites (once KH-P1-03 lands).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P2-02 — `supabase/config.toml`
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `improve/supabase-config`
- **Description:** Add a committed `supabase/config.toml` recording function
  settings (especially `verify_jwt`) so repo and deployed config cannot drift.
- **Reason:** No config file exists; `send-notifications` JWT state is only in the
  deployment.
- **Source:** audit §F (F6), §I (I1), §J (J3).
- **Dependencies:** KH-P2-01
- **Expected result:** Function configuration is versioned.
- **Acceptance criteria:** `verify_jwt` per function declared; documented.
- **Files/modules:** `supabase/config.toml`, `supabase/README.md`.
- **Required tests:** config load / deploy dry-run where possible.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P2-03 — Documentation corrections
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `docs/correct-drift`
- **Description:** Correct the doc-vs-code drift: README "six-character" code → four
  and version; PRD §12/§18 (removed server reminders, once-a-day nudge,
  100-point freeze, 4-char codes); AGENTS "two jobs/day" → six; stale `tasks.md`
  1.2.x/1.3.0 history; `docs/SETUP.md`; `docs/phase-4-*.md` superseded banner.
- **Reason:** Public and internal docs contradict the shipped code.
- **Source:** audit §J (J4), §K table.
- **Dependencies:** none.
- **Expected result:** Docs agree with code; history preserved with notes.
- **Acceptance criteria:** Each listed discrepancy corrected or explicitly marked
  superseded; no historical decision silently rewritten.
- **Files/modules:** `README.md`, `README.ar.md`, `PRD.md`, `AGENTS.md`,
  `tasks.md`, `docs/SETUP.md`, `docs/phase-4-points-bids-freeze.md`.
- **Required tests:** none (docs review).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P2-04 — Triage the three red Dependabot PRs
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `ci/dependabot-triage`
- **Description:** Investigate PRs #9 (`actions/cache` 4→6), #10
  (`cached_network_image` 4.1.1), #11 (`flutter_patcher` 1.1.4); merge with a
  lockfile refresh or close with a recorded reason.
- **Reason:** Three bump PRs fail CI; dependencies must not drift silently.
- **Source:** audit §E, §J (J14).
- **Dependencies:** none.
- **Expected result:** Each PR resolved (merged after green, or closed with why).
- **Acceptance criteria:** No untriaged red dependency PR remains.
- **Files/modules:** `pubspec.yaml`, `pubspec.lock`, `.github/workflows/*`.
- **Required tests:** CI on each branch.
- **Commits/PRs:** #9, #10, #11 · **Test results:** — · **Blockers:** — · **Completed:** —

### Phase 3 — P2 Architectural Improvements

#### KH-P3-01 — Architecture enforcement test
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `test/layer-boundary`
- **Description:** Add a test/lint that fails when `lib/ui/**` imports `data/**` or
  `supabase_flutter`, allow-listing `lib/ui/models/ui_mappers.dart`.
- **Reason:** The `ui → logic → data` rule is currently documentation-only.
- **Source:** audit §D, §J (J6).
- **Dependencies:** none (put in place before KH-P3-02).
- **Expected result:** A green test that guards the boundary.
- **Acceptance criteria:** The test fails on a deliberate violation and passes on
  current code (with the allow-list).
- **Files/modules:** `test/` (new), `analysis_options.yaml` if a lint.
- **Required tests:** the guard test itself.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-02 — UI-to-data dependency violations
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `improve/ui-data-boundary`
- **Description:** Move the 13 `lib/ui` files that import `data/`, and the 7 screens
  that call `*RepositoryProvider` directly, behind `logic/` controllers.
- **Reason:** Changing the backend currently reshapes screens.
- **Source:** audit §D, §J (J6).
- **Dependencies:** KH-P3-01
- **Expected result:** `lib/ui` reaches data only through logic.
- **Acceptance criteria:** KH-P3-01 stays green without expanding the allow-list
  beyond the sanctioned mapper.
- **Files/modules:** `lib/ui/screens/**`, `lib/ui/models/ui_mappers.dart`,
  `lib/logic/providers/**`.
- **Required tests:** existing widget/controller tests; KH-P3-01.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-03 — Decompose the three oversized screens
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `improve/split-god-screens`
- **Description:** Split `group_screen.dart` (5,609), `admin_settings_screen.dart`
  (5,572) and `wird_screen.dart` (4,600) along their existing private widgets.
- **Reason:** Single `setState` rebuilds huge subtrees; no screen tests; hard to
  change safely.
- **Source:** audit §D, §G, §J (J5).
- **Dependencies:** KH-P3-01 (and screen tests as they are added).
- **Expected result:** Smaller, testable screen + widget files; no behaviour change.
- **Acceptance criteria:** Pixel/behaviour parity verified; each split file has a
  focused widget test.
- **Files/modules:** `lib/ui/screens/group/`, `admin_settings/`, `wird/`.
- **Required tests:** new widget tests; existing suite green.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-04 — Duplicate helper consolidation
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `improve/dedupe-helpers`
- **Description:** Consolidate the duplicated helpers: `_firstString`/`_firstInt`/
  `_firstBool`, `_joinError`, the five `GroupError → sentence` switches, and the
  two `showKhatwaSheet`/`showKhatwaConfirm` implementations.
- **Reason:** Byte-identical copies invite divergence.
- **Source:** audit §D, §J (J8).
- **Dependencies:** KH-P3-03 (ideally after splitting, to avoid churn).
- **Expected result:** One implementation per concern.
- **Acceptance criteria:** No behaviour change; duplicates removed.
- **Files/modules:** `lib/features/updates/domain/*`, `lib/ui/screens/**`,
  `lib/ui/widgets/navigation_and_feedback.dart`.
- **Required tests:** existing suites green.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-05 — Unused FeatureFlags investigation
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `improve/dead-code`
- **Description:** Decide `FeatureFlags` (unreferenced) and other dead code
  (`design/sheets.dart`, `day_night_switch.dart`, `nav_icons.dart`,
  `group_member.dart`, unused `MemberAvatar`/`HeroCard`/`SectionTitle`/
  `SettingsRow`): wire it or remove it.
- **Reason:** Dead mechanisms mislead and drift.
- **Source:** audit §D, §J (J9), §M.
- **Dependencies:** KH-P3-04
- **Expected result:** Either the flags gate real screens or they and the dead
  widgets are gone.
- **Acceptance criteria:** No unreferenced production file remains; AGENTS.md
  updated if the FeatureFlags pattern is dropped.
- **Files/modules:** `lib/core/config/feature_flags.dart`, `lib/ui/widgets/**`.
- **Required tests:** existing suites green.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-06 — Error handling improvements
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `improve/error-handling`
- **Description:** Narrow the 134 broad `on Object` clauses to `Exception`, and
  route unexpected failures through the one existing reporting path.
- **Reason:** Catching `Object` swallows programming `Error`s; failures can render
  as success.
- **Source:** audit §D, §J (J10).
- **Dependencies:** none.
- **Expected result:** Offline fallbacks kept; genuine bugs surface.
- **Acceptance criteria:** Broad `on Object` catches reduced to deliberate,
  commented cases; a test covers unexpected-failure reporting.
- **Files/modules:** `lib/logic/**`, `lib/core/**`, `lib/features/**`.
- **Required tests:** existing suites + a new reporting test.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-07 — Duplicate notification invocations
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `improve/notification-pokes`
- **Description:** Remove the manual `poke_notifier()` calls that duplicate the
  statement-level `notify_after_insert` trigger, so an interactive enqueue pokes
  once, not twice.
- **Reason:** Up to 2 Edge invocations per enqueue; free-tier cost.
- **Source:** audit §F (F5), §J (J11).
- **Dependencies:** KH-P1-03 (SQL suites in CI) to prove the change.
- **Expected result:** One poke per transaction; behaviour unchanged.
- **Acceptance criteria:** SQL suites green; a test proves one poke per enqueue.
- **Files/modules:** `supabase/migrations/` (new), `supabase/tests/`.
- **Required tests:** notification delivery suite.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-08 — Foreign key correction
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `fix/member-limit-fk`
- **Description:** Give `member_limit_requests.reviewed_by` an `ON DELETE SET NULL`
  action (the only FK in the schema without one).
- **Reason:** Deleting an app admin who reviewed a request fails on the FK.
- **Source:** audit §F (F4), §I (I4), §J (J12).
- **Dependencies:** KH-P1-03.
- **Expected result:** The FK tolerates a reviewed-by deletion.
- **Acceptance criteria:** A migration adds the action; a SQL test proves deletion
  succeeds.
- **Files/modules:** `supabase/migrations/` (new), `supabase/tests/`.
- **Required tests:** admin delete-account suite.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P3-09 — Token and string consistency review
- **Status:** NOT_STARTED
- **Priority:** P2
- **Branch:** `improve/token-string-consistency`
- **Description:** Add missing colour token pairs for the raw literals
  (~635 references) and move stray Arabic strings (e.g. `statistics_screen.dart`
  month/week labels, `patch_controller.dart` OTA text) into `lib/l10n`.
- **Reason:** The "no hardcoded colour / no stray string" rules are widely violated.
- **Source:** audit §H, §J (J7).
- **Dependencies:** KH-P3-03 (do it as screens are split).
- **Expected result:** Literals replaced by tokens/ARB keys; light/dark consistent.
- **Acceptance criteria:** Count of raw `Color(0x…)` and stray Arabic literals
  drops materially; ARB parity kept.
- **Files/modules:** `lib/core/theme/**`, `lib/ui/screens/**`, `lib/l10n/*.arb`.
- **Required tests:** existing suites; ARB parity check.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

### Phase 4 — Performance and Stability

#### KH-P4-01 — Startup performance
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/startup-perf`
- **Description:** Measure cold start; consider moving the Supabase/Firebase
  awaits off the splash critical path or shortening the timeout.
- **Reason:** A slow network can hold the splash up to ~30 s.
- **Source:** audit §G, §J (J13).
- **Dependencies:** KH-P0-05 (measurement tooling).
- **Expected result:** A measured cold-start budget; splash not blocked on network.
- **Acceptance criteria:** Before/after cold-start numbers recorded; app still
  initializes correctly offline.
- **Files/modules:** `lib/core/bootstrap/app_bootstrap.dart`, `lib/main.dart`.
- **Required tests:** manual timing + offline launch.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P4-02 — Widget rebuild optimization
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/rebuilds`
- **Description:** Profile and reduce rebuilds in the heaviest screens; use
  `const`, `select`, and narrower state.
- **Reason:** One `setState` currently rebuilds very large subtrees.
- **Source:** audit §G, §J (J5).
- **Dependencies:** KH-P3-03 (screens split).
- **Expected result:** Fewer rebuilds per interaction; no behaviour change.
- **Acceptance criteria:** Measured rebuild/frame improvement recorded.
- **Files/modules:** `lib/ui/screens/**`.
- **Required tests:** existing suites; manual profiling.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P4-03 — Memory usage
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/memory`
- **Description:** Review memory patterns (image cache bounds, large lists,
  retained state) and record measurements.
- **Reason:** God screens and caches can retain more than needed.
- **Source:** audit §G.
- **Dependencies:** KH-P4-01
- **Expected result:** Documented memory profile; no leaks on navigation.
- **Acceptance criteria:** Measurements recorded; any fix verified.
- **Files/modules:** `lib/core/media/**`, `lib/ui/screens/**`.
- **Required tests:** manual profiling.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P4-04 — Network efficiency
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/network`
- **Description:** Review request duplication and caching; confirm conditional
  requests and mirror behaviour stay bounded.
- **Reason:** Free tier; requests must stay minimal.
- **Source:** audit §G.
- **Dependencies:** none.
- **Expected result:** No redundant requests introduced; existing bounds kept.
- **Acceptance criteria:** Findings recorded; any change verified.
- **Files/modules:** `lib/features/updates/data/**`, `lib/data/repositories/**`.
- **Required tests:** existing update tests.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P4-05 — Database query efficiency
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/db-queries`
- **Description:** Review indexes, RPC plans and the one unbounded read
  (`fetchMyGroups`); confirm no `select('*')` regressions.
- **Reason:** Keep reads bounded and indexed.
- **Source:** audit §G, §I.
- **Dependencies:** KH-P1-03.
- **Expected result:** Any slow path identified and indexed.
- **Acceptance criteria:** Findings recorded; new index in a migration if needed.
- **Files/modules:** `supabase/migrations/**`, `lib/data/repositories/**`.
- **Required tests:** SQL suites.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P4-06 — Offline behavior
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `test/offline`
- **Description:** Verify offline finish, mazayada and position flows behave as
  specified under loss of connectivity.
- **Reason:** Offline is a product requirement (PRD §15.4).
- **Source:** audit §G; PRD.
- **Dependencies:** none.
- **Expected result:** Documented offline behaviour with no data loss.
- **Acceptance criteria:** Tests cover offline queue and sync.
- **Files/modules:** `lib/logic/services/**`, `lib/logic/providers/**`.
- **Required tests:** offline unit/widget tests.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P4-07 — Failure scenario testing
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `test/failure-scenarios`
- **Description:** Exercise timeouts, refusals and partial failures; confirm one
  clean sentence and preserved input.
- **Reason:** Failure states must be honest and never blame the user wrongly.
- **Source:** audit §D, §G.
- **Dependencies:** KH-P3-06
- **Expected result:** Failure paths verified.
- **Acceptance criteria:** Tests cover the documented failure sentences.
- **Files/modules:** `lib/logic/**`, `lib/ui/**`.
- **Required tests:** new failure tests.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P4-08 — Free-tier resource optimization
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/free-tier`
- **Description:** Review egress, compute, cron frequency and storage against the
  free-tier budget; confirm no heavy binary is routed through Supabase.
- **Reason:** The product is free-tier by design.
- **Source:** audit §G; AGENTS.md → free tier.
- **Dependencies:** KH-P3-07, KH-P4-04, KH-P4-05.
- **Expected result:** A recorded free-tier position; no regressions.
- **Acceptance criteria:** Any saving implemented is measured and documented.
- **Files/modules:** `supabase/**`, `.github/workflows/**`.
- **Required tests:** SQL suites + CI.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

### Phase 5 — UI/UX Improvements

#### KH-P5-01 — Design consistency
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/design-consistency`
- **Description:** Audit tokens and shared components for drift; extend existing
  widgets rather than adding new ones.
- **Reason:** Some screens bypass tokens/shared widgets.
- **Source:** audit §H.
- **Dependencies:** KH-P3-09
- **Expected result:** Consistent tokens/components across screens.
- **Acceptance criteria:** Documented inconsistencies resolved; design identity kept.
- **Files/modules:** `lib/core/theme/**`, `lib/ui/widgets/**`.
- **Required tests:** existing UI tests.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P5-02 — Accessibility
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/accessibility`
- **Description:** Add semantic labels (notably avatars/images), review tap targets
  and text scaling.
- **Reason:** Avatars carry no `semanticLabel`; scaling handled in one widget only.
- **Source:** audit §H.
- **Dependencies:** KH-P5-01
- **Expected result:** Improved screen-reader and scaling behaviour.
- **Acceptance criteria:** Labels present on identity images; scaling verified.
- **Files/modules:** `lib/ui/widgets/design/khatwa_image.dart`, screens.
- **Required tests:** widget tests where practical.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P5-03 — Animations and interactions
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/interactions`
- **Description:** Review motion for consistency and cheapness; avoid per-frame
  `saveLayer`/blur.
- **Reason:** Keep the approved feel without jank.
- **Source:** audit §H; AGENTS.md design system.
- **Dependencies:** KH-P5-01
- **Expected result:** Consistent, performant motion.
- **Acceptance criteria:** No regression in the documented motion rules.
- **Files/modules:** `lib/ui/widgets/**`, `lib/core/theme/design_tokens.dart`.
- **Required tests:** existing UI tests.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P5-04 — Responsive layouts
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/responsive`
- **Description:** Verify no overflow on small screens / large text scale; confirm
  the "nothing may overflow" rule holds.
- **Reason:** Overflow only shows on short screens or large scale.
- **Source:** audit §H; AGENTS.md.
- **Dependencies:** KH-P5-01
- **Expected result:** No overflow across the tested matrix.
- **Acceptance criteria:** Tested at small/large sizes and text scales.
- **Files/modules:** `lib/ui/screens/**`, shared widgets.
- **Required tests:** widget tests at varied scales.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P5-05 — Dark and light themes
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/themes`
- **Description:** Verify both themes and the cross-fade; confirm no hardcoded
  colour reads as a bug in either mode.
- **Reason:** Raw colour literals risk light/dark drift.
- **Source:** audit §H.
- **Dependencies:** KH-P3-09, KH-P5-01
- **Expected result:** Both themes correct; switch smooth.
- **Acceptance criteria:** Screens reviewed in both modes; no snap.
- **Files/modules:** `lib/core/theme/**`, `lib/ui/**`.
- **Required tests:** existing UI tests; manual review.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P5-06 — Loading, empty, and error states
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `improve/load-states`
- **Description:** Extend the shared loading engine (`KhatwaLoadGate`/
  `KhatwaSkeleton`/`KhatwaEmptyState`) to the screens that still hand-roll states.
- **Reason:** Only 4 screens use the engine; others flash or hand-roll.
- **Source:** audit §H; §M.
- **Dependencies:** KH-P3-03
- **Expected result:** Consistent loading/empty/error across dynamic screens.
- **Acceptance criteria:** Ad-hoc spinners/empty states replaced; no data flash.
- **Files/modules:** `lib/ui/screens/**`, `lib/ui/widgets/design/khatwa_load_gate.dart`.
- **Required tests:** existing `khatwa_load_gate_test`.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

### Phase 6 — Continuous Engineering Intelligence

#### KH-P6-01 — Automated quality auditing
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `ci/quality-auditing`
- **Description:** Add/confirm automated checks (analysis, tests, format, SQL) as
  one visible quality signal.
- **Reason:** Central, automated quality is the base for everything else.
- **Source:** audit §E.
- **Dependencies:** KH-P1-03, KH-P1-04
- **Expected result:** One consolidated, enforced quality gate.
- **Acceptance criteria:** Gate covers format, analyze, Flutter tests, SQL tests.
- **Files/modules:** `.github/workflows/ci.yml`.
- **Required tests:** CI negative drills.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P6-02 — Architecture enforcement
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `ci/architecture-enforcement`
- **Description:** Keep the layer-boundary test enforced and extend it to other
  documented invariants where cheap.
- **Reason:** Enforcement prevents the violations that already happened.
- **Source:** audit §D, §E.
- **Dependencies:** KH-P3-01
- **Expected result:** Invariants guarded automatically.
- **Acceptance criteria:** Guard runs in CI and blocks on violation.
- **Files/modules:** `test/`, `.github/workflows/ci.yml`.
- **Required tests:** the guard itself.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P6-03 — Change impact analysis
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `docs/change-impact`
- **Description:** Document how to assess a change's blast radius (schema → RPC →
  repository → provider → screen) and what to re-verify per area.
- **Reason:** Backend and app are tightly coupled; a checklist reduces regressions.
- **Source:** audit §D, §I.
- **Dependencies:** none.
- **Expected result:** A short, practical impact guide in `docs/`.
- **Acceptance criteria:** Guide references the real modules and tests.
- **Files/modules:** `docs/`.
- **Required tests:** none (docs).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P6-04 — Security monitoring
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `ci/security-monitoring`
- **Description:** Add periodic checks: no tracked secrets, dependency advisories,
  RLS/grant drift review.
- **Reason:** Keep the verified-strong posture from regressing.
- **Source:** audit §F, §C.
- **Dependencies:** KH-P2-01, KH-P2-02
- **Expected result:** Scheduled/again-checked security signals.
- **Acceptance criteria:** Secret scan + advisory review run on a schedule.
- **Files/modules:** `.github/workflows/**`, `SECURITY.md`.
- **Required tests:** the scans.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P6-05 — Dependency monitoring
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `ci/dependency-monitoring`
- **Description:** Confirm Dependabot coverage for pub and actions; resolve failing
  bumps promptly.
- **Reason:** A drifted lockfile can break OTA patching.
- **Source:** audit §E, §J (J14).
- **Dependencies:** KH-P2-04
- **Expected result:** Clean, triaged dependency flow.
- **Acceptance criteria:** No untriaged red dependency PR.
- **Files/modules:** `.github/dependabot.yml`.
- **Required tests:** CI on bump branches.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P6-06 — Technical debt tracking
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `docs/debt-tracking`
- **Description:** Keep the audit's debt register (§J) current; add new items with
  evidence as they appear.
- **Reason:** Debt is already catalogued; keep it live.
- **Source:** audit §J.
- **Dependencies:** none.
- **Expected result:** A maintained debt list.
- **Acceptance criteria:** Items carry evidence and status.
- **Files/modules:** `docs/project-audit-2026-12.md` or a dedicated register.
- **Required tests:** none (docs).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P6-07 — Engineering memory maintenance
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `docs/engineering-memory`
- **Description:** Keep `AGENTS.md`, `AGENT_PROMPT.md`, `docs/` and this roadmap in
  sync with the code as it changes.
- **Reason:** Docs and code must agree (Documentation policy).
- **Source:** AGENTS.md → Docs follow every change.
- **Dependencies:** none.
- **Expected result:** Memory stays accurate.
- **Acceptance criteria:** Each merged change updates the affected docs.
- **Files/modules:** `AGENTS.md`, `AGENT_PROMPT.md`, `docs/**`.
- **Required tests:** none (docs).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P6-08 — Automated regression prevention
- **Status:** NOT_STARTED
- **Priority:** P3
- **Branch:** `ci/regression-prevention`
- **Description:** Ensure every P0/P1 fix lands with a regression test that runs in
  CI.
- **Reason:** Fixes without tests can silently return.
- **Source:** audit §E, §L.
- **Dependencies:** KH-P1-02, KH-P1-03, KH-P6-01
- **Expected result:** A regression test behind each fixed defect.
- **Acceptance criteria:** New guards run in CI and fail on reintroduction.
- **Files/modules:** `test/`, `supabase/tests/`, `.github/workflows/ci.yml`.
- **Required tests:** the guards.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

### Phase 7 — Final Verification and Release Readiness

#### KH-P7-01 — Full regression testing
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `test/final-regression`
- **Description:** Run the full Flutter + SQL suite on the release candidate and
  record results.
- **Reason:** Prove nothing regressed across Phases 1–6.
- **Source:** audit §E, §L.
- **Dependencies:** all prior phases.
- **Expected result:** Green full suite with recorded evidence.
- **Acceptance criteria:** Every suite green; failures fixed or explicitly waived.
- **Files/modules:** — (verification).
- **Required tests:** `flutter test`, SQL suites.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P7-02 — Flutter analysis and testing
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `test/final-flutter`
- **Description:** `flutter analyze` + `flutter test` clean on CI.
- **Reason:** The verifier of record is CI, not this checkout.
- **Source:** audit §E.
- **Dependencies:** KH-P7-01
- **Expected result:** Analyze/test green in CI.
- **Acceptance criteria:** CI `verify` job green on the candidate.
- **Files/modules:** — (verification).
- **Required tests:** CI `verify`.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P7-03 — SQL testing
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `test/final-sql`
- **Description:** Run all `supabase/tests/*.sql` against an ephemeral DB in CI now
  that it is wired (KH-P1-03).
- **Reason:** Backend invariants are the product's foundation.
- **Source:** audit §E, §I.
- **Dependencies:** KH-P1-03, KH-P1-04, KH-P7-01
- **Expected result:** SQL job green on the candidate.
- **Acceptance criteria:** All 44 suites pass.
- **Files/modules:** `supabase/tests/**`.
- **Required tests:** the SQL job.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P7-04 — Android build verification
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `test/final-android-build`
- **Description:** Confirm the release build succeeds for both ABIs and signs with
  the release keystore (via CI).
- **Reason:** A green analysis does not prove the APK builds.
- **Source:** audit §E; AGENTS.md → releases.
- **Dependencies:** KH-P7-01
- **Expected result:** Both APKs build and are verified.
- **Acceptance criteria:** CI release path builds/signs without error.
- **Files/modules:** `.github/workflows/ci.yml`.
- **Required tests:** CI release job (dry where possible).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P7-05 — OTA verification
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `test/final-ota`
- **Description:** Confirm the release is a patchable OTA host and the gate still
  refuses a non-OTA catalog.
- **Reason:** The strict golden rule must hold at release.
- **Source:** audit §E; AGENTS.md → Strict Golden Rules.
- **Dependencies:** KH-P7-04
- **Expected result:** `OTA health: OK`; gate drill passes.
- **Acceptance criteria:** Host patchable; gate self-test green.
- **Files/modules:** `tool/check_ota_gate.sh`, `.github/workflows/ci.yml`.
- **Required tests:** OTA gate drill.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P7-06 — Security review
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `docs/final-security`
- **Description:** Re-check secrets, grants/RLS, RPC guards and the open low-severity
  findings (F2/F3/F7) before release.
- **Reason:** Keep the verified-strong posture.
- **Source:** audit §F.
- **Dependencies:** KH-P6-04
- **Expected result:** A recorded security sign-off.
- **Acceptance criteria:** No new exposure; findings triaged.
- **Files/modules:** `supabase/**`, `.github/workflows/**`, `SECURITY.md`.
- **Required tests:** secret scan; advisory review.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P7-07 — Performance review
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `docs/final-performance`
- **Description:** Compare measured startup/rebuild/network figures against the
  Phase 4 baseline.
- **Reason:** Confirm Phases 3–5 did not regress performance.
- **Source:** audit §G.
- **Dependencies:** KH-P4-01, KH-P4-02
- **Expected result:** Recorded before/after numbers.
- **Acceptance criteria:** No regression beyond the agreed budget.
- **Files/modules:** — (measurement).
- **Required tests:** profiling runs.
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

#### KH-P7-08 — Final release readiness assessment
- **Status:** NOT_STARTED
- **Priority:** P1
- **Branch:** `docs/release-readiness`
- **Description:** Summarize readiness: regression, analyze/test, SQL, build, OTA,
  security, performance; list any outstanding risk.
- **Reason:** A single go/no-go record for the owner.
- **Source:** audit §L, §E.
- **Dependencies:** KH-P7-01 … 07
- **Expected result:** A go/no-go recommendation with evidence.
- **Acceptance criteria:** Owner can decide on a release from the record alone;
  "What's New" notes prepared if a release is approved (never publish without them).
- **Files/modules:** `docs/`, `release_notes/` (only if a release is approved).
- **Required tests:** none (assessment).
- **Commits/PRs:** — · **Test results:** — · **Blockers:** — · **Completed:** —

---

## E. Dependency Map

Hard ordering constraints (a task must not start before its prerequisite):

```
KH-P0-01 ─► KH-P0-02 ─► KH-P0-05 ─► KH-P4-01 ─► KH-P4-03 ─► KH-P7-07
KH-P0-03 ─► KH-P0-04
KH-P1-02 ─► KH-P1-01                 (test before/with the fix)
KH-P2-01 ─► KH-P1-03 ─► KH-P1-04 ─► KH-P3-07
                        └─► KH-P3-08
                        └─► KH-P3-06 (verification support)
KH-P2-01 ─► KH-P2-02 ─► KH-P6-04
KH-P3-01 ─► KH-P3-02 ─► KH-P3-03 ─► KH-P3-04 ─► KH-P3-05
                                   └─► KH-P3-09 ─► KH-P5-05
                                   └─► KH-P5-06
KH-P3-03 ─► KH-P4-02 ─► KH-P7-07
KH-P3-09 ─► KH-P5-01 ─► (KH-P5-02, KH-P5-03, KH-P5-04)
KH-P2-04 ─► KH-P6-05
KH-P1-03 ─► KH-P6-01 ─► KH-P6-08
KH-P3-01 ─► KH-P6-02
All phases ─► KH-P7-01 ─► KH-P7-02 ─► KH-P7-04 ─► KH-P7-05 ─► KH-P7-08
                         └─► KH-P7-03
```

Explicit cross-cutting rules from the owner's directive:
- **Regression protection precedes risky refactoring** → KH-P3-01/KH-P1-02 before
  KH-P3-02/KH-P3-03.
- **SQL CI must be verified before relying on SQL results** → KH-P1-03/KH-P1-04
  before KH-P3-07/KH-P3-08/KH-P4-05.
- **Migration reproducibility is handled carefully before migration changes** →
  KH-P2-01 before any schema migration task.
- **Performance work uses measurements, not assumptions** → KH-P4-01/KH-P0-05
  before KH-P4-02/KH-P4-03.

---

## F. Preserved Systems (No-Action Register)

These are **explicitly not to be rebuilt**. No task in this roadmap touches them
except to extend a documented gap.

- Backend schema, RLS policies, and RPCs (extend via migration only).
- Notification switch mapping (`notification_pref_kind`).
- Points economy (`recompute_day_points`, `points_ledger`).
- OTA pipeline and its golden-rule drill (`tool/check_ota_gate.sh`).
- Dual-ABI release and mirror tiers.
- Device-local reminders (`ReminderService`).
- Single Mushaf reader and the account reading position.
- The single Supabase client.
- Shared UI engine: `KhatwaLoadGate`, `KhatwaSkeleton`, `KhatwaEmptyState`,
  `KhatwaDialogCard`, `KhatwaAvatar`/`KhatwaImage`, `KhatwaGroupAvatar`.
- `CodeTextInputFormatter` and the server-side code normalisation.
- Free-tier caching/bounding policy (network-first dynamic, cache-first personal).
- `notify_after_insert` (the *pattern* stays; only redundant manual pokes go).
- `tool/preflight.sh` and `tool/check_ota_gate.sh`.

Improvement tasks exist here **only** where the audit identified a concrete gap.

---

## G. Progress Log

Append one line per status change or merge. Never delete prior lines.

| Date | Task | From → To | Branch | Commit/PR | Evidence |
|---|---|---|---|---|---|
| 2026-12-14 | (roadmap created) | — | development/post-audit-roadmap | — | this file |

---

## H. Task Index

| ID | Title | Phase | Priority | Status |
|---|---|---|---|---|
| KH-P0-01 | Repository synchronization | 0 | P0 | NOT_STARTED |
| KH-P0-02 | Development branch setup | 0 | P0 | NOT_STARTED |
| KH-P0-03 | Branch isolation policy in AGENTS.md | 0 | P0 | NOT_STARTED |
| KH-P0-04 | Engineering governance policies | 0 | P0 | NOT_STARTED |
| KH-P0-05 | Baseline verification | 0 | P0 | NOT_STARTED |
| KH-P1-01 | Fix `referral_joined` rendering | 1 | P0 | NOT_STARTED |
| KH-P1-02 | Referral notification regression test | 1 | P0 | NOT_STARTED |
| KH-P1-03 | Integrate SQL suites into CI | 1 | P0 | NOT_STARTED |
| KH-P1-04 | SQL failures block approval | 1 | P0 | NOT_STARTED |
| KH-P2-01 | Reproducible migration management | 2 | P1 | NOT_STARTED |
| KH-P2-02 | `supabase/config.toml` | 2 | P1 | NOT_STARTED |
| KH-P2-03 | Documentation corrections | 2 | P1 | NOT_STARTED |
| KH-P2-04 | Triage red Dependabot PRs | 2 | P1 | NOT_STARTED |
| KH-P3-01 | Architecture enforcement test | 3 | P2 | NOT_STARTED |
| KH-P3-02 | UI-to-data dependency violations | 3 | P2 | NOT_STARTED |
| KH-P3-03 | Decompose oversized screens | 3 | P2 | NOT_STARTED |
| KH-P3-04 | Duplicate helper consolidation | 3 | P2 | NOT_STARTED |
| KH-P3-05 | Unused FeatureFlags / dead code | 3 | P2 | NOT_STARTED |
| KH-P3-06 | Error handling improvements | 3 | P2 | NOT_STARTED |
| KH-P3-07 | Duplicate notification invocations | 3 | P2 | NOT_STARTED |
| KH-P3-08 | Foreign key correction | 3 | P2 | NOT_STARTED |
| KH-P3-09 | Token and string consistency | 3 | P2 | NOT_STARTED |
| KH-P4-01 | Startup performance | 4 | P3 | NOT_STARTED |
| KH-P4-02 | Widget rebuild optimization | 4 | P3 | NOT_STARTED |
| KH-P4-03 | Memory usage | 4 | P3 | NOT_STARTED |
| KH-P4-04 | Network efficiency | 4 | P3 | NOT_STARTED |
| KH-P4-05 | Database query efficiency | 4 | P3 | NOT_STARTED |
| KH-P4-06 | Offline behavior | 4 | P3 | NOT_STARTED |
| KH-P4-07 | Failure scenario testing | 4 | P3 | NOT_STARTED |
| KH-P4-08 | Free-tier resource optimization | 4 | P3 | NOT_STARTED |
| KH-P5-01 | Design consistency | 5 | P3 | NOT_STARTED |
| KH-P5-02 | Accessibility | 5 | P3 | NOT_STARTED |
| KH-P5-03 | Animations and interactions | 5 | P3 | NOT_STARTED |
| KH-P5-04 | Responsive layouts | 5 | P3 | NOT_STARTED |
| KH-P5-05 | Dark and light themes | 5 | P3 | NOT_STARTED |
| KH-P5-06 | Loading, empty, and error states | 5 | P3 | NOT_STARTED |
| KH-P6-01 | Automated quality auditing | 6 | P3 | NOT_STARTED |
| KH-P6-02 | Architecture enforcement | 6 | P3 | NOT_STARTED |
| KH-P6-03 | Change impact analysis | 6 | P3 | NOT_STARTED |
| KH-P6-04 | Security monitoring | 6 | P3 | NOT_STARTED |
| KH-P6-05 | Dependency monitoring | 6 | P3 | NOT_STARTED |
| KH-P6-06 | Technical debt tracking | 6 | P3 | NOT_STARTED |
| KH-P6-07 | Engineering memory maintenance | 6 | P3 | NOT_STARTED |
| KH-P6-08 | Automated regression prevention | 6 | P3 | NOT_STARTED |
| KH-P7-01 | Full regression testing | 7 | P1 | NOT_STARTED |
| KH-P7-02 | Flutter analysis and testing | 7 | P1 | NOT_STARTED |
| KH-P7-03 | SQL testing | 7 | P1 | NOT_STARTED |
| KH-P7-04 | Android build verification | 7 | P1 | NOT_STARTED |
| KH-P7-05 | OTA verification | 7 | P1 | NOT_STARTED |
| KH-P7-06 | Security review | 7 | P1 | NOT_STARTED |
| KH-P7-07 | Performance review | 7 | P1 | NOT_STARTED |
| KH-P7-08 | Final release readiness assessment | 7 | P1 | NOT_STARTED |
