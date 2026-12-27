# Reports & penalties — design of record (2026-12-15)

Status: **the schema, the RPCs, the UI and the sanction ladder are built**; the
reports/penalties screens are reachable from group management and from the
app-admin dashboard, the ladder's presets and its suspension enforcement are
server-side, and the countdown is measured against the server's own clock. The
release is on hold; nothing here is shipped.

## Who may reset points or pages (owner's decision)

| Actor | Scope |
| --- | --- |
| **App admin** (`profiles.is_app_admin`) | Any user, any group, or globally. Always allowed. |
| **Group admin** (`is_group_admin(p_group)`) | Only members of **that** group (`p_group` required), never across groups. |
| Regular member | Never. |

## The RPCs

```
admin_reset_user_points(p_group uuid, p_user uuid, p_scope text, p_reason text)
admin_reset_user_pages (p_group uuid, p_user uuid, p_scope text, p_reason text)
```

* `SECURITY DEFINER`, `search_path = ''`; first line refuses anyone who is
  neither an app admin nor an admin of `p_group` (`forbidden`, 42501).
* `p_scope` is `'group'` or `'global'`. Group admins may not pass `'global'`.
* `p_reason` is required (≥ 5 chars), sanitised and stored verbatim.
* Every call appends one `app_admin_actions` row: actor, target, scope, reason,
  timestamp, and the numbers before/after.
* Idempotent: a second call with the same marker state changes nothing but still
  records that it was asked.

## Why a marker, not a delete

`recompute_day_points(group, day)` rebuilds the daily ledger rows from the
completions and assignments that still exist, and `credit_referral_points`
rebuilds the referral row from the `referrals` row. **Deleting ledger rows is
therefore undone by the next recompute.** The reset is two things:

**1. A persisted marker** — `public.member_resets`, one row per member per kind
(`points` / `pages`) per scope (`group_id is null` = global), carrying
`reset_at`, `reset_day`, `reset_by` and `reason`.

**2. A guard** — BEFORE INSERT triggers on `points_ledger` and
`leaderboard_days` call `points_reset_at(group, user)` and return `NULL` for any
row whose event is at or before the marker. The event is a finished wird's own
`finished_at`, or — for a group-less row such as an invitation bonus — the
Damascus midnight of its day.

The long bodies of the recompute functions are deliberately **not** touched:
*the table is the rule*. That is what makes it hold for every writer, including
one added next year.

* the marker is written in the same statement-sized breath as the delete, so
  "before the reset" means exactly the same thing to both;
* `points_reset_at` takes the **greatest** of the member's global marker and the
  one for that group, so a group-scoped reset never touches the invitation
  bonus (`group_id is null` never matches `r.group_id = p_group`);
* `reset_at` is a timestamp and every comparison is done in Asia/Damascus — a
  reset at 23:59 and a recompute at 00:00 agree on what "before" means;
* `admin_reset_user_pages` moves `personal_page_pointer` to the group's
  `current_group_page`, which is the documented rule
  `least(greatest(pointer, group_page) + pages_per_day, 604)` — the next wird
  starts at the group's own page, with no backlog owed and no pages skipped
  ahead. It records a `pages` marker as the decision's own trail; the pointer is
  the effect. Neither reset rewrites the member's past days, so history stays
  honest.

## Who may see a report (owner, 2026-12-15)

| Actor | Sees |
| --- | --- |
| **App admin** | Every report, in every group, **with** the reporter's identity. |
| **Group admin** | Reports **of their own group only**, **with** the reporter's identity. |
| Regular member | Nothing — a report never leaves its group (RPC + RLS). |

The reporter's identity is therefore visible to the group's own admins (that is
who acts on the report) and to app admins. It is never shown to the **target**.
`group_reports` already returns the reporter to the group's admins, so no change
to that behaviour is needed — the earlier draft of this note said otherwise and
was wrong.

## Built and verified

Migration `20261215030000_member_resets_and_admin_reset_rpcs.sql`;
`supabase/tests/batch_8_member_resets.sql` (18 checks, all green live) covers
the permission matrix, the scoping (a group reset leaves the other group and the
invitation bonus alone), the recompute guard, idempotency, midnight-safety, the
pages pointer, the audit trail and the marker table's grants.

## Admin totals adjustment (2026-12-26)

A companion to reset for corrections that are not zero: `admin_adjust_user_totals`
(app admin only, global, written reason required, audited as
`user_totals_adjusted`). The admin chooses a new lifetime pages total and/or
points total, in either direction:

