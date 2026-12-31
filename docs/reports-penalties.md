# Reports & penalties — design of record (2026-12-15)

Status: **the schema, the RPCs, the UI and the sanction ladder are built**.
Reports and the penalties desk are **application-administration only**
(owner round, 2026-12-28): the reports/penalties surface lives in the app-admin
dashboard, group admins have no report queue or report notices, and every new
group or global report notifies all app admins. The ladder's presets and its
suspension enforcement are server-side, and the countdown is measured against
the server's own clock.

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

## Who may see a report (owner, 2026-12-28)

| Actor | Sees |
| --- | --- |
| **App admin** | Every report (group and global), **with** the reporter's identity; settles and deletes from the one reports desk. |
| **Group admin** | **Nothing** — no queue, no settle/delete, no report notifications. |
| Regular member | Nothing — `admin_report_list` refuses with `forbidden`. |

The reporter's identity is visible to the application administration only and
is never shown to the **target**. `report_member` and `report_user_global`
notify every `profiles.is_app_admin` through `notifications_log` type
`report_received`; group admins receive none. Legacy `group_reports` /
`review_report` remain on the server for older builds and their suites, but the
current app no longer exposes a group-admin reports surface.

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
6. **The report form asks only for a reason and details (owner, 2026-12-28).**
   The classification selector was removed; the app submits the compatible
   `'other'` bucket, while the server still accepts and stores the five
   historical categories from older clients. The form copy names «إدارة
   التطبيق» for both group and global reports.

## A report that names no group (owner, 2026-12-15)

The leaderboard shows members the caller may share no group with, so there was
someone to see and no way to flag them. That report is **not** a `reports` row
with a null `group_id`: `public.reports` is group-scoped on purpose and nothing
escalates out of it, and a null scope would have made every existing group read
answer "is this row mine" differently.

So it is its own table — `public.global_reports` — with its own reach:

- **Filed** by `report_user_global(reported, reason, details, [category])`.
  The current form sends no category choice (the server's compatible default
  is `'other'`); the reason and details are sanitised server-side, and
  self-reporting is refused by the call *and* by a CHECK. A newly filed global
  report notifies every app admin (`report_received`); an idempotent retry of
  the same open report does not notify again.
- **Read** only by the app admin. `admin_report_list` unions the two queues and
  tags each row with its scope, so the admin sees one list; the app never gets
  a second screen for it. The table has no client grants, and every RPC opens
  with the `forbidden` guard.
- **Settled** by `admin_report_resolve`, which dispatches to the table the id
  belongs to, records who and how on the row, and appends
  `global_report_resolved` to `app_admin_actions`. It can be **deleted** by
  `admin_report_delete`, which audits `report_deleted`, clears penalties'
  `report_id` references and removes that report's `report_received` notices.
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

