# The points economy, rebalanced

**Date:** 2026-12-12 · **Status:** designed and applied · **Migration:**
`supabase/migrations/20261212290000_points_economy.sql` · **Replaces** the
formula in PRD §10.4 (which promised 40/30/20/10 speed points and a ×10 page
price that the code never actually implemented).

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
      + least(billable, 10)    -- the wird's own pages, 1 a page, capped
      + bid_pages              -- every mazayada page, 1 a page, NO cap
      + 5                      -- your wird was done before 12:00 Damascus
      + 3 / 2 / 1              -- the day's first / second / third finisher
```

A day is worth **10–38** for an ordinary wird plus a small bid (usually ~15–26),
and more only when the member actually reads more — a perfect 30-day month is
about **800** on the wird alone. The four components keep their existing columns — `bonus_points` (attendance), `pages_points`, `speed_points` —
so every board, chart and screen that reads them stays true without a schema
change.

## The decisions, and why

- **Attendance is flat and unconditional.** Finishing the day's wird pays 10
  whatever the group's page count, *including on a pure catch-up day*. Owed
  pages still earn nothing page by page (missing a day must never pay), but a
  member who spends the day paying off a backlog did show up, and being told
  they earned nothing for it is how an app loses them.
- **The wird's pages are capped, not removed.** 1 a page up to 10 keeps the
  *day's* reading meaningful without letting a big group dominate the boards —
  the wird's page count is chosen by the group, so it must not decide the score.
- **A mazayada is paid in full, with no cap (owner, 2026-12-13).** Reading beyond
  the day is the member's own choice, page after page, so every page of it is
  recorded and paid 1. This is the part of a score a member can grow; the wird's
  own part stays comparable between groups.
  > The 2026-12-12 rebalance had capped it at ten as well. The owner removed that
  > cap on 2026-12-13: it is his product, and the mazayada is where the
  > competition should reward effort. `recompute_day_points` is the only place
  > that changed (`20261213003000_mazayada_uncapped_points.sql`); the stored page
  > counts never had a cap, so nothing else moved.
- **A bid is paid once.** No flat bonus: the bid is extra reading, not a second
  salary.
- **The early bonus and the finish order are the wird's own** (`completed_at`),
  never a bid's. A bid must not cost the place you earned at 10:00, and a late
  bidder must not steal it. `finished_at` in the ledger is the wird's.
- **No milestone points.** Streak milestones stay what they already are: a
  badge and a notification, once per member per milestone. Putting points in a
  second ledger source would mean two histories to keep in step — the kind of
  thing that grows a loophole.
- **The freeze price follows the scale:** 70 → **100** (~4 full days), in one
  place, `public.freeze_price()`, which `buy_freeze`, `my_freeze` and
  `enqueue_freeze_available` all call. Nothing about the price is duplicated in
  SQL any more.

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

## What the client had to change

Only copy — the price and the values come from the server (`my_freeze().price`,
`pointsEarnedToday`, the leaderboard rows). The fixed strings that quoted 70 and
"a week" now quote the real economy, and the finish celebration no longer claims
a separate "+10 freeze points" that never existed.

## Verification

- `supabase/tests/points_economy.sql` drives the real RPCs and asserts every
  component: attendance on a catch-up day, the page cap, the bid cap, the early
  bonus, the podium, idempotency, the freeze price, and the tie-break.
- History was recomputed once in the new scale by the migration's backfill (the
  function is idempotent, so the backfill is safe to re-run).