- **Pages reduction** removes the newest credited `page_reads` and recomputes
  the touched days; any residual historical pages that predate `page_reads` are
  carried by a durable negative `member_adjustments` row (so the old
  `insufficient_pages` failure is gone for every non-negative target). With
  `auto_points` on, points follow that recompute and remaining page-earned
  points are reduced proportionally for the residual; with it off the member's
  points are preserved (or set explicitly by a points target). Additions and
  points-only changes are durable `member_adjustments` rows, folded into
  rankings by `adjusted_global_points_days`, `global_totals`, `my_totals`,
  `user_points_balance`, `my_points_sources` and `admin_users_list`.
- Every call rolls back atomically on refusal (`invalid_target`,
  `nothing_changed`, `auto_points_requires_page_reduction`,
  `invalid_adjustment`), and a global reset clears the adjustments.
- Migration `20261226100000_admin_adjust_user_totals.sql` (refined by
  `20261227010000_feedback_round.sql`); test
  `supabase/tests/admin_adjust_user_totals.sql`.

## The sanction ladder — decided and built (owner, 2026-12-15)

The ladder is no longer an open question. Each rule below is a decision, and
each is enforced by `20261215100000_sanction_ladder.sql` and proved by
`supabase/tests/batch_12_sanction_ladder.sql` (48 checks).

1. **Presets, computed server-side.** The admin chooses a length at decision
   time: `mute` = 24 hours or 7 days; `group_ban` = 7 days or 30 days;
   `app_ban` and `suspend` = 7 days or 30 days. `sanction_preset_interval` owns
   the table, and `admin_penalty_apply` turns the preset into `ends_at` itself.
   A client-supplied `p_ends_at` is **refused** by name (`preset_required`), so
   a manipulated client cannot set an arbitrary window. A call that names no
   preset keeps the old indefinite behaviour, so a shipped client is never
   broken; an indefinite row is still liftable, and «no indefinite from the UI»
   holds because the dialog always names one.
   *(`app_ban` and `suspend` are the two kinds the owner's list did not spell
   out; they were given `group_ban`'s pair, because a suspension's «remaining
   time» only means something if it has an end. Flagged for confirmation.)*
2. **No automatic escalation.** Nothing reads history to decide: every decision
   is independent, and history informs the admin only.
3. **A suspension stops every member-facing write, server-side.** Reading — the
   wird, the mushaf, the group view, the boards — stays open. One BEFORE
   trigger (`refuse_suspended`) refuses the suspended member's own inserts on
   the tables the actions land in (finishing, bidding, encouraging, reporting,
   suggestions, redeeming, creating/joining a group) and an UPDATE guard covers
   profile edits; the app can also answer `account_suspended` when a bulk RPC
   would have been reached another way. One stable code, `account_suspended`,
   and no failed write leaves a partial row, a point or a streak behind.
4. **Expired sanctions stay recorded.** `active` and the server's own `expired`
   verdict are truth; there is no job, no cron and no cleanup that erases a
   record.
5. **The countdown is the server's.** Every read that shows a sanction carries
   `server_now` (`member_profile_summary`, `admin_penalty_list`,
   `my_sanction_state`), and `sanctionCountdown` measures against it — «بقي 3
   أيام», «بقي 5 ساعات», «بقي أقل من ساعة», never the device clock. The end date
   is the secondary detail.
6. **The report category stays a separate, required dropdown** — as built in
   `20261215090000_reports_penalties_ui.sql`.

## A report that names no group (owner, 2026-12-15)

The leaderboard shows members the caller may share no group with, so there was
someone to see and no way to flag them. That report is **not** a `reports` row
with a null `group_id`: `public.reports` is group-scoped on purpose and nothing
escalates out of it, and a null scope would have made every existing group read
answer "is this row mine" differently.

So it is its own table — `public.global_reports` — with its own reach:

- **Filed** by `report_user_global(reported, category, reason, details)`. The
  category is the same five the group form offers, the reason and the details
  are required and sanitised server-side, and self-reporting is refused by the
  call *and* by a CHECK.
- **Read** only by the app admin. `admin_report_list` unions the two queues and
  tags each row with its scope, so the admin sees one list; the app never gets
  a second screen for it. The table has no client grants, and every RPC opens
  with the `forbidden` guard.
- **Settled** by `admin_report_resolve`, which dispatches to the table the id
  belongs to, records who and how on the row, and appends
  `global_report_resolved` to `app_admin_actions`.
- **Deduped by an index, not a check-then-insert.** A partial unique index on
  `(reporter_id, reported_id) where status = 'open'` refuses the second open
  report; the RPC catches `unique_violation` and returns the row already there,
  so two requests that arrive together cannot both be filed and a retry is
  harmless.
