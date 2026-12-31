# The points economy, rebalanced

## Ranking V2/V3 — the current economy (2026-12-25, completion credit 2026-12-26)

**Migrations:** `20261225010000_ranking_v2_points_pages_adhkar.sql`,
`20261225020000_ranking_v2_badges_seasons_ranking.sql`,
`20261225030000_ranking_v2_profile_badges_reads.sql`,
`20261226010000_ranking_v3_completion_pages.sql`,
`20261226040000_backlog_pages_and_ranking_movement.sql`,
`20261226050000_backlog_pages_no_extra_points.sql`,
`20261226070000_remove_wird_completion_bonus.sql`,
`20261226080000_live_reading_progress.sql`,
`20261226120000_ranking_period_movement.sql`,
`20261226130000_reader_live_dwell.sql`,
`20261228010000_one_group_schema.sql`,
`20261228020000_one_group_functions.sql`,
`20261228030000_transfer_advance_bids.sql`,
`20261228040000_pointer_live_and_backlog_points.sql`.
**History is never re-scored** except for the V3 repair that credits past
completions whose pages were blocked by the old 30-second rule (see below) and
the removal of the +10 completion bonus, which recomputes launch-day rows. The
earlier formula below describes days before 2026-12-25; days from 2026-12-25
forward use this one.

```
Daily points (per member, once per day across all groups):
  Wird      2 points per due page, up to 20 pages (cap 40; no completion
            bonus); live-read pages count immediately, backlog/late pages
            earn 1 point per two pages per day
  Extra     1 point per counted page (mazayada), NO daily cap
  Adhkar    morning 10 (Fajr–noon, half 5)
            evening 10 (Asr–midnight, half 5)
            sleep or prayer group 5, once daily (cap 25)
  Streak    unlimited, sublinear: ceil(sqrt(streak days)) on wird-completion day
  Rewards   +15 full week (7/7, Friday); +100 completed khatmah (604 pages)
  Base      wird 40 + adhkar 25 (65) + unlimited mazayada + streak + rewards
  Pages     counted wird + extra pages, no daily cap
```

- **No completion bonus.** Finishing the daily wird pays **no** extra 10
  points: the wird is 2 points per due page up to 20 pages (cap 40). Completion
  still unlocks extra-page and streak points, and weekly/khatmah progress.
- **Live page progress (25-second continuous dwell, 2026-12-31).** Every page —
  opening, turn or jump — counts only after staying on screen 25 continuous
  seconds, via one cancellable Timer per page (no periodic ticker, no per-second
  setState). Leaving earlier cancels; returning restarts from zero. The page
  behind the completion window does not count while the dialog is open; choosing
  «إنهاء الورد» never counts it, while «مزايدة» starts its 25-second timer from
  that press. A live page inside today's assignment counts on the pages board
  and earns due-page points before completion (`page_reads.is_live`). A live
  page outside the assignment range is recorded as an extra live page: it counts
  in the pages total/ranking (no daily cap) and is kept when the member turns
  back to an earlier page; it follows the existing extra-points rule (paid once
  the wird is done). Completion credits its full assignment range; undo keeps
  every live-read page and drops completion-credited ones.
- **No before-noon bonus and no first-three bonus.** Time of day never matters;
  only same-day completion. A completed assignment credits its full range for
  the pages board (no daily cap); backlog/late pages earn 1 point per two pages
  per day (odd page waits for the same day); due pages (or the member's own next
  pages when ahead) earn 2 points up to 20 pages/40 points per day. Streak points are unlimited but sublinear
  (`ceil(sqrt(days))`), and the full-week bonus is 15.
- **Completing the wird or a bid credits its pages immediately**, however the
  member read (own mushaf or in-app). A completed assignment credits every page
  in its task range, backlog included. There is no page-display timer; pages are
  credited once per reading cycle (`page_reads` + `page_credits`, keyed by
  `cycle_id`; credit claimed before page_reads; no daily cap). A transfer, bidder
  exception, re-read or re-sync never re-credits pages
  already credited in the same cycle; a new khatmah cycle is genuinely new
  reading and earns again (604 + 5 = 609). `record_page_display` is a legacy
  no-op.
