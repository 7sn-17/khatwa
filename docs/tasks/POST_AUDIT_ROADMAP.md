# POST_AUDIT_ROADMAP.md — Khatwa post-audit development tracker

> **Purpose.** The dedicated execution checklist and progress tracker for every
> improvement agreed after the December 2026 project audit. It is kept
> **independent of `tasks.md`** (which holds the historical, pre-audit build
> sequence). This file is the single, traceable memory for post-audit work.
>
> **This is a plan, not authorization to execute it.** No task may begin without
> the owner approving the phase. Adding a task is not doing it; a task is
> `COMPLETED` only when its acceptance criteria are met and the evidence is
> recorded on the task itself.

**Revision:** 4 (2026-12-15b) — governance update: the **design-preservation
rule** is removed and replaced by OpenCode's **design authority**, and the
**database change approval** gate is replaced by **database engineering
authority** with ten mandatory safeguards (§B.3). Revision 3 (2026-12-15) was
reconciled with `origin/main` @ `5f8a1ee`: KH-P1-01 is already fixed on main
(`fc811b8`), the audit is annotated as a `0cd7300` snapshot, KH-P1-03 is
strengthened (db start/snapshot, disposable-only), the owner's P0.5 decisions are
recorded (measurable criteria, P3 tasks), and P2 hygiene is applied. Revision 2
was 2026-12-14 (task fields, Phase 1 dependency, free-tier rules); revision 1 was
2026-12-14.

---

## A. Project Overview

| Field | Value |
|---|---|
| Project | **KHATWA** (خطوة) — daily group Quran wird (Android, Arabic-first, free tier) |
| Repository | `https://github.com/7sn-17/khatwa` (public) |
| Stable branch | `main` (production; never developed on directly) |
| Development branch | `development/post-audit-roadmap` (planning); this revision lives on `docs/post-audit-reconciliation`, cut from `origin/main` @ `5f8a1ee` (8 commits ahead of the 2026-12-14 base `720e921`) |
| Reference audit | `docs/project-audit-2026-12.md` |
| Governance | `AGENTS.md` → *Repository & branches* (Branch isolation / Validation / Documentation policies) |
| Supabase project | `nauuumdjpdqnqgcdtwkb` (`eu-central-1`) |
| Firebase project | `khatwa-quran` (FCM / Analytics / Crashlytics only) |
| Current app version | `1.0.4+11` (`pubspec.yaml`) |
| Total phases | 8 (Phase 0 … Phase 7) |
| Total tasks | 55 (KH-P3-10/11/12 added by owner decision, 2026-12-15) |

### Purpose of this roadmap
Turn the audit's verified findings into a small number of **ordered, testable,
owner-approved** changes, without rebuilding anything that already works. Every
task traces to a concrete audit finding; nothing here is invented.

### Status legend

| Status | Meaning |
|---|---|
| `NOT_STARTED` | No work performed. |
| `IN_PROGRESS` | Work underway on its branch. |
| `BLOCKED` | Cannot proceed; the blocker is named on the task. |
| `REVIEW_REQUIRED` | Work/evidence exists; owner review or approval is outstanding. |
| `COMPLETED` | All acceptance criteria demonstrably met; evidence recorded. |
| `CANCELLED` | Deliberately dropped; the reason is recorded. |

### How to read a task
Every task carries: **Phase · Priority · Status**, a suggested **Branch**,
**Description**, **Reason**, **Audit ref** (the report section that justifies it),
**Dependencies**, **Expected result**, **Acceptance criteria**,
**Files/components**, **Required tests**, **Risks & safeguards**, and an
**Evidence** tracker (`commits/PRs`, `tests`, `blockers`, `completed`). Update only
the Evidence line and the status as work moves — never erase prior entries.
Tasks with no **Resource impact** line are documentation, UI, or tooling only and
have no measurable effect on free-tier consumption.

---

## B. Global Development Rules

### B.1 Branch, review and safety rules

These apply to **every** task in this roadmap.

1. **Never develop directly on `main`.**
2. **Use isolated branches for all development** (`fix/…`, `feature/…`,
   `improve/…`, `test/…`, `ci/…`, `docs/…`), branched from the latest verified
   `origin/main` or an approved base.
3. **Open a Pull Request for review** — never push development work to `main`.
4. **Require explicit owner approval before merging.** Never auto-merge, even
   when CI is green.
5. **Preserve existing functionality**; no task may regress a working feature.
6. **Extend existing systems rather than rebuilding them** (see §G).
7. **Test every meaningful change**; add a regression test for every fixed defect.
8. **Update project documentation and engineering memory** in the same change
   (`AGENTS.md` rules; `docs/`; this file; `tasks.md` where appropriate).
9. **Never expose secrets**; never print secret values. A destructive database
   operation follows the safeguards in §B.3 — a safe, verifiable, reversible
   strategy, never a silent drop.
10. **No deployment, release, version promotion or `main` merge without explicit
    owner approval.** A green CI run is not permission to release or merge.
    Routine **database engineering is not gated here** — creating and applying
    migrations is engineering work done under the authority and safeguards in
    §B.3.

### B.2 Free-tier resource governance (permanent constraint)

The product is **free-tier only**. Every task must keep consumption within the
free tier wherever technically possible, and must not introduce paid services
without explicit owner approval.

**Supabase — watch:** database reads/writes, query frequency and efficiency,
Realtime subscriptions, Edge Function invocations, duplicate notification
triggers, storage and bandwidth, cron jobs, connection usage, caching/bounded
retrieval, logging overhead.

**Firebase — watch:** FCM message volume, Analytics event volume, Crashlytics
reporting overhead, and any additional Firebase service a task might propose.

**Mandatory rules for every task:**
1. **Measure or estimate** the resource impact before a change that could
   materially increase consumption.
2. **Reuse existing services and architecture**; prefer the efficient path.
3. **No paid service or plan** without explicit owner approval.
4. **No new recurring consumption** without a justified technical need.
5. **Never sacrifice essential functionality** merely to reduce cost.
6. **Record the impact** in the task's *Resource impact* line.
7. **No monitoring service added "just to monitor"** — prefer repo scripts,
   tests and existing GitHub capabilities (see Phase 6).

**Known concrete safeguards to protect (do not regress):** no polling; no
`select('*')`; bounded/paged reads; one size-gated Realtime channel; the
statement-level `notify_after_insert` poke (and removal of the *redundant* manual
pokes in KH-P3-07); a bounded notification dispatch (every 15 min, not per-row);
catalog mirrors that never copy APK/`.fptc` binaries through Supabase; a 10-day
notification-log retention.

### B.3 Database engineering authority (supersedes the former approval gate)

**The earlier rule required explicit owner approval for every change to the live
database. That gate is removed (owner, 2026-12-15b).** It was written on
2026-12-15 and is kept here as history; it no longer applies.

Database engineering is an ordinary engineering responsibility of an authorized
task. OpenCode independently **creates and modifies migration files**, applies
them to a development, test or the intended production database, and creates or
changes **tables, columns, indexes, constraints, triggers, RPCs, RLS policies
and grants**; it then **runs the database tests** and verifies that the schema,
the migrations, the tests and the application code agree. **Do not request owner
approval for a routine migration or database operation.**

The safeguards are mandatory and are the conditions of that authority, not a
reason to ask:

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
    consistent.

This authority is **about database work only**. Approval rules that govern other
things still stand: releases, publishing and version promotion (§B.1 rule 10 and
the Phase 7 *Release law*), paid services and recurring consumption (§B.2),
repository/branch-protection settings (§B.1), and dependency changes
(`AGENTS.md` → *Dependency governance*).

---

## C. Complete Development Roadmap

Phases run **in order**. A task may not start before every task it depends on is
`COMPLETED` (or explicitly waived by the owner). Per-task detail is in §D.

| Phase | Title | Tasks | Gate to leave the phase |
|---|---|---|---|
| 0 | Preparation and Governance | KH-P0-01 … 05 | Repo synced, branch isolated, policies written, baseline recorded |
| 1 | P0 Critical Fixes | KH-P1-01 … 04 | KH-P1-01 is fixed on `main` (`fc811b8`); the gate can only pass through KH-P1-02 (regression test) + KH-P1-03/04 (SQL in CI; merge-blocking needs owner-configured branch protection) |
| 2 | P1 Backend Reliability | KH-P2-01 … 04 | Production migration history reproducible; config committed; docs corrected; Deps triaged |
| 3 | P2 Architectural Improvements | KH-P3-01 … 12 | Boundary enforced; screens split; duplicates/dead code removed; low-risk grants/typedef/docs done |
| 4 | Performance and Stability | KH-P4-01 … 08 | Measured baseline; no free-tier regression; failures/offline verified |
| 5 | UI/UX Improvements | KH-P5-01 … 06 | Consistency/a11y/states verified with visual evidence; identity kept |
| 6 | Continuous Engineering Intelligence | KH-P6-01 … 08 | Repo-based quality/security/debt signals live (no new paid service) |
| 7 | Final Verification and Release Readiness | KH-P7-01 … 08 | Full regression + analyze/test + SQL + build + OTA + security reviewed |

---

## D. Task Detail

### Phase 0 — Preparation and Governance

#### KH-P0-01 — Repository synchronization
- **Phase:** 0 · **Priority:** P0 · **Status:** COMPLETED
- **Branch:** development/post-audit-roadmap
- **Description:** Confirm the local checkout matches the latest verified
  `origin/main`; record branch, HEAD, working-tree state and the local/remote
  relationship. Preserve any untracked user work.
- **Reason:** Development must start from the correct, current base.
- **Audit ref:** audit §0; AGENTS.md → Repository & branches.
- **Dependencies:** none
- **Expected result:** A recorded diff between local and `origin/main`; base known.
- **Acceptance criteria:** `origin/main` recorded; tree clean except intended
  artifacts; no change discarded.
- **Files/components:** — (inspection).
- **Required tests:** none (inspection).
- **Risks & safeguards:** Low. Local `main` left at `0cd7300` (one commit behind
  `origin/main`); not force-updated by design; the dev branch is based on
  `origin/main` directly.