**The UI, 2026-12-15 (superseded for report access on 2026-12-28).** The old
inline reports list in Admin Settings is gone; the app-admin dashboard keeps
the one `ReportsPenaltiesBody` surface, while the group-admin Supervision tab no
longer has a reports entry. The member sheet carries the member's **sanctions
history** — in the same one read it already makes, visible to the member, an app
admin, or the group's admin and withheld from everyone else.
`supabase/tests/batch_11_report_category_and_history.sql` proves category
round-trip (the server still stores older clients' categories exactly) and the
history visibility.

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

### 2026-12-28 — app-admin-only reports desk, penalty fixes, profile group

Owner device-test round:

* **Reports are application-administration only.** `admin_report_list`,
  `admin_report_resolve` and the new `admin_report_delete` require
  `is_app_admin`; group admins lost the reports entry and receive no
  `report_received` notices. `report_member` and `report_user_global` notify
  every app admin (deduped per report + admin; global retries do not notify
  twice) with push-enabled inbox+phone notices; tapping the phone notification
  opens the app-admin reports desk. Group admins and members receive nothing.
* **Report form and copy.** The classification dropdown was removed (reason +
  details only, server gets `other`); the recipient copy says «إدارة التطبيق».
* **Redesigned desk.** Clear Reports/Penalties tabs, status filter chips,
  report cards naming the reporter and target with scope badge and delete
  action, and a two-column penalty designer with descriptions, duration/amount
  presets, summary and double confirmation. Penalties have active/all filters
  and lift actions.
* **Penalty effects fixed and varied.** `pages_reset` calls
  `admin_reset_user_pages` (no longer resets points). `points_deduction` with
  `params.amount` performs a durable partial deduction through
  `admin_adjust_user_totals`; legacy empty params keeps the full reset.
  `streak_reset` also zeroes `streaks` and `user_progress`. `penalties.report_id`
  is no longer FK-bound to `reports`, so a penalty can settle a global report.
  The `penalty` notice payload carries `type`, `amount`, `preset` and `ends_at`,
  and `send-notifications` renders a specific title/effect line/duration/reason.
* **Report deletion.** `admin_report_delete` deletes a group or global report,
  audits `report_deleted`, nulls linked `penalties.report_id` and removes the
  report's `report_received` notices.
* **Profile and users ordering.** `member_profile_summary` returns
  `member_group` (active group brief) only to app admins; the app-admin
  profile shows the Group row, and ordinary members (including their own
  profile) receive no group field, so the row is absent with no leftover gap.
  `admin_users_list` now orders by application join date
  (`auth.users.created_at`, fallback `profiles.created_at`) with an explicit
  final `order by`, never last sign-in; the users section shows «انضم في …».
* **Warnings and broadcasts (confirmed).** `admin_warn_user` queues one
  `app_warning` row per warning; `send-notifications` pushes it and falls back
  to an inbox row when no device/push fails (subject to `FIREBASE_SERVICE_ACCOUNT`
  being configured). `admin_broadcast('in_app', …)` writes `app_announcement`
  rows already `sent` (popup on next entry + inbox); `('push', …)` writes
  `app_broadcast_push` pending rows for the dispatcher and also lands in the
  inbox on fallback.
* **Create-group privacy is mandatory (same round, later owner note).** The
  Create Group screen starts with no privacy selected (the previous invite-only
  default was removed); creating requires an explicit choice of public,
  private-by-invite-code, or private-by-admin-approval, showing «اختر خصوصية
  المجموعة أولاً.» when omitted.
* **Create-group spacing consistency (same round).** The icon grid's inherited
  `GridView` padding was removed (`primary: false`, `padding: EdgeInsets.zero`)
  so the icon choices start at the same 6px rhythm under «أيقونة المجموعة» as
  the colour choices under «لون الأيقونة», with no large empty band.
* **Follow-up device-test fixes (same round).** Report notifications explicitly
  set `push_enabled = true` and only target app admins; the phone notification
  tap opens the reports desk. The profile Group row is app-admin only (server
  returns `member_group` only to `is_app_admin`). The Groups screen's green
  actions card adds a centered group icon and the clear line «إن كنت تبحث عن
  مجموعة ولم تجدها، اضغط على الرمز وأدخل الكود، أو أنشئ مجموعة.», and the gap
  between the search bar and the first section is compact (12px) with or
  without a group.
* **Migrations:** `20261228050000_reports_admin_redesign.sql`,
  `20261228060000_admin_profile_group_and_join_order.sql`,
  `20261228070000_report_push_and_admin_group_row.sql`. **Edge:** deploy
  `send-notifications` v30 with `verify_jwt: false`. **Tests:**
  `reports_admin_redesign.sql` (38 checks) plus updated `batch_8`, `batch_11`,
  `batch_14`; full isolated harness green (397 checks).

## 2026-12-29 — historical adjustments, multi-day increase, full reset, admin screens

- **Adjustments correct the affected days.** `admin_adjust_user_totals` still
  removes newest `page_reads` first, then distributes any residual pages/points
  from newest to oldest over the member's dated `adjusted_global_points_days`
  balances, never making a day negative and preferring past days over the
  execution day. Each affected day gets its own dated `member_adjustments` row
  with the same reason. Pages and points are independent; `auto_points` follows
  the removed/reduced pages.
- **Reading progress follows page changes.** Decreasing pages moves
  `user_progress.page_pointer` and `group_members.personal_page_pointer` to the
  page matching the target, clears page credits above the target, reopens
  today's wird from the next page and keeps its range so retained pages remain
  counted; increasing pages moves the pointer and open-day range forward
  without creating completed days. Points-only changes never move the pointer.
  The legacy negative adjustment for Wajed Shaker was repaired generically by
  moving execution-day negative rows to historical days before that week.
- **Flexible increase:** `admin_adjust_member_days(p_user, p_reason, p_days)`
  accepts one or more past/today days with independent pages/points; future
  days are refused (`future_day_not_allowed`), duplicates/negative values are
  refused, and the dated distribution is audited on `user_totals_adjusted`.
- **Full reset:** `admin_reset_user_all(p_user, p_reason)` clears points, pages,
  personal streak, reading/mushaf position, assignments/tasks, completed
  khatmahs, badges/achievements, adhkar stats, freeze progress and related
  records, writes global `member_resets` markers so recomputes cannot resurrect
  old data, and audits `user_full_reset`. Account, group membership/roles,
  settings, bookmarks, verification badges and admin roles are preserved.
- **Independent admin screens:** `AdminAdjustMemberScreen` (decrease with
  historical preview/auto-points; increase with past/today day chips/date
  picker, equal distribution, per-day pages/points, live sums and totals match)
  and `AdminResetMemberScreen` (clear/keep summary, mandatory reason, final
  `showKhatwaConfirm`, busy guard) replace the bottom sheets in the app-admin
  dashboard/reports flows and invalidate affected providers after success.
- **Group profile access:** `member_profile_summary` allows an app admin
  non-member to read group context (`role`, `in_group`, `group_streak`,
  penalties capability) with null-safe `mine` capabilities; ordinary
  non-members still get `forbidden`.
- **Migration/tests:** `20261229160000_admin_adjust_ranking_full_reset.sql`,
  `supabase/tests/admin_adjust_ranking_fixes.sql`; Dart tests
  `admin_adjust_member_screen_test.dart`,
  `admin_reset_member_screen_test.dart`, `admin_group_profile_test.dart`.

## 2026-12-30 — admin screen UX, reading pointer and kick wording

- `member_profile_summary` now returns `reading_page` (the member's personal
  `user_progress.page_pointer`); the admin adjust screen receives it through
  `openMemberProfile`/`onAdjust` and shows the real page instead of «—».
- `AdminAdjustMemberScreen` is regrouped into clear cards: member summary in a
  2×2 stat grid, mode switch with hint, separate targets/totals/reason cards,
  tidy day cards with remove action, live total bar and a fixed bottom summary
  + execute bar. All existing controls/keys and server calls are preserved.
- Member-facing group notifications now say «المشرف» instead of «المدير» when a
  member is kicked, banned, approved, or told to rejoin by code.

## 2026-12-31 — admin adjust fixes, optional reason and safe reading position

- **Reason is optional:** both `admin_adjust_user_totals` and
  `admin_adjust_member_days` accept an empty/omitted reason (the UI labels it
  «سبب التعديل (اختياري)» and never blocks on it); empty is stored as an empty
  audit reason.
- **Explicit reading position:** both RPCs accept optional `p_reading_page`
  (0..604). When supplied, the adjustment uses the safe path: pages/points
  changes become durable `member_adjustments` (no deletion of `page_reads`,
  completions, bids or streak), `admin_apply_safe_pointer` sets
  `user_progress.page_pointer`, `group_members.personal_page_pointer` and
  `reading_positions`, and updates today's pending assignment so tomorrow's
  wird starts at pointer+1. This handles an accidental 25-page bid correction
  (pointer/pages → 120, next page 121) without breaking points, streak,
  completion or reading history. Without `p_reading_page` the legacy path is
  preserved for old clients.
- **Result confirmation:** RPCs return `reading_page_before/after`,
  `next_page_after`, before/after points and pages; the screen shows a
  «الحالة بعد التعديل» preview before executing and a result dialog with the
  server's actual before → after numbers after executing.
- **Screen UX:** summary 2×2, mode switch with hint, targets/totals cards, a
  dedicated reading-position card with live next-page hint, after-preview card,
  optional reason card, inline error banner and fixed bottom summary/execute
  bar. The screen also invalidates ranking/profile/admin surfaces after
  success.
- **Tests:** updated `supabase/tests/admin_adjust_user_totals.sql` (empty
  reason allowed), `mazayada_audit.sql` checks 6.1–6.3 (safe correction,
  preserved points/streak/history, multi-day increase with pointer and empty
  reason), and `admin_adjust_member_screen_test.dart` (empty reason,
  reading-position hint).