- **Adhkar are completed item by item** (`record_adhkar_item`), with half/full
  group state derived on the server from canonical category totals (morning 29,
  evening 30, sleep 15, after_prayer 13 per prayer); after-prayer is five
  prayer sets (`fajr:item`, …) worth **1 point each, max 5/day**, idempotent per
  prayer/item; sleep 5, morning 10, evening 10, **adhkar cap 30/day** (base
  wird+adhkar+extra ceiling 105; ranking help says 70 base). Inhumanly fast taps
  are refused at **50 ms/repeat** (`too_fast`), a client start older than the
  7-day offline window is bounded, replays are idempotent, and offline sync is
  accepted within 7 days on its real day. Damascus Fajr/Asr windows are computed
  server-side with the same MWL/majority method; all five prayer hours
  (Fajr/Dhuhr/Asr/Maghrib/Isha) now drive the adhkar windows: waking
  Fajr–09:00, morning Fajr–18:00, evening 18:00–next Fajr, sleep Isha–next
  Fajr, after-prayer prayer→next prayer. `adhkar_window_for` maps a completion
  timestamp to its anchor day/window; sleep/Isha/evening completed before
  midnight keep the same anchor after midnight until Fajr, after Fajr a new
  window starts; pre-prayer after-prayer readings never count; repeated items
  and retries in the same window are idempotent; after-prayer is max 5 points
  (one per prayer). Local progress/offline sync use the same window anchor and
  the real completion timestamp; `my_adhkar_stats` today flags follow the active
  window (night anchor yesterday before Fajr) while streaks/days count completed
  anchors.
- **Points sources:** `my_points_sources` and `my_points_sources_today` name
  every source/deduction (wird, backlog, extra, morning/evening/sleep/after-prayer/waking
  adhkar, streak, rewards, invitations, positive adjustments, losses, and any
  legacy remainder) and its total equals the adjusted ranking day row and the
  exact itemized sum; legacy columns stay for old clients.
  `global_points_days` stores the adhkar breakdown per day.
- **Points source redesign (2026-12-31):** «مصدر النقاط» renders only non-zero
  rows (no `+0` rows and no earning-method rows; those live in the points
  explanation), with a sliding «يومي / الكل» selector, an animated donut/count
  with the total at its centre, circular library icons and coloured values, and
  a gold total bar at the bottom. Rewards appear once and open
  `my_points_reward_details`: achievement rewards (khatmah, legacy speed) and
  encouragement rewards (full week), each with reason, value and Damascus date
  and a sum equal to the rewards row. Deductions render with an explicit minus
  (`−20`, never `+−20`) and open `my_points_deduction_details`: absence, freeze,
  or administrative adjustment with reason, value and date, filtered to today
  in «يومي» and all deductions in «الكل», summing exactly to the losses row.
  Detail RPCs read the same `weekly_bonuses`/`khatmah_bonuses`/
  `member_adjustments` rows the source totals use, and historical `reward_points`
  (pre-ranking speed bonuses) are itemized as achievement rewards rather than
  hidden; any unallocated legacy total is shown as «نقاط سابقة» only when
  non-zero. Tests: `points_source_details_test.sql`, `backlog_points_test.sql`,
  `points_sources_complete.sql`, `test/ui/ranking_v2_test.dart`,
  `test/ui/points_details_sheet_test.dart`.
- **Deduction notices (2026-12-31):** any negative `member_adjustments` insert
  queues one immediate, deduped notification (`points_deduction` for
  absence/freeze, `points_deduction_admin` for administrative deductions,
  dedupe key `points_deduction:<adjustment id>`) through the existing outbox and
  `send-notifications`; absence/freeze notices ride the member's existing
  «السلسلة» switch, administrative notices have no switch and always deliver.
  The copy title is exactly «تم خصم من نقاطك» and the body is
  «تم خصم <المقدار بالعربية> بسبب <السبب>» (plain, no blame, no review
  sentence); tapping it (push or inbox) opens Statistics → «مصدر النقاط» on the
  deductions detail. Partial points deductions from reports emit only this
  `points_deduction_admin` notice (the legacy penalty row is suppressed), so the
  same deduction never appears twice. Clearing a deduction (late offline finish)
  removes its notice. Announcement and penalty dates use standard Gregorian
  Arabic month names (يناير…ديسمبر). Tests:
  `points_source_details_test.sql`, `send-notifications/render_test.mjs`,
  `test/ui/notification_target_test.dart`.
- **V3 audit and repair:** only completed assignments/bids count (pending and
  frozen days cannot leak pages), a frozen day cannot be completed, streak
  counters stay live on the board whenever a day/streak is recomputed, and
  `backfill_completion_pages()` credits past completions from 2026-12-25 onward
  whose pages were blocked by the 30-second rule or by the old backlog exclusion. It recomputes affected days,
  refreshes totals/badges/leader, reconciles affected closed-season badges where
  still correctable, refreshes movement snapshots, and records counts in
  `ranking_backfill_log` (also in `supabase/tests/ranking_v3_completion_pages.sql`).
- **Invitations** confirm after the invitee completes their **first wird**
  (`referral_qualifies`); both sides still receive the +5 link bonus once.
- **Freeze:** the price stays at **100** for now. Recommendation for the owner:
  raise it to **150** (~3 typical days at the new scale instead of ~2), pending
  explicit approval — not changed in this migration.
