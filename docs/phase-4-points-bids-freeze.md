# Step: Phase 4 — bidding, points, freeze, and "keep it up"

**Date:** 2026-12-09 · **Status:** backend complete, verified against the live
project · **PRD refs:** §9 (freeze), §10 (bidding), §11 (points/ranking),
§12.2–§12.4 (notifications), §14.6–§14.9 (tables), §15.1 (jobs), §16.6, §16.20
**Migration:** `supabase/migrations/20261209160000_phase_4_points_bids_freeze.sql`
**Suite:** `supabase/tests/phase_4_points_bids_freeze.sql`

## What this step added

| Piece | What it does |
|---|---|
| `bids` | One row per member per day: the extra pages, active → completed / failed / cancelled |
| `points_ledger` | The ranking source and the freeze balance (`daily` rows, plus `freeze_purchase` rows) |
| `freezes` | A purchased freeze: 70 points, one per Damascus month, one stored at a time |
| `recompute_day_points()` | Rebuilds one group/day's points from the facts |
| `place_bid` / `complete_bid` / `cancel_bid` | Bidding |
| `buy_freeze` / `use_freeze` / `my_freeze` / `my_points_balance` | Freeze |
| `nudge_member` | The "keep it up" button, twice a day |
| `group_leaderboard` | Day / week / month ranking for a group |
| `finalize_group_day` (replaced) | Fails leftover bids, stands the streak still on a freeze day, settles points, queues the winner and the freeze announcement |
| `refresh_daily_stats` (replaced) | Now counts bids |
| trigger on `group_members` delete | Leaving cancels an unfinished bid (§16.6) |

## How it works

### Points are derived, never trusted
`recompute_day_points(group, day)` deletes that day's `daily` rows and rebuilds
them from the assignments, completions and bids the server already has:

```
attendance = 10 (the wird was finished)
pages      = least(billable, 20) + completed bid pages
             -- the mazayada part lost its cap on 2026-12-13, and the
             -- wird's own cap moved 10 → 20 the same day
             -- (20261213003000_mazayada_uncapped_points.sql,
             --  20261213004000_wird_cap_20.sql)
speed      = 5 when the wird was finished before 12:00 Damascus
             + 3 / 2 / 1 for the day's first / second / third finisher
total      = attendance + pages + speed
```

The economy, and the reasoning behind every line of it, is written down in
`docs/points-economy.md` (it replaced the ×10 + 40/30/20/10 + 20 formula this
step originally described, which the code never implemented).

Because it is a pure function of stored facts, a late offline finish, an undo,
or a bid that lands after the wordt all produce the same numbers — and the
midnight job can call it again without duplicating anything. The early bonus and
the finish order come from the **wird's** `completed_at`, never from a bid's.

### Bidding never gives a day off (§10.2)
The bid is always the pages **after** the member's own pointer
(`bid_start_page = assignment.end_page + 1`), and completing it moves that
pointer to the bid's last page. The group's `current_group_page` advances by
`pages_per_day` regardless, so tomorrow's wird starts after what they actually
read: they must read every day, and they re-sync when the group catches up. A
bid that is not finished by midnight is marked `failed` and costs nothing
(§10.3). The extra pages can never pass page 604 (§16.20).

### A bid is edited all day, and a completed one is a fact (§10.3.1)
`place_bid` is an upsert on the assignment, so raising, lowering and cancelling
are the same call and the member may use it as often as they like — the day's
commitment is one number, not a stack of rows, so the `friend_bid` notice, the
points and the pointer keep a single source.

It refuses a bid that is already `completed` (`bid_already_completed`). That was
a real loophole: the upsert used to reset a completed row to `active`, so a
member could read five pages, complete the bid, re-bid fifteen and complete
again, and the day was recomputed from a row that no longer described what was
read. A bid that counts can only be changed after `undo_wird`, which now also
returns the bid to `active` and recomputes the day. The pages are always clamped
to the end of the khatmah, and the client's stepper offers the whole remaining
khatmah rather than an arbitrary 20.