- **Evidence:** commits/PRs: `git rev-parse origin/main` = `720e921`; local was
  `0cd7300` (1 behind) · tests: n/a · blockers: none · completed: 2026-12-14.

#### KH-P0-02 — Development branch setup
- **Phase:** 0 · **Priority:** P0 · **Status:** COMPLETED
- **Branch:** development/post-audit-roadmap
- **Description:** Create/verify `development/post-audit-roadmap` from the latest
  verified `origin/main`, not a stale local commit.
- **Reason:** Isolation from `main` before any change.
- **Audit ref:** owner directive; AGENTS.md → Branch isolation policy.
- **Dependencies:** KH-P0-01
- **Expected result:** Branch exists, based on `origin/main`, pushed.
- **Acceptance criteria:** `git merge-base <branch> origin/main` == `origin/main`;
  remote branch created without overwriting an existing one.
- **Files/components:** — (git).
- **Required tests:** none (git inspection).
- **Risks & safeguards:** Low. Branch created only after confirming no remote
  `development/*` existed.
- **Evidence:** commits/PRs: branch pushed, commit `e15e7bf`; remote
  `origin/development/post-audit-roadmap` = `e15e7bf` · tests: n/a · blockers:
  none · completed: 2026-12-14.

#### KH-P0-03 — Branch isolation policy in AGENTS.md
- **Phase:** 0 · **Priority:** P0 · **Status:** COMPLETED
- **Branch:** development/post-audit-roadmap
- **Description:** Record the permanent branch-isolation policy (12 rules) in the
  existing `AGENTS.md` section.
- **Reason:** Governance must be explicit and durable.
- **Audit ref:** owner directive.
- **Dependencies:** none
- **Expected result:** Policy present in `AGENTS.md` → *Repository & branches*.
- **Acceptance criteria:** Rules 1–12 present; prohibited `main` operations named.
- **Files/components:** `AGENTS.md`.
- **Required tests:** none (docs).
- **Risks & safeguards:** Documentation only; no source touched.
- **Evidence:** commits/PRs: `e15e7bf` (+49 lines in `AGENTS.md`) · tests: n/a ·
  blockers: none · completed: 2026-12-14.

#### KH-P0-04 — Engineering governance (validation & documentation policies)
- **Phase:** 0 · **Priority:** P0 · **Status:** COMPLETED
- **Branch:** development/post-audit-roadmap
- **Description:** Add the permanent Validation and Documentation policies.
- **Reason:** Every change needs a consistent pre-review and docs standard.
- **Audit ref:** owner directive.
- **Dependencies:** KH-P0-03
- **Expected result:** Both policies written beside the branch policy.
- **Acceptance criteria:** Policies name tests, analysis, format, full-diff review,
  secret check, CI result, and doc updates.
- **Files/components:** `AGENTS.md`.
- **Required tests:** none (docs).
- **Risks & safeguards:** Documentation only.
- **Evidence:** commits/PRs: `e15e7bf` · tests: n/a · blockers: none ·
  completed: 2026-12-14.

#### KH-P0-05 — Baseline verification (toolchain inventory)
- **Phase:** 0 · **Priority:** P0 · **Status:** COMPLETED
- **Branch:** development/post-audit-roadmap
- **Description:** Inspect the available toolchain and record which checks can and
  cannot run in this checkout; run only safe, non-destructive checks.
- **Reason:** Honest baselines prevent claiming unexecuted tests passed.
- **Audit ref:** AGENTS.md → Environment reality; audit §0.
- **Dependencies:** KH-P0-02
- **Expected result:** A recorded list of available/missing tools and the checks run.
- **Acceptance criteria:** `dart format` check and `tool/preflight.sh` run;
  missing SDKs named; no dependency installed.
- **Files/components:** `tool/preflight.sh`.
- **Required tests:** `bash tool/preflight.sh`; `dart format --output=none
  --set-exit-if-changed lib test`.
- **Risks & safeguards:** Low. Only read-only checks; nothing installed/upgraded.
- **Evidence:** commits/PRs: n/a · tests: preflight **exit 0**; `dart format`
  **"271 files (0 changed)" exit 0**; present: Dart 3.14.3, Node v26.13.1,
  gh 2.106.0, git, npm; **missing: Flutter, Android SDK, Java, psql, Supabase CLI,
  Python3** · blockers: none · completed: 2026-12-14.

> **Phase 0 note.** The five preparation tasks are complete against Git/command
> evidence. The phase as a whole remains `REVIEW_REQUIRED` until the owner approves
> this corrected roadmap and authorises Phase 1.

### Phase 1 — P0 Critical Fixes

#### KH-P1-01 — Fix `referral_joined` notification rendering
- **Phase:** 1 · **Priority:** P0 · **Status:** COMPLETED
- **Branch:** `fix/referral-joined-render`
- **Description:** Add the missing render case for the `referral_joined`
  notification kind in `send-notifications` so an accepted invitation no longer
  lands as an empty «خطوة» row.
- **Reason:** Confirmed user-visible defect: the kind is allowed by the DB CHECK
  and is enqueued, but the render switch has no case, so the title defaults to
  «خطوة» and the body is empty.
- **Audit ref:** §F (F1), §J (J1), §L (P0-1), §K.
- **Dependencies:** KH-P1-02 (test first).
- **Expected result:** An accepted invite produces the intended Arabic invitation
  message (inviter and invitee), never an empty row.
- **Acceptance criteria:** A `case "referral_joined"` exists; rendered title/body
  are non-empty and correct; no other kind changes behaviour.
- **Files/components:** `supabase/functions/send-notifications/index.ts`.
- **Required tests:** the render test from KH-P1-02.
- **Risks & safeguards:** Low. Change is additive (one case). Do not alter the FSI/
  PDI isolation or any other kind. No new Edge invocations (render only).
- **Resource impact:** None — same number of invocations; only the rendered text
  changes.
- **Evidence:** commits/PRs: `fc811b8` ("fix(groups,referrals,mushaf): audit batch …") · files: `supabase/functions/send-notifications/index.ts`, `case "referral_joined"`, lines 334–347 · tests: none yet — the regression test is `KH-P1-02` · blockers: none · completed: 2026-12-15 (already on `main`).
- **Correction (2026-12-15):** `fc811b8` introduced a bug — the two `body`
  `fill()` calls in the case omitted the row context (`fill(template)` instead of
  `fill(template, d)`), and both templates carry `{points}`, so every role threw
  (`"points" in undefined`) and the notification never sent. Corrected in
  `e558e40`; locked by the KH-P1-02 test.

#### KH-P1-02 — Regression tests for the referral notification
- **Phase:** 1 · **Priority:** P0 · **Status:** COMPLETED
- **Branch:** `fix/KH-P1-01-02-referral`
- **Description:** Add a regression test that fails if `referral_joined` renders
  empty and passes once fixed; cover every kind the DB CHECK allows.
- **Reason:** The defect existed silently; a test prevents recurrence.
- **Audit ref:** §F (F1), §E.
- **Dependencies:** none (can precede the fix).
- **Expected result:** A test covering the render switch for all allowed kinds,
  including `referral_joined`.
- **Acceptance criteria:** The test fails on current code and passes after the fix;
  it runs in CI.
- **Files/components:** `supabase/functions/send-notifications/` tests; and/or
  `supabase/tests/`.
