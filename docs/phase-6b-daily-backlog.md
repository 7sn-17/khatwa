# Step: Phase 6b — the daily backlog (nobody is left behind)

> **2026-12-28 update; points rule updated 2026-12-31:** backlog/late pages
> count in the pages ranking and earn **1 point per two backlog pages per day**
> (an odd page waits for a second backlog page the same day); due pages stay
> 2/page. A new joiner of a group ahead owes the full contiguous
> backlog from their personal pointer to the group's current wird end (no cap).
> Live in-app reading records every settled page turn immediately, moves the
> displayed start (`daily_assignments.current_page`, mirrored to `start_page`)
> to the reader's current page **both ways**, and keeps the personal pointer
> monotonic (furthest legitimately reached). The next day's assignment starts
> from that last stopped page (carrying an unopened missed day's start), not
> from the furthest pointer, so a page merely opened cannot erase the backlog.
> The trust rule still credits the whole assignment on «أنهيت وردي». Reading cycles (credits claimed before
> page_reads) prevent re-crediting pages already credited in the same cycle
> across a transfer, bidder exception or re-read. The old "join mid-khatmah
> starts at today's portion" rule below is historical. See
> `docs/one-group-system.md` and `docs/points-economy.md`.

**Date:** 2026-12-09 · **Approved by:** the product owner · **PRD refs:** §6.4,
§7.1–§7.2, §8.1, §10.2–§10.4, §11.1, §14.4, §16
**Migration:** `supabase/migrations/20261209202000_phase_6b_daily_backlog.sql`
**Suite:** `supabase/tests/phase_6b_backlog.sql`

## The hole

The 06:00 job built each wird from the member's own pointer:

```
end = personal_page_pointer + pages_per_day
```

so a missed day was re-offered on the next day, and the next, for ever. With 20
pages a day, one miss meant the member stayed 20 pages behind; the group's
schedule walked to page 604 while they were still on page 40. The group pointer
and the member pointer drifted irreparably, and "we all finish together" was
impossible.

## The rule

A member's wird now ends where **the group's portion for today** ends:

```
start = personal_page_pointer + 1
end   = least( greatest(personal_page_pointer, group_page) + pages_per_day , 604 )
```

The `greatest` is the whole trick, and it yields the three shapes:

| state | pointer vs group | what the member reads today |
|---|---|---|
| up to date | equal | today's portion only (61–80) |
| **behind** | lower | the unread backlog **plus** today, in one contiguous range (41–80) |
| **ahead** (bid) | higher | *their* next unread pages (101–120) — never a day off (§10.2) |

Because the backlog is always contiguous, **one "I finished" clears it all**. No
per-page bookkeeping, no partial states.

The group's portion never changes because of anyone's bid: a bid moves only the
bidder's own pointer.

## Every case, and what happens

| case | behaviour |
|---|---|
| missed a day | today's wird = yesterday's portion + today, shown to them as "متأخرات + وِرد اليوم" |
| missed a week | one range covering everything unread up to today's portion end |
| too far behind to finish before the end | they keep trying; when the khatmah closes they are simply marked **not completed** |
| joined mid-khatmah | pointer starts at the group's page → today's portion, no backlog (§6.4) |
| joined after 06:00 | the assignment is created on join, with today's portion |
| bid +10 | today: portion + 10 future pages; then *their* next pages daily until the group catches up (§10.2) |
| bid not finished | nothing lost; the group wird still counts (§10.3) |
| read ahead to 604 | nothing left to read; the app can show "أتممت الختمة" |
| behind on the last day | the last wordt covers their backlog up to 604; miss it and the khatmah closes without them |
| group pointer at 604 | the khatmah is **closed**: no assignments at all until a restart |
| restart | everyone back to page 1, backlog dropped, khatmah number +1 |
| pages/day changed | applies from the next 06:00; the backlog is measured against the new portion |
| the 06:00 job failed | the catch-up run distributes the same portion (the end derives from the group pointer, not a clock) |

## Points (owner's decision, 2026-12-09)

**Owed pages earn nothing.** Missing must never pay, and a member must not be
able to skip a day (losing only the streak) and then win the day by reading
double.

```
billable  = pages of today's portion + pages of a completed bid
owed      = pages in the assignment that sit before the day's portion start
pages_points = billable × 10
pages_read   = everything actually read (statistics and the certificate)
```

- A normal day: 20 pages → 200 + speed + before-noon bonus.
- A catch-up day (20 owed + 20 today): reads 40, **billed 20** → 200.
- A day with a +10 bid: reads 30, **billed 30** → 300 — the bid keeps its reward.
- A catch-up day with a +5 bid: reads 45, billed 25 → 250.

`daily_assignments` gained `due_start_page` / `due_end_page` (the day's portion
for the group) next to `start_page` / `end_page` (what the member owes), so the
app can label the three states without recomputing anything.

## What did not change

- The group's schedule: `current_group_page` still advances by `pages_per_day` at
  midnight, and the khatmah still closes at 604.
- The group streak, the freeze, the bids' mechanics, the completion trigger.
- The personal streak: `recompute_streaks` counts completed days since the last
  miss, so a day with no assignment (only possible after finishing at 604)
  neither grows nor breaks it.

## Verification

`supabase/tests/phase_6b_backlog.sql` freezes four groups at page 60 (one at
604) and checks the exact shapes: 61–80 / 41–80 / 101–120 / none, the due
columns, a normal day's 200 points, a catch-up day's 40 pages billed as 20, a
bid's ten extra pages billed in full (30 pages → 300), the day after a bid
starting at 131, a mid-khatmah join landing on today's portion, and a closed
khatmah staying empty across distribution runs.

All eight earlier suites re-run green: `phase_1_core_mvp`,
`phase_1_5_notifications`, `phase_1_7_robustness`, `phase_4_points_bids_freeze`,
`phase_5_public_groups_reports_bans`, `phase_5b_join_approval`,
`phase_5b_join_request_limits`, `phase_6_khatmah`.

## Files

- `supabase/migrations/20261209202000_phase_6b_daily_backlog.sql` (new)
- `supabase/tests/phase_6b_backlog.sql` (new)
- `PRD.md` (§7.1–§7.2, §10.4, §11.1, §14.4), `tasks.md`, `supabase/README.md`,
  `AGENTS.md` (the load-bearing note about the two pointers)