- **Worked examples (all verified by `supabase/tests/ranking_v2.sql`,
  `ranking_v3_completion_pages.sql` and `live_reading_progress.sql`):** 5-page
  wird + morning/evening + streak day 3 (2 points) = 32; 20-page wird + streak
  day 10 (4 points) = 44; 10-page wird + 15 extra + half morning + sleep +
  streak 1 = 46; a fresh completed 5-page wird credits 5 pages and 11 points (10
  page points + 1 streak) immediately; a completed 4-page bid adds 4 pages and
  4 points; the same page in two groups counts once; undo keeps live-read
  pages and drops completion-credited pages; frozen day = 0; base without
  mazayada 65 + unlimited mazayada + streak + rewards.
- **Ties:** primary metric, then more active days, then more pages; still equal
  share the place (`rank()`, never a UUID).
- **Badges and seasons:** 16 server-awarded badges, repeatable season counters,
  one-time achievements, the transferable all-time leader badge, fixed
  Saturday–Friday week / calendar-month seasons, and a server-backed celebration
  queue (`badge_celebrations` marked shown by `mark_badge_celebration_shown`).
  Past season champions are backfilled only from stored daily rows; full-week
  bonuses are not applied retroactively.

---

**Date:** 2026-12-12 · **Status:** designed and applied · **Migration:**
`supabase/migrations/20261212290000_points_economy.sql` · **Replaces** the
formula in PRD §10.4 (which promised 40/30/20/10 speed points and a ×10 page
price that the code never actually implemented).

> **Historical — superseded for days from 2026-12-25 by Ranking V2 above.**

## Why it was changed

The live economy was this: `pages × 10 + 30 (before noon) + 50 (any completed
bid)`. Three things were wrong with it, and the owner asked for a system that is
stronger, smaller and fairer:

1. **Volume decided everything, and volume is chosen by the group.** Two
   members reading their wird in a 5-page group and a 20-page group are doing
   the same thing — showing up — but the second scored four times as much, and
   the app-wide board mixes groups.
2. **The numbers grew without meaning.** A normal day was ~140 points, a month
   several thousand. A member could not read their own score.
3. **A bid paid twice** — its pages at the full page price *and* a flat +50 —
   while the finishing order (`finish_rank`) was recorded and worth nothing.

## The formula

```
total = 10                     -- you finished the day's wird  (attendance)
      + least(billable, 20)    -- the wird's own pages, 1 a page, capped at 20
      + bid_pages              -- every mazayada page, 1 a page, NO cap
      + 5                      -- your wird was done before 12:00 Damascus
      + 3 / 2 / 1              -- the day's first / second / third finisher
```

A day is worth **10–38** for the wird and the bonuses alone (a 5-page group's
day is about 23, a 20-page one 38), and **every mazayada page adds one more on
top of that, without a cap**. A perfect 30-day month is about **800** on the wird
alone. The four components keep their existing columns — `bonus_points` (attendance), `pages_points`, `speed_points` —
so every board, chart and screen that reads them stays true without a schema
change.

## The decisions, and why

- **Attendance is flat and unconditional.** Finishing the day's wird pays 10
  whatever the group's page count, *including on a pure catch-up day*. Owed
  pages still earn nothing page by page (missing a day must never pay), but a
  member who spends the day paying off a backlog did show up, and being told
  they earned nothing for it is how an app loses them.
- **The wird's pages are capped at 20 (owner, 2026-12-13).** A usual portion is
  paid in full, a page a point — 15 pages are 15 points, 20 are 20 — so reading
  more is always worth more. The cap is a ceiling for a very heavy daily load
  (25 pages pay what 20 pay): the wird's page count is chosen by the group, so it
  must not run away with the board on its own.
  > It was 10 until 2026-12-13, when the owner raised it to 20
  > (`20261213004000_wird_cap_20.sql`), so a real daily portion is paid in full.
  > The mazayada's own cap was removed the same day (see below), and history is
  > never re-scored: each day keeps the numbers it was scored with.
- **A mazayada is paid in full, with no cap (owner, 2026-12-13).** Reading beyond
  the day is the member's own choice, page after page, so every page of it is
  recorded and paid 1. This is the part of a score a member can grow; the wird's
  own part stays comparable between groups.
  > The 2026-12-12 rebalance had capped it at ten as well. The owner removed that
  > cap on 2026-12-13: it is his product, and the mazayada is where the
  > competition should reward effort. `recompute_day_points` is the only place
  > that changed (`20261213003000_mazayada_uncapped_points.sql`); the stored page
  > counts never had a cap, so nothing else moved. The ledger records that part
  > separately (`bid_points`, `20261213005000_points_breakdown.sql`) so the
  > member can see it in «تفصيل نقاط اليوم».