### Freeze stands the streak still (§9)
`use_freeze` only works on **today's pending** assignment, so it cannot be used
after midnight (§16.5). A frozen assignment is not a *miss*, so the personal
streak neither rises nor resets. In `finalize_group_day`, a day where everyone
else finished and one member froze is recorded as `froze = true, succeeded =
false` — the group streak does not grow and does not break. Buying checks the
ledger balance (≥ `public.freeze_price()`, 100) and the month, and writes a
−100 `freeze_purchase` row; ranking filters `source = 'daily'`, so spending
never lowers a ranking.

### Ranking uses the period only (§11.2)
`group_leaderboard(group, 'day'|'week'|'month', day)` sums `points_ledger` rows
inside that range only, and never the lifetime total. It is `security definer`
and refuses non-members, so it also works under the locked trust surface
(no table grants were added — all three new tables are RLS-on, policy-free and
revoked from `anon`/`authenticated`).

### Notifications
Five types were added to the `notifications_log` check constraint:
`friend_bid`, `winner`, `group_frozen`, `freeze_available`, `nudge`. Nothing is
sent from a trigger — rows are only queued:
- `friend_bid` and `nudge` when the action happens;
- `freeze_available` once a month when the balance reaches 70;
- `winner` and `group_frozen` from the midnight finalize, where a pending
  announcement is first deleted so a late offline finish rebuilds it honestly.

## What the client calls

```
place_bid(assignment uuid, extra_pages int) -> bids      -- before finishing
complete_bid(bid uuid) -> bids                           -- wordt first, else 'finish_wird_first'
cancel_bid(bid uuid) -> bids
buy_freeze() -> freezes                                  -- 'not_enough_points' | 'freeze_already_this_month'
use_freeze(group uuid) -> freezes                        -- 'freeze_too_late' | 'no_freeze'
my_freeze() -> (balance, price, active_freezes, used_this_month, can_buy)
my_points_balance() -> int
nudge_member(group uuid, user uuid) -> int               -- 'nudge_limit' after two
group_leaderboard(group uuid, period text, day date)
```

Errors are stable strings (raised with `errcode P0001`/`42501`/`22023`) so the
app can map them to Arabic text at the wiring step.

## Verification

Ran `supabase/tests/phase_4_points_bids_freeze.sql` against the live project —
all checks pass. It drives the real RPCs as four throwaway users: the exact
formula (attendance, the capped page and bid parts, the early bonus, the
podium), the pointer reaching the
bid end, day and week rankings, undo restoring the bid and the pointer, the
freeze cost and month limit, the group streak standing still, and the
announcements. The economy itself (and its own suite,
`supabase/tests/points_economy.sql`) is documented in `docs/points-economy.md`.

Two real bugs were caught by the suite and fixed:

1. **PL/pgSQL name collisions** — `period`, and the `user_id` OUT parameter in
   `group_leaderboard`, shadowed columns. Renamed the variables
   (`month_start`) and qualified the columns.
2. **`friend_bid` reached one member only** — the dedupe key was identical for
   every recipient, so `on conflict do nothing` kept only the first row. The key
   now includes the recipient.

## Files

- `supabase/migrations/20261209160000_phase_4_points_bids_freeze.sql` (new)
- `supabase/tests/phase_4_points_bids_freeze.sql` (new)
- replaced in place: `on_completion_inserted`, `on_completion_deleted`,
  `finalize_group_day`, `refresh_daily_stats`
- `supabase/README.md`, `tasks.md` (Phase 4 marked done)

## Not done in this step

- **The screens still read sample data** (`lib/logic/demo/demo_state.dart`). *(That file was deleted in the Stage B
  live-data pass; every screen now reads a real provider.)*
  Wiring اليوم / الترتيب / صفحة المجموعة to these RPCs happens at the end of the
  backend phase, per the agreed order.
- ~~Notification texts~~ — done: `send-notifications` has a `case` for each of the
  five new types and is deployed (version 4).
- **Global (cross-group) ranking** is deliberately not implemented: it would
  expose names outside your groups. Group ranking is complete; a general
  ranking needs a product decision about public groups (Phase 5).
