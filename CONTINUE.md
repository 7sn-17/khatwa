# CONTINUE — where to pick this up (branch `audit-batch-2`, PR #12)

**Release hold stands:** no version bump, no `main` merge, no APK/OTA, no catalog
change. The PR is a **draft**; the owner approves every merge.

## Read this first: the governance changed

`main` moved ahead on 2026-12-15 with the owner's **post-audit governance**
(merged here as `0a7e6c8`). Four rules now bind this work, and one of them
stopped it:

1. **Database change approval (new).** *Any* change to the live Supabase database
   needs **explicit owner approval**; verify on a scratch/branch database first.
   The migrations listed below were applied live **before** this rule landed — the
   owner should confirm them explicitly.
2. **Design preservation (new).** The existing design is approved and is
   *preserved, not redesigned*. A **new screen or substantial visual change**
   needs a design from an external design workflow, **owner-approved before
   implementation**, then implemented natively with screenshot evidence.
   → **This is why the member sheet and the image viewer were reverted** (`a8c0516`).
3. **No-Action Register.** Backend schema/RLS/RPCs, `ReminderService`, the mushaf
   reader, the shared UI engine and others must be *extended, never rebuilt* — and
   only through a roadmap task that names a *verified defect*.
4. **Branch isolation.** One task per branch, `prefix/…`, cut from the latest
   verified `origin/main`. `audit-batch-2` predates this and mixes several tasks.

**`docs/tasks/POST_AUDIT_ROADMAP.md` is the tracker, and it is a plan — not
authorization to execute it.** No task begins without the owner approving its
phase.

## Branch state (all pushed, CI now running again)

The owner **reviewed and ratified this batch** on 2026-12-15 — see the decisions
recorded in `docs/tasks/POST_AUDIT_ROADMAP.md` → *Progress Log*. In short: the
verified-defect fixes stay, the three live migrations are retro-approved (ask
before the next one), and the member sheet + image viewer are **approved as the
design reference**.

| Area | Where |
| --- | --- |
| **Day-end warning never fires on a finished day** (owner-reported defect) | `lib/logic/services/reminder_plan.dart`, `reminder_service.dart`, `wird_provider.dart` |
| Reminders: per-slot switches, day-end named, permission rows, test notification | `reminder_prefs_store.dart`, `reminders_screen.dart`, ARB |
| Reminder tap opens its group's Today | `reminder_service.dart`, `reminder_provider.dart` |
| **CI: a `pull_request` run must never publish** (verified defect) | `.github/workflows/ci.yml` (`detect`) |
| Reports & penalties: schema, 5 RPCs, effects, mute enforcement | `supabase/migrations/20261215050000_*`, `…060000_*` — 27 checks green live |
| `member_profile_summary` + shared groups | `supabase/migrations/20261215070000_*` — 16 checks green live |
| Inbox rows route (all types) | `lib/ui/models/notification_target.dart`, `notifications_screen.dart` |
| Reminders with no group known | `reminderKeysFor` in `reminder_plan.dart` |
| ~~Member sheet, image viewer~~ | **reverted** (`a8c0516`) — unapproved design |

## Blocked, and on what

* **E) Master Batch UI — BLOCKED on an owner-approved design.** The unified
  member sheet is a new surface; the image viewer is a new screen. Both need the
  owner's design reference first (rule 2). *Do not re-implement from scratch.*
  The reverted implementation is recoverable: `git show 662fbcf` (sheet),
  `git show 1d38223` (viewer).
* **Admin reports/penalties screen — same block** (new screen), on top of rule 2.
  Its backend is built and verified; only the screen is waiting.
* **Applying further migrations live — BLOCKED on explicit owner approval**
  (rule 1). The SQL to run is written and its suite is ready.
* **Whether the reminders work may be touched at all** — `ReminderService` is on
  the No-Action Register. The day-end-warning fix is justified (a verified,
  owner-reported defect). The A3 "no group known" change is **not** a named
  defect: the owner should confirm it or move it to a roadmap task.

## Next permitted steps (no new approval needed)

1. Confirm CI is green on the current head; fix anything the analyzer finds.
2. **Group-admin entry for the reports screen.** The app-admin dashboard now has
   a *reports* section, but a group admin has no route to
   `ReportsPenaltiesScreen(groupId: …)` yet. The existing inline reports surface
   in `admin_settings_screen.dart` (around its `adminReportsProvider` rows) is
   the natural place to add the row — and the old surface should be retired once
   the owner confirms the new screen replaces it.
3. **Per-user penalty history in the admin member sheet** — the screen's pieces
   are ready (`adminPenaltyListProvider` accepts a `userId`); only the sheet
   needs the section.

## Blocked on an owner decision

* **F) Reading-log validation — client fix and migration written; awaiting the
  owner's second approval.** Plan and audit: **`docs/reading-log-validation-plan.md`**.
  Done: `WirdReading` seeds only from the run's own device mark (keyed
  group+day) and the server's recorded origin; `completionDue` now requires this
  session to have advanced the run; migration
  `20261215080000_assignment_start_pointer.sql` and suite
  `batch_9_reading_and_undo.sql` (15 checks) are written. **Neither has run.**
  Two things are still open: (a) the suite must be verified on a scratch
  database — Supabase branching asks for a paid cost confirmation, so it needs
  the owner's go-ahead (or a scratch Postgres to point at); (b) explicit
  approval before the migration runs against production.
* **Any further new screen** (a redesign of the reports screen or the member
  sheet) needs an owner-approved design first.

## Pending UI items (owner asked for these to be recorded so nothing is lost)

1. **Group-admin entry to the reports screen.** Today only the app admin reaches
   it (dashboard → «التقارير والعقوبات»). Add the row in the group admin settings
   where the existing inline reports surface lives
   (`admin_settings_screen.dart`, its `adminReportsProvider` rows), then retire
   that older surface once the owner confirms the new screen replaces it.
2. **Per-user penalty history in the admin member sheet.** The plumbing is
   ready — `adminPenaltyListProvider` already takes a `userId`; only the sheet
   needs the section.
3. **The report dialog's category.** The server's `report_member` still writes
   `category = 'other'`; teaching it the five categories (`inappropriate`,
   `harassment`, `spam`, `cheating`, `other`) is a small separate RPC change that
   needs approval, after which the client dialog can offer them.
4. **Shared-group selector** on the member sheet when several groups are shared
   (the sheet already draws the chips and accepts `onSelectGroup`; the caller
   needs to pass it and re-open the sheet on the chosen group).

## Not started

* The remaining Master Batch UI polish the owner listed.

## Traps this branch paid for (do not re-learn)

* `flutter_local_notifications`: **never** `matchDateTimeComponents` — a repeat
  matches the next *time-of-day*. `test/logic/reminder_plan_test.dart` guards it.
* Never `_plugin.cancelAll()`: cancel by the app's own dated ids.
* Analyzer: `@immutable` on value classes, `cascade_invocations`,
  `avoid_escaping_inner_quotes`, `prefer_const_declarations`,
  `prefer_const_constructors`, `always_put_required_named_parameters_first`, and
  **80 columns hard** (`./tool/preflight.sh`).
* `tz.getLocation` in `main()` runs before `setUpAll` — initialize the database
  directly in `main`.
* A user may administer **3** groups at most (`too_many_admin_groups`).
* A **conflicting PR gets no `pull_request` run at all** — CI can only report on
  a branch that merges cleanly with `main`.