- A suspension stops a global report like every other member-facing write (the
  same `refuse_suspended` trigger).

The form is **one widget** for both scopes (`showReportFormSheet`): the reported
member's name is context, never a field, and the scope lives in the caller's own
`onSubmit`, so the group form and the ranking's could not drift apart. The
ranking's app-wide profile sheet gained the entry row, and a group-screen report
is still filed exactly where it was.

`supabase/tests/batch_14_global_reports.sql` proves it (26 checks, green in the
isolated harness): reach, the dedupe, the unioned queue, the dispatch on settle,
the audit row, and that a plain member reads none of it.

## Built since

**The UI, 2026-12-15.** The old inline reports list in Admin Settings is gone;
the Supervision tab now has **one** entry to `ReportsPenaltiesScreen`, the same
surface the app-admin dashboard shows, so a report is decided in exactly one
place. The report form asks for the **category** as its own choice and it is
stored end to end (`20261215090000_reports_penalties_ui.sql`); the member sheet
carries the member's **sanctions history** — in the same one read it already
makes, visible to the member, an app admin, or the group's admin and withheld
from everyone else. `supabase/tests/batch_11_report_category_and_history.sql`
proves the round-trip and the visibility (12 checks, green in the isolated
harness).

## Built since

Migration `20261215050000_reports_penalties.sql` —
`supabase/tests/batch_8_reports_penalties.sql` (27 checks, all green live)
covers the permission matrix (regular member refused; a group admin's reach ends
at plain members of their own group; an app admin reaches everywhere), the
reporter's identity being returned to the group's own admins, the required
reason, a mute that answers `is_muted`, refuses the muted member's own nudge and
does not follow them into another group, a points deduction that goes through
the reset RPCs, a streak reset, a group ban and its lift, the `penalty` notice to
the target, the audit trail on apply and lift, the report's settlement recording
who and how, and that no client role can read `penalties`.
`20261215060000_nudge_respects_mute.sql` wires the mute into `nudge_member`, so
the decision actually stops the member acting.

## A report's day is a Damascus day, on a UTC server (owner, 2026-12-16)

`report_member`'s "one report per person per group per day" compared a Damascus
day against `r.created_at::date`. PostgreSQL derives that cast in the **session's**
timezone, and production's `TimeZone` is `UTC` — so between 21:00 and 24:00 UTC
(00:00–03:00 Damascus) the two dates differ, the predicate was false for a report
that really was filed today, and the same member could report the same person
twice in one Damascus day.

Found when a CI run happened to fall in that window: `phase_5_public_groups_reports_bans.sql`
failed on CI while passing locally (this phone's server runs `Asia/Damascus`),
and the same window explains the earlier `batch_8_member_profile_summary.sql`
flake. The fix is one predicate:
`(r.created_at at time zone 'Asia/Damascus')::date = today`
(`20261216000000_report_member_damascus_day.sql`).

`supabase/tests/batch_16_damascus_day.sql` holds it down in **any** hour: it runs
with the session timezone set to `UTC` (as production does) and plants the first
report at **00:30 Damascus today**, which is always 21:30 UTC *yesterday* — so
only the Damascus cast can match. The suite fails on the old function (it let the
duplicate through) and passes on the new one. The other day comparisons in the
schema were swept at the same time: `report_member` was the only one casting a
timestamp column, because every other day is computed once as
`(now() at time zone 'Asia/Damascus')::date`.

## Profile V2 and the sanction history (2026-12-25)

The V2 member profile screen no longer draws the sanctions/penalties section or
the «شجّعه» control (owner's ranking-handoff rules), and shared-group rows are
name-only. The server's `member_profile_summary` still carries the existing
`penalties`/`capabilities` shape for the admin/security contracts and the
existing SQL suites; the app simply does not render it in the profile. Reports
still open from the profile's red «أبلغ عن هذا العضو» button.


### 2026-12-27 — historical pages reduction and admin users ordering

* `remove_latest_credited_pages` removes the newest credited `page_reads` and
  recomputes touched days, but no longer raises when historical pages predate
  `page_reads`. `admin_adjust_user_totals` carries any residual reduction as a
  durable negative `member_adjustments` row, so reducing a member with only
  historical pages (for example 10 → 5) succeeds and keeps every total/ranking
  read consistent; auto-points also reduces remaining page-earned points for
  the residual proportionally. Covered by `admin_adjust_user_totals.sql`.
* `admin_users_list` orders by account creation time (newest account first),
  not last sign-in. The app-admin users section now has the same list/grid
  toggle as groups; grid cards show avatar/name/email/counts and open the
  member profile.
* Migration: `20261227010000_feedback_round.sql`.