- **A bid is paid once.** No flat bonus: the bid is extra reading, not a second
  salary.
- **The early bonus and the finish order are the wird's own** (`completed_at`),
  never a bid's. A bid must not cost the place you earned at 10:00, and a late
  bidder must not steal it. `finished_at` in the ledger is the wird's.
- **No milestone points.** Streak milestones stay what they already are: a
  badge and a notification, once per member per milestone. Putting points in a
  second ledger source would mean two histories to keep in step — the kind of
  thing that grows a loophole.
- **The freeze price follows the scale (historical):** 70 → **100** (~4 full
  days), in one place, `public.freeze_price()`, kept for older builds and
  existing SQL suites. **Superseded 2026-12-29:** the new commitment-day freeze
  system in `docs/streak-freeze-system.md` no longer buys freezes with points
  and deducts 10 points per missed/protected day (floor 0).

## Ranking

- The period boards (day / week / month) stay the point: the sum of that
  period's daily rows only, never a lifetime total.
- **Ties are never decided by chance.** Points first, then the pages that
  earned them, then the earlier finish; equal on all three, members **share**
  the place (`rank()` instead of `row_number()`), so a UUID can no longer split
  two identical days. (`user_id` belongs in the outer `order by` — put it inside
  the `rank()` window and, being unique, it silently turns the rank back into a
  row number. `20261212291000_leaderboard_tie_rank.sql` fixed exactly that, after
  `points_economy.sql` caught it.)
- The app-wide board keeps its three sorts (all-time points, all-time khatmahs,
  a period's points) and gains the same page tie-break.
- Everything is still precomputed (`leaderboard_days`, `global_points_days`,
  `global_totals`) and the dashboard still reads one row; no client change in
  how the boards are read.

## The breakdown a member can see (owner, 2026-12-13)

The Statistics screen's «تفصيل نقاط اليوم» card shows what the day was made of:
the wird's own pages, the speed bonus, the mazayada, and the flat attendance,
each with its own colour and glyph, a donut whose middle says how much of the day
came from reading, and the day's total at the bottom. Every number is the
server's own — `my_stats` answers the four parts of every day, so the card costs
no request of its own, and the total it shows is the ledger's field, never a sum
computed on the phone.

That required the ledger to record the *mazayada's* part explicitly
(`bid_points`), because `pages_points` has always held the two page parts
together. A past day is backfilled with what it really paid, so the split is
honest for old and new days alike, and the row's identities are untouched:
`total = pages_points + speed_points + bonus_points` and
`pages_points = the wird's own + bid_points`.

## What the client had to change

Copy, and the breakdown — the price and the values come from the server
(`my_freeze().price`, `pointsEarnedToday`, the leaderboard rows, `my_stats`). The fixed strings that quoted 70 and
"a week" now quote the real economy, and the finish celebration no longer claims
a separate "+10 freeze points" that never existed.

## Verification

- `supabase/tests/points_economy.sql` drives the real RPCs and asserts every
  component: attendance on a catch-up day, the wird's cap, the uncapped
  mazayada, the early bonus, the podium, idempotency, the freeze price, the
  tie-break, and the breakdown (`my_stats`' four parts, and the row's own
  identities).
- History was recomputed once in the new scale by the migration's backfill (the
  function is idempotent, so the backfill is safe to re-run).


## 2026-12-27 — feedback round

* **Today assignment is ensured lazily.** `my_today_assignment(group)` now
  creates the member's same backlog+due row when the 06:00 batch has not made
  it yet (including after midnight before the batch), so Today shows the
  member's own pointer range instead of the group's upcoming range and
  Finish/Bid never silently no-op.
* **Admin totals reductions work on historical pages.** Pages predating
  `page_reads` no longer fail with `insufficient_pages`: newest credited
  `page_reads` are removed/recomputed first, and any residual is carried by a
  durable negative `member_adjustments` row. Auto-points follows recomputed
  page points and proportionally reduces remaining page-earned points for the
  residual. Add/points-only/manual targets keep their previous semantics.
* **Ranking movement baselines.** All-time movement compares with the earliest
  recorded `ranking_places` snapshot (app start), not yesterday. Weekly and
  monthly use the current season's start-day snapshot, or the earliest snapshot
  inside the season when that exact start day has none yet (so a new month is
  never falsely «ثابت»). See `20261227010000_feedback_round.sql`.

## 2026-12-27 — «مصدر النقاط» motion

- The يومي/الكل control now has a sliding selected pill (240 ms) and the
  content cross-fades between periods.
- The donut sweeps in clockwise and the center total counts up over 750 ms;
  the total row counts up with it. `MediaQuery.disableAnimations` makes all of
  these instant.