- **Required tests:** the new test itself.
- **Risks & safeguards:** Low. Keep the test independent of production data.
- **Evidence:** commits/PRs: `38e0a2d` · tests:
  `supabase/functions/send-notifications/render_test.mjs` (Node's built-in
  runner; run in CI's `verify` job) · blockers: none · completed: 2026-12-15.

#### KH-P1-03 — Ephemeral SQL test database + CI harness
- **Phase:** 1 · **Priority:** P0 · **Status:** IN_PROGRESS (local harness
  landed; the CI job is the remaining half)
- **Branch:** `test/supabase-isolated-verification` (harness) → `ci/sql-tests` (CI job)
- **Description:** Add a CI job that stands up a **disposable, Supabase-equivalent**
  Postgres — the `auth` schema with `auth.users` (and `auth.jwt()`), the `anon` /
  `authenticated` / `service_role` roles, the `request.jwt.claims` setting and
  `gen_random_uuid` — loads the schema via `supabase db start` (the local
  Supabase stack) **or** a committed schema-only snapshot, and runs all 44
  `supabase/tests/*.sql` suites against it. The database is throwaway and is the
  **only** DB the suites touch in CI: **disposable DB only; validate
  `DATABASE_URL` and refuse any non-disposable host; never production.**
- **Reason:** 44 suites exist and none runs automatically; backend invariants can
  regress undetected.
- **Audit ref:** §E (gap), §J (J2), §K.
- **Dependencies:** KH-P0-05.
- **Expected result:** A green CI job that runs the suites against a fresh,
  disposable, Supabase-equivalent DB.
- **Acceptance criteria:** The job builds the schema via `supabase db start` **or** a committed
  **schema-only** snapshot (applying raw migrations to a bare Postgres does not
  work: they reference `pg_cron`, `pg_net`, the `auth` schema and the
  `supabase_realtime` publication); every suite runs isolated (each against its
  own fresh/reset database, or on one disposable DB only after proving the suites
  are order-independent — they are non-transactional and mutate data); the job
  fails when any suite fails; **disposable DB only — validate `DATABASE_URL` and
  refuse any non-disposable host; never production; no secret and no production
  connection is used.**
- **Files/components:** `.github/workflows/ci.yml`; a DB bootstrap (Supabase CLI
  `db start`, or a script that creates the `auth` schema/roles) or a committed
  schema-only `supabase/schema.sql` baseline; optionally `supabase/config.toml`.
- **Required tests:** the CI job itself plus a negative drill (a deliberately
  broken suite turns it red).
- **Risks & safeguards:**
  - **Dependency-conflict resolution (owner, 2026-12-14).** This task deliberately
    does **not** depend on KH-P2-01. The CI baseline is a *disposable* DB built
    from the repo; it is independent of *production* migration-history
    reconciliation. If the 93 migrations do not replay cleanly in filename order
    (audit §I/I1), commit a schema snapshot as the CI baseline and record the
    discrepancy as input to KH-P2-01 — do not block Phase 1 on production
    reconciliation.
  - **Schema-snapshot safeguards.** Any committed snapshot is **schema only** — no
    production user data, credentials, API keys or secrets; generated reproducibly
    from the repository migrations (or a disposable DB built from them); it must
    **not** require modifying the production database; it is a **temporary CI
    baseline only** and does **not** replace KH-P2-01's reproducible-migration work.
  - **Test isolation (verified 2026-12-15).** The suites are integration tests: no
    `BEGIN`/`ROLLBACK`, they `insert`/`delete`/`update` real rows, create
    `auth.users`, and `SET ROLE`. One file (`batch_7_suggestions.sql`) has two
    unconditional `delete from` statements (`suggestion_likes` and `suggestions`).
    They must therefore run only against a disposable database, isolated per file
    (or order-independence proven), and **never** against production.
- **Resource impact:** None against Supabase. The DB is local/ephemeral in
  GitHub Actions; it never touches the production project.
- **Evidence:** commits/PRs: this branch · tests: `tool/sql_tests_isolated.sh`
  built a disposable local Postgres and replayed **102/102** migrations cleanly
  (four focused replay defects fixed — see the harness README), then ran **49**
  suites each against its own fresh copy: **47 green, 86 explicit checks
  passing and 0 failing**; the two exceptions (`phase_6_khatmah`,
  `stage_d3_tiers_ranking`) are pre-existing stale suites, documented in
  `supabase/tests/harness/README.md`, not skipped. The resulting schema matches
  production on every aggregate measured (47 tables / 204 functions / 12
  policies / 0 tables without RLS) plus each new object. · blockers: the **CI
  job** is not added yet — it needs a `postgres` service container (the harness
  is proven locally but has not been wired into `.github/workflows`). · **still
  open**: wire the harness into CI; refresh the two stale suites.

#### KH-P1-04 — SQL failures gate review (CI report vs merge-blocking)
- **Phase:** 1 · **Priority:** P0 · **Status:** NOT_STARTED
- **Branch:** `ci/sql-tests`
- **Description:** Make SQL failures a visible, named check. **CI reporting a failed
  test** and **GitHub branch protection/required checks blocking a merge** are two
  different things: CI reports today; blocking a merge needs required checks, which
  are **currently unconfigured** and must **not** be enabled in this phase.
- **Reason:** A suite nobody must pass provides no protection — but the roadmap
  must not claim enforcement it has not configured.
- **Audit ref:** §E, §L (P0-2).
- **Dependencies:** KH-P1-03
- **Expected result:** A red SQL job is clearly visible; once the owner configures
  required checks it blocks the PR. Until then it reports failure without implying
  automatic enforcement.
- **Acceptance criteria:** The SQL job is a distinct, named check; the PR template
  and this roadmap state that a red check **reports** failure and that
  merge-blocking requires owner-configured required checks; **no claim of automatic
  blocking is made** before enforcement exists.
- **Files/components:** `.github/workflows/ci.yml`; PR template; repository
  settings (owner only).
- **Required tests:** negative drill.
- **Risks & safeguards:** Enabling branch protection / required checks / rulesets
  is a **repository-settings change requiring explicit owner approval** and is out
  of scope for this phase; it must not lock out the owner. Status today:
  **unconfigured**.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

### Phase 2 — P1 Backend Reliability

#### KH-P2-01 — Reproducible Supabase migration management
- **Phase:** 2 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `improve/migrations-reproducible`
- **Description:** Reconcile the repo migrations with the live
  `supabase_migrations.schema_migrations`; snapshot the live schema into a
  baseline; adopt `supabase db push` for future work.
- **Reason:** Migrations were applied via MCP `execute_sql`, so history is not
  authoritative and applied order ≠ filename order.
- **Audit ref:** §I (I1), §J (J3).
- **Dependencies:** none
- **Expected result:** A fresh environment reproduces the schema from the repo;
  the history table matches the repo.
- **Acceptance criteria:** Baseline + config committed; a scratch apply succeeds;
  **no production change** without a reviewed migration.
- **Files/components:** `supabase/migrations/`, `supabase/README.md`.
- **Required tests:** apply on a scratch DB; SQL suites (once KH-P1-03 lands).
- **Risks & safeguards:** Highest-risk task — touches production migration history.
  Do all reconciliation on a **scratch/branch** database first; never rewrite
  applied history on production; every change reviewed and owner-approved.
- **Resource impact:** Branch DB compute is transient; no new recurring cost.
  Adopting `db push` reduces drift risk without adding services.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P2-02 — `supabase/config.toml`
- **Phase:** 2 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `improve/supabase-config`
- **Description:** Add a committed `supabase/config.toml` recording function
  settings (especially `verify_jwt`) so repo and deployed config cannot drift.
- **Reason:** No config file exists; `send-notifications` JWT state lives only in
  the deployment.
- **Audit ref:** §F (F6), §I (I1), §J (J3).
- **Dependencies:** none
- **Expected result:** Function configuration is versioned.
- **Acceptance criteria:** `verify_jwt` per function declared and documented.
- **Files/components:** `supabase/config.toml`, `supabase/README.md`.
- **Required tests:** config load / deploy dry-run where possible.
- **Risks & safeguards:** Declares config only; **changing deployed JWT behaviour
  is out of scope** here and needs owner approval if proposed later.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P2-03 — Documentation corrections
- **Phase:** 2 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `docs/correct-drift`
- **Description:** Correct doc-vs-code drift: README "six-character" code → four
  and version; PRD §12/§18 (removed server reminders, once-a-day nudge,
  100-point freeze, 4-char codes); AGENTS "two jobs/day" → six; the stale
  `tasks.md` 1.2.x/1.3.0 history; `docs/SETUP.md`; a "superseded" banner on
  `docs/phase-4-*.md`.
- **Reason:** Public and internal docs contradict the shipped code.
- **Audit ref:** §J (J4), §K table.
- **Dependencies:** none.
- **Expected result:** Docs agree with code; history preserved with notes.
- **Acceptance criteria:** Each listed discrepancy corrected or marked superseded;
  no historical decision silently rewritten.
- **Files/components:** `README.md`, `README.ar.md`, `PRD.md`, `AGENTS.md`,
  `tasks.md`, `docs/SETUP.md`, `docs/phase-4-points-bids-freeze.md`.
- **Required tests:** none (docs review).
- **Risks & safeguards:** Preserve historical decisions; explain changes rather
  than overwrite them.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P2-04 — Triage the three red Dependabot PRs
- **Phase:** 2 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `ci/dependabot-triage`
- **Description:** Investigate PRs #9 (`actions/cache` 4→6), #10
  (`cached_network_image` 4.1.1), #11 (`flutter_patcher` 1.1.4); merge with a
  lockfile refresh or close with a recorded reason.
- **Reason:** Three bump PRs fail CI; dependencies must not drift silently.
- **Audit ref:** §E, §J (J14).
- **Dependencies:** none.
- **Expected result:** Each PR resolved (merged after green, or closed with why).
- **Acceptance criteria:** No untriaged red dependency PR remains.
- **Files/components:** `pubspec.yaml`, `pubspec.lock`, `.github/workflows/*`.
- **Required tests:** CI on each branch.
- **Risks & safeguards:** `flutter_patcher` is pinned exactly for OTA patching —
  **do not bump it** without re-verifying a patchable host (golden rule). A drifted
  plugin is what caused `PATCH_NATIVE_CHANGE` before.
- **Resource impact:** None.
- **Evidence:** commits/PRs: #9, #10, #11 · tests: — · blockers: — · completed: —.

### Phase 3 — P2 Architectural Improvements

#### KH-P3-01 — Architecture enforcement test
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `test/layer-boundary`
- **Description:** Add a test/lint that fails when `lib/ui/**` imports `data/**` or
  `supabase_flutter`, allow-listing `lib/ui/models/ui_mappers.dart`.
- **Reason:** The `ui → logic → data` rule is documentation-only.
- **Audit ref:** §D, §J (J6).
- **Dependencies:** none
- **Expected result:** A green test that guards the boundary.
- **Acceptance criteria:** The test fails on a deliberate violation and passes on
  current code (with the allow-list).
- **Files/components:** `test/` (new); `analysis_options.yaml` if a lint.
- **Required tests:** the guard test itself.
- **Risks & safeguards:** Keep the allow-list minimal and documented; do not
  weaken the rule to make it pass.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-02 — UI-to-data dependency violations
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `improve/ui-data-boundary`
- **Description:** Move the 13 `lib/ui` files that import `data/`, and the 7 screens
  that call `*RepositoryProvider` directly, behind `logic/` controllers.
- **Reason:** Changing the backend currently reshapes screens.
- **Audit ref:** §D, §J (J6).
- **Dependencies:** KH-P3-01
- **Expected result:** `lib/ui` reaches data only through logic.
- **Acceptance criteria:** KH-P3-01 stays green without expanding the allow-list
  beyond the sanctioned mapper; no behaviour change.
- **Files/components:** `lib/ui/screens/**`, `lib/ui/models/ui_mappers.dart`,
  `lib/logic/providers/**`.
- **Required tests:** existing widget/controller tests; KH-P3-01.
- **Risks & safeguards:** Pure refactor — do it incrementally (file by file) with
  tests green after each step; no logic changes in the same commit.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-03 — Decompose the three oversized screens
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `improve/split-god-screens`
- **Description:** Split `group_screen.dart` (5,609), `admin_settings_screen.dart`
  (5,572) and `wird_screen.dart` (4,600) along their existing private widgets.
- **Reason:** One `setState` rebuilds huge subtrees; no screen tests; hard to
  change safely.
- **Audit ref:** §D, §G, §J (J5).
- **Dependencies:** KH-P3-01.
- **Expected result:** Smaller, testable screen + widget files; no behaviour change.
- **Acceptance criteria:** Visual/behaviour parity verified; each split file has a
  focused widget test.
- **Files/components:** `lib/ui/screens/group/`, `admin_settings/`, `wird/`.
- **Required tests:** new widget tests for the split screens, a router-redirect
  test, and repository tests for the moved calls; existing suite green.
- **Risks & safeguards:** Highest-churn refactor — split one screen per PR, add the
  widget test **before** moving code, and capture before/after screenshots
  (Phase 5 evidence standard) to prove no visual change.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-04 — Duplicate helper consolidation
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `improve/dedupe-helpers`
- **Description:** Consolidate `_firstString`/`_firstInt`/`_firstBool`, `_joinError`,
  the five `GroupError → sentence` switches, and the two
  `showKhatwaSheet`/`showKhatwaConfirm` implementations.
- **Reason:** Byte-identical copies invite divergence.
- **Audit ref:** §D, §J (J8).
- **Dependencies:** KH-P3-03 (after the split, to avoid churn).
- **Expected result:** One implementation per concern.
- **Acceptance criteria:** No behaviour change; duplicates removed.
- **Files/components:** `lib/features/updates/domain/*`, `lib/ui/screens/**`,
  `lib/ui/widgets/navigation_and_feedback.dart`.
- **Required tests:** existing suites green.
- **Risks & safeguards:** Keep the canonical implementation's exact behaviour and
  copy; verify the shared sheet still matches the documented design.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-05 — Unused FeatureFlags / dead code
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `improve/dead-code`
- **Description:** Decide `FeatureFlags` (unreferenced) and other dead code
  (`design/sheets.dart`, `day_night_switch.dart`, `nav_icons.dart`,
  `group_member.dart`, unused `MemberAvatar`/`HeroCard`/`SectionTitle`/
  `SettingsRow`): wire it or remove it.
- **Reason:** Dead mechanisms mislead and drift.
- **Audit ref:** §D, §J (J9), §G.
- **Dependencies:** KH-P3-04
- **Expected result:** Either the flags gate real screens or they and the dead
  widgets are gone.
- **Acceptance criteria:** No unreferenced production file remains; `AGENTS.md`
  updated if the FeatureFlags pattern is dropped.
- **Files/components:** `lib/core/config/feature_flags.dart`, `lib/ui/widgets/**`.
- **Required tests:** existing suites green.
- **Risks & safeguards:** Verify "unreferenced" by grep before deleting; keep
  `AGENTS.md`'s stated pattern consistent with what remains.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-06 — Error handling improvements
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `improve/error-handling`
- **Description:** Narrow the 134 broad `on Object` clauses to `Exception`, and
  route unexpected failures through the one existing reporting path.
- **Reason:** Catching `Object` swallows programming `Error`s; failures can render
  as success.
- **Audit ref:** §D, §J (J10).
- **Dependencies:** none.
- **Expected result:** Offline fallbacks kept; genuine bugs surface.
- **Acceptance criteria:** Broad `on Object` catches reduced to deliberate,
  commented cases; a test covers unexpected-failure reporting.
- **Files/components:** `lib/logic/**`, `lib/core/**`, `lib/features/**`.
- **Required tests:** existing suites + a new reporting test.
- **Risks & safeguards:** Do not turn deliberate offline tolerance into user-facing
  errors; classify each catch as intentional or accidental before changing it.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-07 — Duplicate notification invocations
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `improve/notification-pokes`
- **Description:** Remove the manual `poke_notifier()` calls that duplicate the
  statement-level `notify_after_insert` trigger, so an interactive enqueue pokes
  once, not twice.
- **Reason:** Up to 2 Edge invocations per enqueue — a free-tier cost.
- **Audit ref:** §F (F5), §J (J11).
- **Dependencies:** KH-P1-03 (prove the change with the SQL suites).
- **Expected result:** One poke per transaction; behaviour unchanged.
- **Acceptance criteria:** SQL suites green; a test proves one poke per enqueue.
- **Files/components:** `supabase/migrations/` (new), `supabase/tests/`.
- **Required tests:** notification delivery suite.
- **Risks & safeguards:** This is a **consumption-reducing** change but a
  behavioural one: prove delivery timing is unchanged (a poke that fails must
  still never roll back the row). Roll back if any latency appears.
- **Resource impact:** **Reduces** Edge invocations (up to 50% fewer per
  interactive enqueue); no new cost.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-08 — Foreign key correction
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `fix/member-limit-fk`
- **Description:** Give `member_limit_requests.reviewed_by` an `ON DELETE SET NULL`
  action (the only FK in the schema without one).
- **Reason:** Deleting an app admin who reviewed a request fails on the FK.
- **Audit ref:** §F (F4), §I (I4), §J (J12).
- **Dependencies:** KH-P1-03.
- **Expected result:** The FK tolerates a reviewed-by deletion.
- **Acceptance criteria:** A migration adds the action; a SQL test proves deletion
  succeeds.
- **Files/components:** `supabase/migrations/` (new), `supabase/tests/`.
- **Required tests:** admin delete-account suite.
- **Risks & safeguards:** Small, additive DDL; verified on a scratch DB first; no
  production apply without approval.
- **Resource impact:** None.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-09 — Token and string consistency review
- **Phase:** 3 · **Priority:** P2 · **Status:** NOT_STARTED
- **Branch:** `improve/token-string-consistency`
- **Description:** Add missing colour token pairs for the raw literals (~635
  references) and move stray Arabic strings (e.g. `statistics_screen.dart`
  month/week labels, `patch_controller.dart` OTA text) into `lib/l10n`.
- **Reason:** The "no hardcoded colour / no stray string" rules are widely violated.
- **Audit ref:** §H, §J (J7).
- **Dependencies:** KH-P3-03 (do it as screens are split).
- **Expected result:** Literals replaced by tokens/ARB keys; light/dark consistent.
- **Acceptance criteria:** 0 new raw colour literals or non-l10n Arabic strings in
  the files touched; the total raw-colour and stray-string count does not
  increase; ARB parity green. (Owner decision, 2026-12-15: replaces the earlier
  semi-measurable "drops materially".)
- **Files/components:** `lib/core/theme/**`, `lib/ui/screens/**`, `lib/l10n/*.arb`.
- **Required tests:** existing suites; ARB parity check.
- **Risks & safeguards:** Visual change — prefer exact-value token extraction and
  capture screenshots; add new token pairs (never a new literal). Keep Arabic
  warmth rather than "correcting" tone.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-10 — Narrow two low-risk grants
- **Phase:** 3 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/narrow-grants`
- **Description:** Revoke/narrow `is_app_admin(uuid)` from `authenticated` (keep a
  no-arg self-check) and remove the `anon` execute on `freeze_price()`.
- **Reason:** A member can probe whether any account is an app admin; and
  `freeze_price()` is granted to `anon` while the rest of the surface is anon-free.
- **Audit ref:** §F (F2, F3), §J (J16).
- **Dependencies:** KH-P1-03 (prove with SQL tests).
- **Expected result:** No client can probe another account's admin flag;
  `freeze_price()` is not callable by `anon`.
- **Acceptance criteria:** A migration narrows the grants; a SQL test proves the
  refusal; no app call breaks.
- **Files/components:** `supabase/migrations/` (new), `supabase/tests/`.
- **Required tests:** security/trust-surface SQL suite.
- **Risks & safeguards:** Small grant change; verify every caller of `is_app_admin`
  and `freeze_price`; no production apply without approval.
- **Resource impact:** None.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-11 — Type the `Invalidate` typedef
- **Phase:** 3 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/type-invalidate`
- **Description:** Replace `typedef Invalidate = dynamic;` in
  `lib/logic/providers/invalidation.dart` with a typed signature.
- **Reason:** `dynamic` disables compile-time checking on every mutation's
  invalidation call.
- **Audit ref:** §D, §J (J15).
- **Dependencies:** none.
- **Expected result:** Weakly-typed invalidation calls become compile errors.
- **Acceptance criteria:** The typedef is typed; no behaviour change; analyzer and
  tests green.
- **Files/components:** `lib/logic/providers/invalidation.dart`.
- **Required tests:** existing suites.
- **Risks & safeguards:** Pure typing; fix any call sites the compiler surfaces.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P3-12 — Document the cropper, startup/crash, and account deletion
- **Phase:** 3 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `docs/missing-feature-docs`
- **Description:** Add short docs for the one image cropper (`showImageCropper`),
  the startup/crash surfaces, and the two-step account deletion.
- **Reason:** These implemented systems have no dedicated doc (audit §K).
- **Audit ref:** §K, §L (P3-15).
- **Dependencies:** none.
- **Expected result:** Each has a short, accurate doc in `docs/`.
- **Acceptance criteria:** Docs match the code and are linked from the docs index.
- **Files/components:** `docs/` (new pages).
- **Required tests:** none (docs).
- **Risks & safeguards:** Documentation only; do not duplicate existing sections.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

### Phase 4 — Performance and Stability

> **Evidence-first rule (owner, 2026-12-14).** Phase 4 is measurement-driven. Each
> finding is one of: **verified** (measured), **suspected** (needs profiling), or
> **postponed**. No optimisation is scheduled without a measurement, and no
> expensive continuous monitoring is added.

#### KH-P4-01 — Startup performance
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/startup-perf`
- **Description:** Measure cold start; consider moving the Supabase/Firebase awaits
  off the splash critical path or shortening the timeout.
- **Reason:** A slow network can hold the splash up to ~30 s.
- **Audit ref:** §G, §J (J13). **Class:** suspected (audit raised it; needs
  measurement).
- **Dependencies:** KH-P0-05 (baseline tooling).
- **Expected result:** A measured cold-start budget; the splash is not blocked on
  the network.
- **Acceptance criteria:** Before/after cold-start numbers recorded on a real
  device; the app still initializes offline. (Owner decision, 2026-12-15: the
  finding stays `suspected` until runtime verification lands; it cannot be marked
  COMPLETED from static inspection alone.)
- **Files/components:** `lib/core/bootstrap/app_bootstrap.dart`, `lib/main.dart`.
- **Required tests:** manual timing + offline launch.
- **Risks & safeguards:** Do not make correctness depend on the network; keep the
  2.6 s brand sequence intact. Revert if startup correctness regresses.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P4-02 — Widget rebuild optimization
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/rebuilds`
- **Description:** Profile and reduce rebuilds in the heaviest screens; use
  `const`, `select`, and narrower state.
- **Reason:** One `setState` currently rebuilds very large subtrees.
- **Audit ref:** §G, §J (J5). **Class:** known-structural (from KH-P3-03).
- **Dependencies:** KH-P3-03 (screens split).
- **Expected result:** Fewer rebuilds per interaction; no behaviour change.
- **Acceptance criteria:** Measured rebuild/frame improvement recorded.
- **Files/components:** `lib/ui/screens/**`.
- **Required tests:** existing suites; manual profiling.
- **Risks & safeguards:** Optimize only proven hot spots; no premature `const`
  churn that hurts readability without a measured win.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P4-03 — Memory usage
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/memory`
- **Description:** Review memory patterns (image cache bounds, large lists, retained
  state) and record measurements.
- **Reason:** God screens and caches can retain more than needed.
- **Audit ref:** §G. **Class:** suspected.
- **Dependencies:** KH-P4-01.
- **Expected result:** Documented memory profile; no leaks on navigation.
- **Acceptance criteria:** Measurements recorded; any fix verified.
- **Files/components:** `lib/core/media/**`, `lib/ui/screens/**`.
- **Required tests:** manual profiling.
- **Risks & safeguards:** Keep the 1-year image disk cache (offline-first); only
  change bounds if measured.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P4-04 — Network efficiency
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/network`
- **Description:** Review request duplication and caching; confirm conditional
  requests and mirror behaviour stay bounded.
- **Reason:** Free tier; requests must stay minimal.
- **Audit ref:** §G; §B.2.
- **Dependencies:** none.
- **Expected result:** No redundant requests introduced; existing bounds kept.
- **Acceptance criteria:** Findings recorded; any change verified.
- **Files/components:** `lib/features/updates/data/**`, `lib/data/repositories/**`.
- **Required tests:** existing update tests.
- **Risks & safeguards:** Must not reintroduce polling or unconditional fetches.
- **Resource impact:** Directly governs Supabase/CDN egress; any change must show a
  reduction or parity, never an increase.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P4-05 — Database query efficiency
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/db-queries`
- **Description:** Review indexes, RPC plans and the one unbounded read
  (`fetchMyGroups`); confirm no `select('*')` regressions.
- **Reason:** Keep reads bounded and indexed.
- **Audit ref:** §G, §I.
- **Dependencies:** KH-P1-03.
- **Expected result:** Any slow path identified and indexed.
- **Acceptance criteria:** Findings recorded; a new index ships in a migration if
  needed.
- **Files/components:** `supabase/migrations/**`, `lib/data/repositories/**`.
- **Required tests:** SQL suites.
- **Risks & safeguards:** Prefer reading existing indexes/`EXPLAIN` before adding
  any; an index costs write bandwidth — justify it.
- **Resource impact:** Targets Supabase read cost; must not add unbounded reads.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P4-06 — Offline behavior
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `test/offline`
- **Description:** Verify offline finish, mazayada and position flows behave as
  specified under loss of connectivity.
- **Reason:** Offline is a product requirement (PRD §15.4).
- **Audit ref:** §G; PRD.
- **Dependencies:** none.
- **Expected result:** Documented offline behaviour with no data loss.
- **Acceptance criteria:** Tests cover the offline queue and sync.
- **Files/components:** `lib/logic/services/**`, `lib/logic/providers/**`.
- **Required tests:** offline unit/widget tests.
- **Risks & safeguards:** Preserve the idempotency keys and the "one honest
  sentence" offline message.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P4-07 — Failure scenario testing
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `test/failure-scenarios`
- **Description:** Exercise timeouts, refusals and partial failures; confirm one
  clean sentence and preserved input.
- **Reason:** Failure states must be honest and never blame the user wrongly.
- **Audit ref:** §D, §G.
- **Dependencies:** KH-P3-06
- **Expected result:** Failure paths verified.
- **Acceptance criteria:** Tests cover the documented failure sentences.
- **Files/components:** `lib/logic/**`, `lib/ui/**`.
- **Required tests:** new failure tests.
- **Risks & safeguards:** Assert the *exact* user-facing sentence; no internal
  mechanics (tier/mirror/host/HTTP code) in user-visible text.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P4-08 — Free-tier resource optimization
- **Phase:** 4 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/free-tier`
- **Description:** Review egress, compute, cron frequency and storage against the
  free-tier budget; confirm no heavy binary is routed through Supabase.
- **Reason:** The product is free-tier by design.
- **Audit ref:** §G; AGENTS.md → free tier; §B.2.
- **Dependencies:** KH-P3-07, KH-P4-04, KH-P4-05.
- **Expected result:** A recorded free-tier position; no regressions.
- **Acceptance criteria:** Any saving implemented is measured and documented; no
  paid service introduced.
- **Files/components:** `supabase/**`, `.github/workflows/**`.
- **Required tests:** SQL suites + CI.
- **Risks & safeguards:** Do not trade correctness for cost; do not add monitoring
  services.
- **Resource impact:** The task **is** the free-tier review; output is a measured
  position statement.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

### Phase 5 — UI/UX Improvements

> **UI Design & Implementation policy (supersedes the design-preservation rule;
> owner, 2026-12-15b).** The former rule — existing screens are approved and may
> not be replaced without a verified problem or an approved requirement, and a
> new screen needs a specialised design tool and owner sign-off **before**
> implementation — is **removed**. **OpenCode is the design authority**
> (`AGENTS.md` → *Design system*): it designs, redesigns, implements and improves
> the UI/UX independently, with no external design approval to wait for.
> Business logic, navigation behaviour and user data stay intact. Arabic/RTL,
> accessibility and responsive behaviour are verified, not assumed, and a visual
> change still carries before/after screenshot evidence where practical.
>
> The bar is the product's quality, not a signature: keep the app recognisably
> Khatwa, extend the existing tokens and shared widgets rather than inventing
> parallel ones, and honour any design decision the owner has explicitly
> requested.

#### KH-P5-01 — Design consistency
- **Phase:** 5 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/design-consistency`
- **Description:** Audit tokens and shared components for drift; extend existing
  widgets rather than adding new ones.
- **Reason:** Some screens bypass tokens/shared widgets.
- **Audit ref:** §H.
- **Dependencies:** KH-P3-09
- **Expected result:** Consistent tokens/components across screens.
- **Acceptance criteria:** Documented inconsistencies resolved by extending the
  existing tokens/widgets; design identity kept; a redesign is allowed where it
  is the right answer (`AGENTS.md` → *Design system*); screenshots attached.
- **Files/components:** `lib/core/theme/**`, `lib/ui/widgets/**`.
- **Required tests:** existing UI tests.
- **Risks & safeguards:** Prefer extending the existing shared widgets over
  inventing parallel ones; keep business logic and user data intact.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P5-02 — Accessibility
- **Phase:** 5 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/accessibility`
- **Description:** Add semantic labels (notably avatars/images), review tap targets
  and text scaling.
- **Reason:** Avatars carry no `semanticLabel`; scaling handled in one widget only.
- **Audit ref:** §H.
- **Dependencies:** KH-P5-01
- **Expected result:** Improved screen-reader and scaling behaviour.
- **Acceptance criteria:** Labels present on identity images; scaling verified at
  large text scale.
- **Files/components:** `lib/ui/widgets/design/khatwa_image.dart`, screens.
- **Required tests:** widget tests where practical.
- **Risks & safeguards:** Preserve RTL and the "nothing may overflow" rule; do not
  shrink fonts to fit.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P5-03 — Animations and interactions
- **Phase:** 5 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/interactions`
- **Description:** Review motion for consistency and cheapness; avoid per-frame
  `saveLayer`/blur.
- **Reason:** Keep the approved feel without jank (and the black-square bug class).
- **Audit ref:** §H; AGENTS.md design system.
- **Dependencies:** KH-P5-01
- **Expected result:** Consistent, performant motion.
- **Acceptance criteria:** No regression in the documented motion rules.
- **Files/components:** `lib/ui/widgets/**`, `lib/core/theme/design_tokens.dart`.
- **Required tests:** existing UI tests.
- **Risks & safeguards:** No new `BackdropFilter`/per-frame `Opacity`; the
  effects switch must still reduce real work.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P5-04 — Responsive layouts
- **Phase:** 5 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/responsive`
- **Description:** Verify no overflow on small screens / large text scale; confirm
  the "nothing may overflow" rule holds.
- **Reason:** Overflow only shows on short screens or at large scale.
- **Audit ref:** §H; AGENTS.md.
- **Dependencies:** KH-P5-01
- **Expected result:** No overflow across the tested matrix.
- **Acceptance criteria:** Tested at small/large sizes and text scales; screenshots
  attached.
- **Files/components:** `lib/ui/screens/**`, shared widgets.
- **Required tests:** widget tests at varied scales.
- **Risks & safeguards:** Fix by growing/measuring, never by shrinking fonts or
  clipping.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P5-05 — Dark and light themes
- **Phase:** 5 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/themes`
- **Description:** Verify both themes and the cross-fade; confirm no hardcoded colour
  reads as a bug in either mode.
- **Reason:** Raw colour literals risk light/dark drift.
- **Audit ref:** §H.
- **Dependencies:** KH-P3-09, KH-P5-01
- **Expected result:** Both themes correct; switch smooth.
- **Acceptance criteria:** Screens reviewed in both modes; no snap.
- **Files/components:** `lib/core/theme/**`, `lib/ui/**`.
- **Required tests:** existing UI tests; manual review.
- **Risks & safeguards:** Keep the frozen-frame cross-fade; no hardcoded
  `KhatwaColors` snap mid-fade.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P5-06 — Loading, empty, and error states
- **Phase:** 5 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `improve/load-states`
- **Description:** Extend the shared loading engine (`KhatwaLoadGate`/
  `KhatwaSkeleton`/`KhatwaEmptyState`) to the screens that still hand-roll states.
- **Reason:** Only 4 screens use the engine; others flash or hand-roll.
- **Audit ref:** §H; §G.
- **Dependencies:** KH-P3-03
- **Expected result:** Consistent loading/empty/error across dynamic screens.
- **Acceptance criteria:** Ad-hoc spinners/empty states replaced; no data flash;
  skeletons match real geometry.
- **Files/components:** `lib/ui/screens/**`,
  `lib/ui/widgets/design/khatwa_load_gate.dart`.
- **Required tests:** existing `khatwa_load_gate_test`.
- **Risks & safeguards:** Preserve "existing data always wins" and the 300 ms
  no-flash rule; skeleton size must equal the real widget.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

### Phase 6 — Continuous Engineering Intelligence

> **Constraint (owner, 2026-12-14).** Phase 6 must **not** introduce external AI
> services, paid APIs, automation platforms, or unnecessary background jobs. It
> uses repository-based documentation, scripts, tests and **existing GitHub
> capabilities** only. Any new scheduled process must include a resource-impact
> assessment and owner approval.

#### KH-P6-01 — Automated quality auditing
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `ci/quality-auditing`
- **Description:** Consolidate automated checks (format, analysis, Flutter tests,
  SQL tests) into one visible quality gate.
- **Reason:** Central, automated quality is the base for everything else.
- **Audit ref:** §E.
- **Dependencies:** KH-P1-03, KH-P1-04
- **Expected result:** One consolidated, enforced quality gate.
- **Acceptance criteria:** Gate covers format, analyze, Flutter tests, SQL tests;
  a failure makes the CI **job** red. Merge-blocking requires owner-configured
  required checks and is **not** implied by the job existing.
- **Files/components:** `.github/workflows/ci.yml`.
- **Required tests:** CI negative drills.
- **Risks & safeguards:** Reuse the existing workflow; no new SaaS.
- **Resource impact:** CI minutes only (already consumed); no runtime cost.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P6-02 — Architecture enforcement
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `ci/architecture-enforcement`
- **Description:** Keep the layer-boundary test enforced in CI and extend it to
  other documented invariants where cheap.
- **Reason:** Enforcement prevents the violations that already happened.
- **Audit ref:** §D, §E.
- **Dependencies:** KH-P3-01
- **Expected result:** Invariants guarded automatically.
- **Acceptance criteria:** The guard runs in CI and the **job fails** on violation;
  merge enforcement needs owner-configured required checks (not configured).
- **Files/components:** `test/`, `.github/workflows/ci.yml`.
- **Required tests:** the guard itself.
- **Risks & safeguards:** Keep assertions stable; a flaky guard erodes trust.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P6-03 — Change impact analysis
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `docs/change-impact`
- **Description:** Document how to assess a change's blast radius (schema → RPC →
  repository → provider → screen) and what to re-verify per area.
- **Reason:** Backend and app are tightly coupled; a checklist reduces regressions.
- **Audit ref:** §D, §I.
- **Dependencies:** none.
- **Expected result:** A short, practical impact guide in `docs/`.
- **Acceptance criteria:** Guide references the real modules and tests.
- **Files/components:** `docs/`.
- **Required tests:** none (docs).
- **Risks & safeguards:** Must reflect the actual code; update it as the shape
  changes.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P6-04 — Security monitoring
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `ci/security-monitoring`
- **Description:** Add lightweight checks: no tracked secrets, dependency advisories,
  and an RLS/grant drift review.
- **Reason:** Keep the verified-strong posture from regressing.
- **Audit ref:** §F, §C.
- **Dependencies:** KH-P2-01, KH-P2-02
- **Expected result:** Scheduled/again-checked security signals using existing
  capabilities.
- **Acceptance criteria:** Secret scan + advisory review run on a schedule; no new
  paid service. Adding the scheduled job needs explicit **owner approval** and uses
  existing GitHub capabilities only.
- **Files/components:** `.github/workflows/**`, `SECURITY.md`.
- **Required tests:** the scans.
- **Risks & safeguards:** Read-only checks; never print secret values; use GitHub's
  own Dependabot alerts where possible.
- **Resource impact:** Minimal; no production queries.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P6-05 — Dependency monitoring
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `ci/dependency-monitoring`
- **Description:** Confirm Dependabot coverage for pub and actions; resolve failing
  bumps promptly.
- **Reason:** A drifted lockfile can break OTA patching.
- **Audit ref:** §E, §J (J14).
- **Dependencies:** KH-P2-04
- **Expected result:** Clean, triaged dependency flow.
- **Acceptance criteria:** No untriaged red dependency PR.
- **Files/components:** `.github/dependabot.yml`.
- **Required tests:** CI on bump branches.
- **Risks & safeguards:** `flutter_patcher` pinned exactly; keep the lockfile
  workflow.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P6-06 — Technical debt tracking
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `docs/debt-tracking`
- **Description:** Keep the audit's debt register (§J) current; add new items with
  evidence as they appear.
- **Reason:** Debt is already catalogued; keep it live.
- **Audit ref:** §J.
- **Dependencies:** none.
- **Expected result:** A maintained debt list.
- **Acceptance criteria:** Items carry evidence and status.
- **Files/components:** `docs/project-audit-2026-12.md` or a dedicated register.
- **Required tests:** none (docs).
- **Risks & safeguards:** Evidence required per item; no speculative debt.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P6-07 — Engineering memory maintenance
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `docs/engineering-memory`
- **Description:** Keep `AGENTS.md`, `AGENT_PROMPT.md`, `docs/` and this roadmap in
  sync with the code.
- **Reason:** Docs and code must agree (Documentation policy).
- **Audit ref:** AGENTS.md → Docs follow every change.
- **Dependencies:** none.
- **Expected result:** Memory stays accurate.
- **Acceptance criteria:** Each merged change updates the affected docs.
- **Files/components:** `AGENTS.md`, `AGENT_PROMPT.md`, `docs/**`.
- **Required tests:** none (docs).
- **Risks & safeguards:** Do not duplicate documents; update the one that owns the
  topic.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P6-08 — Automated regression prevention
- **Phase:** 6 · **Priority:** P3 · **Status:** NOT_STARTED
- **Branch:** `ci/regression-prevention`
- **Description:** Ensure every P0/P1 fix lands with a regression test that runs in
  CI, including a router-redirect test and repository tests for the layer-boundary
  refactor.
- **Reason:** Fixes without tests can silently return.
- **Audit ref:** §E, §L.
- **Dependencies:** KH-P1-02, KH-P1-03, KH-P6-01
- **Expected result:** A regression test behind each fixed defect.
- **Acceptance criteria:** New guards run in CI and fail on reintroduction.
- **Files/components:** `test/`, `supabase/tests/`, `.github/workflows/ci.yml`.
- **Required tests:** the guards.
- **Risks & safeguards:** Keep guards deterministic (no timing/network flakiness).
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

### Phase 7 — Final Verification and Release Readiness

> **Release law.** No deployment, release publication, version promotion, or
> `main` merge may happen without explicit owner approval.
> A green CI run is **not** permission to release or merge. A release also
> requires Arabic «ما الجديد» notes (`release_notes/ar.txt`) and a version bump;
> never publish a build that is not a patchable OTA host. Routine **database
> engineering is not part of this law** — it is engineering work under §B.3.

#### KH-P7-01 — Full regression testing
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `test/final-regression`
- **Description:** Run the full Flutter + SQL suite on the release candidate and
  record results.
- **Reason:** Prove nothing regressed across Phases 1–6.
- **Audit ref:** §E, §L.
- **Dependencies:** all prior phases complete.
- **Expected result:** Green full suite with recorded evidence.
- **Acceptance criteria:** Every suite green; failures fixed or explicitly waived by
  the owner.
- **Files/components:** — (verification).
- **Required tests:** `flutter test`, SQL suites.
- **Risks & safeguards:** Do not waive a red suite without owner sign-off.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P7-02 — Flutter analysis and testing
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `test/final-flutter`
- **Description:** `flutter analyze` + `flutter test` clean in CI.
- **Reason:** The verifier of record is CI, not the phone checkout.
- **Audit ref:** §E.
- **Dependencies:** KH-P7-01
- **Expected result:** Analyze/test green in CI.
- **Acceptance criteria:** CI `verify` job green on the candidate.
- **Files/components:** — (verification).
- **Required tests:** CI `verify`.
- **Risks & safeguards:** Formatter/analyzer must match CI exactly; never claim a
  local pass that did not run.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P7-03 — SQL testing
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `test/final-sql`
- **Description:** Run all `supabase/tests/*.sql` against the ephemeral DB in CI
  (wired in KH-P1-03).
- **Reason:** Backend invariants are the product's foundation.
- **Audit ref:** §E, §I.
- **Dependencies:** KH-P1-03, KH-P1-04, KH-P7-01
- **Expected result:** SQL job green on the candidate.
- **Acceptance criteria:** All 44 suites pass.
- **Files/components:** `supabase/tests/**`.
- **Required tests:** the SQL job.
- **Risks & safeguards:** Runs against the disposable DB only — never production.
- **Resource impact:** None against Supabase (ephemeral CI DB).
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P7-04 — Android build verification
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `test/final-android-build`
- **Description:** Confirm the release build succeeds for both ABIs and signs with
  the release keystore (via CI).
- **Reason:** A green analysis does not prove the APK builds.
- **Audit ref:** §E; AGENTS.md → releases.
- **Dependencies:** KH-P7-01
- **Expected result:** Both APKs build and are signature-verified.
- **Acceptance criteria:** CI release path builds/signs without error; certificates
  verified.
- **Files/components:** `.github/workflows/ci.yml`.
- **Required tests:** CI release job (dry/drill where possible).
- **Risks & safeguards:** Signing uses the release keystore; never expose it. Build
  verification ≠ publish (owner approval required to publish).
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P7-05 — OTA verification
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `test/final-ota`
- **Description:** Confirm the release is a patchable OTA host and the gate still
  refuses a non-OTA catalog.
- **Reason:** The strict golden rule must hold at release.
- **Audit ref:** §E; AGENTS.md → Strict Golden Rules.
- **Dependencies:** KH-P7-04
- **Expected result:** `OTA health: OK`; gate drill passes.
- **Acceptance criteria:** Host patchable; gate self-test green.
- **Files/components:** `tool/check_ota_gate.sh`, `.github/workflows/ci.yml`.
- **Required tests:** OTA gate drill.
- **Risks & safeguards:** Never ship a non-OTA host (golden rule); keep
  `flutter_patcher` pinned and `pubspec.lock` committed.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P7-06 — Security review
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `docs/final-security`
- **Description:** Re-check secrets, grants/RLS, RPC guards and the open low-severity
  findings (F2/F3/F7) before release.
- **Reason:** Keep the verified-strong posture.
- **Audit ref:** §F.
- **Dependencies:** KH-P6-04
- **Expected result:** A recorded security sign-off.
- **Acceptance criteria:** No new exposure; findings triaged; secret scan clean.
- **Files/components:** `supabase/**`, `.github/workflows/**`, `SECURITY.md`.
- **Required tests:** secret scan; advisory review.
- **Risks & safeguards:** Read-only. Never print secret values or run destructive
  SQL.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P7-07 — Performance review
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `docs/final-performance`
- **Description:** Compare measured startup/rebuild/network figures against the
  Phase 4 baseline.
- **Reason:** Confirm Phases 3–5 did not regress performance.
- **Audit ref:** §G.
- **Dependencies:** KH-P4-01, KH-P4-02
- **Expected result:** Recorded before/after numbers.
- **Acceptance criteria:** No regression beyond the agreed budget.
- **Files/components:** — (measurement).
- **Required tests:** profiling runs.
- **Risks & safeguards:** Measure the same way as the baseline; no unmeasured
  claims.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

#### KH-P7-08 — Final release readiness assessment
- **Phase:** 7 · **Priority:** P1 · **Status:** NOT_STARTED
- **Branch:** `docs/release-readiness`
- **Description:** Summarize readiness: regression, analyze/test, SQL, build, OTA,
  security, performance, documentation; list any outstanding risk.
- **Reason:** A single go/no-go record for the owner.
- **Audit ref:** §L, §E.
- **Dependencies:** KH-P7-01 … KH-P7-07
- **Expected result:** A go/no-go recommendation with evidence.
- **Acceptance criteria:** The owner can decide on a release from the record alone;
  if a release is approved, Arabic «ما الجديد» notes are prepared
  (`release_notes/ar.txt`, lead line + bullets + the closing du'a) and the version
  is bumped — never publish without notes.
- **Files/components:** `docs/`, `release_notes/` (only if a release is approved).
- **Required tests:** none (assessment).
- **Risks & safeguards:** This task recommends only; it does not release, merge, or
  promote — those need explicit owner approval.
- **Evidence:** commits/PRs: — · tests: — · blockers: — · completed: —.

---

## E. Dependency Map

### E.1 Corrected dependency list

| Task | Depends on |
|---|---|
| KH-P0-01 | — |
| KH-P0-02 | KH-P0-01 |
| KH-P0-03 | — |
| KH-P0-04 | KH-P0-03 |
| KH-P0-05 | KH-P0-02 |
| KH-P1-01 | KH-P1-02 |
| KH-P1-02 | — |
| KH-P1-03 | KH-P0-05 |
| KH-P1-04 | KH-P1-03 |
| KH-P2-01 | — |
| KH-P2-02 | — |
| KH-P2-03 | — |
| KH-P2-04 | — |
| KH-P3-01 | — |
| KH-P3-02 | KH-P3-01 |
| KH-P3-03 | KH-P3-01 |
| KH-P3-04 | KH-P3-03 |
| KH-P3-05 | KH-P3-04 |
| KH-P3-06 | — |
| KH-P3-07 | KH-P1-03 |
| KH-P3-08 | KH-P1-03 |
| KH-P3-09 | KH-P3-03 |
| KH-P3-10 | KH-P1-03 |
| KH-P3-11 | — |
| KH-P3-12 | — |
| KH-P4-01 | KH-P0-05 |
| KH-P4-02 | KH-P3-03 |
| KH-P4-03 | KH-P4-01 |
| KH-P4-04 | — |
| KH-P4-05 | KH-P1-03 |
| KH-P4-06 | — |
| KH-P4-07 | KH-P3-06 |
| KH-P4-08 | KH-P3-07, KH-P4-04, KH-P4-05 |
| KH-P5-01 | KH-P3-09 |
| KH-P5-02 | KH-P5-01 |
| KH-P5-03 | KH-P5-01 |
| KH-P5-04 | KH-P5-01 |
| KH-P5-05 | KH-P3-09, KH-P5-01 |
| KH-P5-06 | KH-P3-03 |
| KH-P6-01 | KH-P1-03, KH-P1-04 |
| KH-P6-02 | KH-P3-01 |
| KH-P6-03 | — |
| KH-P6-04 | KH-P2-01, KH-P2-02 |
| KH-P6-05 | KH-P2-04 |
| KH-P6-06 | — |
| KH-P6-07 | — |
| KH-P6-08 | KH-P1-02, KH-P1-03, KH-P6-01 |
| KH-P7-01 | all prior phases complete |
| KH-P7-02 | KH-P7-01 |
| KH-P7-03 | KH-P1-03, KH-P1-04, KH-P7-01 |
| KH-P7-04 | KH-P7-01 |
| KH-P7-05 | KH-P7-04 |
| KH-P7-06 | KH-P6-04 |
| KH-P7-07 | KH-P4-01, KH-P4-02 |
| KH-P7-08 | KH-P7-01 … KH-P7-07 |

### E.2 Dependency-conflict resolution (P0, owner-reported)

**Original defect.** KH-P1-03 (SQL suites in CI) depended on KH-P2-01
(reproducible *production* migration management) — a Phase 1 task depending on a
Phase 2 task, which deadlocks Phase 1's gate.

**Root cause.** Two different problems were conflated:
1. **A disposable test database for CI** — build a schema *from the repo*, run the
   suites, throw it away. Needs no production access.
2. **Production migration-history reconciliation** — make the live
   `supabase_migrations` table and the repo agree and be reproducible for future
   promotion. Needs production/branch access and careful review.

**Resolution.** Split them:
- **KH-P1-03** (Phase 1) owns (1): an ephemeral Postgres built from the repo. It
  depends only on KH-P0-05.
- **KH-P2-01** (Phase 2) owns (2): production history reconciliation. It depends on
  nothing.
- If the repo migrations do not replay cleanly, KH-P1-03 commits a schema snapshot
  as the CI baseline and records the discrepancy as input to KH-P2-01 — this is an
  **informational hand-off, not a blocking dependency.**

**Verification.** No task now depends on a later phase. E.1 lists only
same-or-earlier-phase prerequisites (KH-P7 tasks depend on all prior phases, by
definition the final gate).

### E.3 Execution-order summary

```
Phase 0 (all COMPLETED except owner review)
  └─► Phase 1: P1-02 ─► P1-01 ; P1-03 ─► P1-04
        └─► Phase 2: P2-01 … P2-04
              └─► Phase 3: P3-01 ─► {P3-02, P3-03} ; P3-03 ─► {P3-04 ─► P3-05, P3-09}
                    └─► Phase 4 (evidence-driven)
                          └─► Phase 5 (preserve logic; visual evidence)
                                └─► Phase 6 (repo-based, no paid service)
                                      └─► Phase 7 (verify; owner-approved release)
```

Cross-cutting rules honoured:
- **Regression protection before risky refactoring** — KH-P3-01/KH-P1-02 before
  KH-P3-02/KH-P3-03.
- **SQL CI verified before relying on SQL results** — KH-P1-03/KH-P1-04 before
  KH-P3-07/KH-P3-08/KH-P4-05.
- **Migration reproducibility handled carefully before migration changes** —
  KH-P2-01 before any schema migration task.
- **Performance by measurement** — KH-P0-05/KH-P4-01 before KH-P4-02/KH-P4-03.

---

## F. Free-Tier Resource Governance (consolidated)

The rules live in §B.2. This section records where each task touches consumption,
so the free-tier position is auditable at a glance.

| Task | Resource contact | Expected direction |
|---|---|---|
| KH-P1-01 | Edge Function render (no new invocations) | neutral |
| KH-P1-03 / KH-P1-04 | CI ephemeral Postgres (GitHub) | neutral to Supabase |
| KH-P2-01 / KH-P2-02 | transient branch DB; config only | neutral |
| KH-P3-07 | notification pokes (Edge invocations) | **reduction** |
| KH-P4-04 | network/egress | reduction or parity |
| KH-P4-05 | DB read cost / indexes | reduction or parity |
| KH-P4-08 | whole free-tier position | reduction or parity |
| KH-P6-04 | security scans (GitHub-native) | neutral |
| KH-P7-03 | CI ephemeral DB only | neutral to Supabase |

All other tasks are documentation, UI, tests, or tooling and have **no measurable
effect** on free-tier consumption.

**Firebase and CI are also in scope:** no task increases FCM sends or Analytics
volume beyond what an existing feature already produces, and CI reuses the
existing workflows (no new recurring job, no paid service, no external monitoring
platform).

---

## G. Preserved Systems (No-Action Register)

These are **explicitly not to be rebuilt**. No task touches them except to extend a
documented gap. The distinction the owner asked for, per task, is: *existing
functionality to preserve* vs *verified defect to correct* vs *missing capability*
vs *optional improvement*.

- Backend schema, RLS policies, and RPCs (extend via migration only — a **defect**
  here is corrected only by the specific tasks that name it: KH-P3-07, KH-P3-08).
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

**No task in this roadmap rebuilds, replaces, or "cleans up" any of the above for
stylistic reasons.**

---

## H. Progress Log

Append one line per status change or merge. Never delete prior lines.

| Date | Task | From → To | Branch | Commit/PR | Evidence |
|---|---|---|---|---|---|
| 2026-12-14 | (roadmap created, rev 1) | — | development/post-audit-roadmap | `e15e7bf` | this file |
| 2026-12-14 | KH-P0-01 | NOT_STARTED → COMPLETED | development/post-audit-roadmap | `e15e7bf` | origin/main `720e921` verified |
| 2026-12-14 | KH-P0-02 | NOT_STARTED → COMPLETED | development/post-audit-roadmap | `e15e7bf` | branch on origin/main, pushed |
| 2026-12-14 | KH-P0-03 | NOT_STARTED → COMPLETED | development/post-audit-roadmap | `e15e7bf` | AGENTS.md policy |
| 2026-12-14 | KH-P0-04 | NOT_STARTED → COMPLETED | development/post-audit-roadmap | `e15e7bf` | AGENTS.md policies |
| 2026-12-14 | KH-P0-05 | NOT_STARTED → COMPLETED | development/post-audit-roadmap | `e15e7bf` | preflight exit 0; format 0 changed |
| 2026-12-15 | KH-P1-01 | NOT_STARTED → COMPLETED | main (`fc811b8`) | `fc811b8` | `send-notifications/index.ts:334-347` `case "referral_joined"` |
| 2026-12-15 | (reconciliation) | rev 2 → rev 3 | docs/post-audit-reconciliation | this branch | base `5f8a1ee`; audit annotated; KH-P1-03 strengthened |
| 2026-12-15 | KH-P1-01 | correction | fix/KH-P1-01-02-referral | `e558e40` | two `body` `fill()` calls missing `, d`; threw for every role |
| 2026-12-15 | KH-P1-02 | NOT_STARTED → COMPLETED | fix/KH-P1-01-02-referral | `38e0a2d` | `render_test.mjs`; runs in CI `verify` |
| 2026-12-15 | **(pre-roadmap batch, owner-ratified)** | — | audit-batch-2 (PR #12) | see that PR | owner decisions recorded below |
| 2026-12-15 | #21 reports & penalties UI | merged → main | feature/reports-penalties-ui | `4f39558` | branch CI green; main `1803f51` verify green |
| 2026-12-15 | #22 sanction ladder | merged → main | feature/sanction-ladder | `4660af3` | branch CI green |
| 2026-12-15 | #23 wird pointer integrity | merged → main | fix/wird-pointer-integrity | `4b3e94e` | `batch_13_*` green in the isolated harness |
| 2026-12-15 | #24 one celebration card (FX) | merged → main | fix/fx-black-square | `1803f51` | pixel probes at 0/50/150/300/650 ms |
| 2026-12-15 | #25 shared-group selector on the member sheet | merged → main | feature/member-sheet-group-selector | `7fd4ad2` | CI green (5 widget tests); see KH-P3-05 finding |
| 2026-12-15 | #26 app-wide report (`global_reports`) | merged → main | feature/global-reports | `c3b867e` | CI green; `batch_14` 26 checks green |
| 2026-12-15 | #27 ranking «؟» explains where the points come from | merged → main | improve/ranking-help-dialog | `6940302` | CI green; `ranking_help_dialog_test.dart` |
| 2026-12-15 | DB (routine engineering) | NOT_APPLIED → APPLIED (production) | — | `reports_penalties_ui`, `sanction_ladder`, `wird_pointer_integrity`, `global_reports` | verified after each: `report_member(p_category)` one overload with defaults; 10 `refuse_suspended` triggers + `my_sanction_state`; `khatmah_start_page` with 0 pointers below it and assignments/completions/bids/profiles unchanged; `global_reports` + partial unique index + 3 RPCs, 0 client grants |
| 2026-12-15 | KH-P3-05 (found, not fixed) | recorded | — | — | `lib/ui/widgets/member_profile_sheet.dart` has no caller: #25's selector and the member's own sanctions history are built and tested but unreachable |
| 2026-12-15 | KH-P6-05 dependency triage | IN_PROGRESS | — | — | `actions/cache` 4→6 CI-only (eligible); `cached_network_image` 3.4.1→4.1.1 and `flutter_patcher` 1.1.3→1.1.4 deferred: a native change ends OTA patchability of every installed host |
| 2026-12-15 | KH-P7-05 OTA verification | COMPLETED | — | `patch.yml` run `49615750363` | patch `11-arm64-v8a.fptc` published for host `1.0.4+11` (seq `1797360015`, 4 814 595 bytes); `release_baseline_verified: true`; catalog mirrored to `updates/patch.json` (main `93fd318`) and to `app_catalogs` (kind `patch`) |
| 2026-12-15 | #9 `actions/cache` 4 → 6 | COMPLETED | dependabot/github_actions/actions/cache-6 | `b1ded3d` | CI-only; the `sql` job and the release jobs are intact after the merge |
| 2026-12-15 | (patch attempt 1) | FAILED → superseded | — | run `49599999892` | Gradle network flake, three attempts; nothing published; the second run is the one above |
| 2026-12-16 | **OTA patch — this cycle's full stack** | PUBLISHED | — | `patch.yml` run `49659889653` | `11-arm64-v8a.fptc`, seq `1797373196`, 4 828 161 bytes, `release_baseline_verified: true`, strategy `so`; the card is the 10 member-voice bullets (no management wording); catalog mirrored to `updates/patch.json` (main `c26dd87`) and `app_catalogs` |
| 2026-12-16 | #33–#42 (profile screen, display-fix removal, notes, suggestions reply, badge, harness, Damascus day, shared-group order) | MERGED → main | see each PR | `32edf3d`…`9eb44c4` | every PR CI-green before merge; main green on each merge; two live server defects found and fixed (`report_member`'s UTC day, the uuid-ordered shared-group cap) |
| 2026-12-15 | #29 the member card gets its door (KH-P3-05 / KH-P5-01) | COMPLETED (PR open) | feature/member-profile-card-entry | `27ff94c` `a1c4dc3` `35463cf` | the roster and the group's ranking open `showMemberProfileSheet`; 567 duplicated lines removed; 2 widget tests added |
| 2026-12-15 | #31 KH-P7-03 SQL testing | COMPLETED (PR open) | test/refresh-sql-suites | `617d532` | both formerly-stale suites refreshed; `./tool/sql_tests_isolated.sh --reset` → 106 migrations, **211 checks, 0 failed**; new `sql` job in `ci.yml` |
| 2026-12-15 | (patch build) | ATTEMPTED → FAILED (transient) | — | run `49599999892` | Gradle failed three times downloading artifacts; nothing was published; the run must be repeated |

### Owner decisions on the pre-roadmap `audit-batch-2` work (2026-12-15)

This batch predates the roadmap and is **not** a roadmap task set. The owner
reviewed it and ruled, per item:

* **Verified defects — keep.** (a) The day-end reminder fired on a day whose wird
  was already complete: the warning was a *repeating* alarm and a fired
  notification cannot read the wird, so nothing could cancel it for a finished
  day. Fixed with dated one-shots + a reconcile on every read of today
  (`lib/logic/services/reminder_plan.dart`). (b) `ReminderService` is on the
  No-Action Register; this change is allowed because it corrects that verified
  defect. (c) A device with **no** group known had a master switch reading
  «مفعّلة» while nothing was scheduled — a UI lie of the same class as the
  no-dummy-UI rule; owner ruled it a **verified defect** and kept it
  (`reminderKeysFor`). (d) A `pull_request` run could publish: the `detect` job
  treated any non-`push` event as "release", so a review branch rebuilt an
  already-archived `versionCode` and would have published on a version bump.
* **Database changes — applied before the gate; gate now superseded.** The three
  migrations below were applied live **before** the database-approval policy
  existed and were retro-approved at that time. That gate is **removed**: under
  the database-engineering-authority governance (`741c66c`, `AGENTS.md` →
  *Database engineering authority*) a routine migration is engineering work under
  its ten safeguards, not an approval. Kept here as history only.
* **Design — reset of the design rule; kept as history.** The new member sheet
  and the global image viewer were reverted, then restored after the owner
  approved that implementation as the design reference. The design-preservation
  and design-pre-approval rule is **now removed** (`741c66c`): OpenCode holds
  design authority (`AGENTS.md` → *Design system*), and the member sheet and the
  image viewer ship as the app's design.
* **Branch isolation.** `audit-batch-2` stays as the review surface for this
  pre-roadmap work; every new task starts on its own `prefix/…` branch cut from
  the latest verified `origin/main`.

---

## I. Task Index

| ID | Title | Phase | Priority | Status |
|---|---|---|---|---|
| KH-P0-01 | Repository synchronization | 0 | P0 | COMPLETED |
| KH-P0-02 | Development branch setup | 0 | P0 | COMPLETED |
| KH-P0-03 | Branch isolation policy in AGENTS.md | 0 | P0 | COMPLETED |
| KH-P0-04 | Engineering governance policies | 0 | P0 | COMPLETED |
| KH-P0-05 | Baseline verification | 0 | P0 | COMPLETED |
| KH-P1-01 | Fix `referral_joined` rendering | 1 | P0 | COMPLETED |
| KH-P1-02 | Referral notification regression test | 1 | P0 | COMPLETED |
| KH-P1-03 | Ephemeral SQL test database + CI harness | 1 | P0 | NOT_STARTED |
| KH-P1-04 | SQL failures gate review (CI report vs merge-blocking) | 1 | P0 | NOT_STARTED |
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
| KH-P3-10 | Narrow low-risk grants | 3 | P3 | NOT_STARTED |
| KH-P3-11 | Type the `Invalidate` typedef | 3 | P3 | NOT_STARTED |
| KH-P3-12 | Document cropper/startup/account deletion | 3 | P3 | NOT_STARTED |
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
