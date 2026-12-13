# Ranking, points, and the push tiers

This step closes Stage D: what a group's size costs, what a page is worth, and
how the app-wide board is put together.

## The push tiers

A big group's chatter is load, so the server budgets it by the group's size. The
boundaries live in **one** function (`public.push_tier`) and in **one** app
constant (`kRealtimeMaxMembers`); no rule re-hardcodes them.

| Members | «صديقك أنهى» | A bid | Realtime |
| --- | --- | --- | --- |
| 1–10 | the day's first 3 finishers | the day's **first 3 bids** | on |
| 11–30 | the day's first 3 finishers | the day's first 3 bids | on |
| 31–100 | nobody (in-app only) | the day's first 3 bids | **off** |
| 101–300 | nobody (in-app only) | the day's first 3 bids | **off** |

The bid cap holds at **every** size (owner, 2026-12-12): a busy small group
should not ring for every raise. It changed from "every bid in a group of 1–10"
because the four-person test group pushed all of them.

A row is never hidden by a tier: what is not pushed is still written, still
rendered into the inbox, and still counted by the bell. And the kinds a member
must not miss — a nudge, a warning, a group announcement, a join request or a
report, a khatmah finishing, an app broadcast — are **never** tiered.

Above 30 members the group carries no Realtime stream at all, so its day view
and ranking are refreshed by a pull. Nothing polls.

## What a page is worth

`recompute_day_points` writes, for each member-day:

- **10 points a page read** (an assignment's pages plus a bid's extra pages);
- **+30** for finishing before 12:00 in Damascus;
- **+50** for a bid completed that day;
- **0** for backlog pages — the part of an assignment that was owed from a
  missed day is off `billable`, so reading it earns nothing.

Being first is recorded (`finish_rank`) and shown; it is not scored. A finished
khatmah is an achievement counted in `khatmah_members`, never points.

## The app-wide board

The screen opens on **«الترتيب العام»** — the app-wide board is the default
(owner, 2026-12-12), because a ranking tab is about the whole app and it is the
one board that exists even for a member with no group. The filter sheet switches
to a group's board, and that choice is not persisted: every visit starts
general again. Nothing extra is read for the default: the group roster is only
fetched once a group board is actually shown.

**Five separate sorts, all precomputed:**

1. **النقاط الكلية** — all-time points across every group (`global_totals`).
2. **الختمات** — all-time finished khatmahs across every group
   (`global_totals.khatmahs`, moved by the archive trigger).
3. **النشاط الدوري** — points in a **rolling** window: today, the **last seven
   days**, or the **last thirty** (owner, 2026-12-14). Deliberately not a calendar
   week/month: `date_trunc('week')` restarts every Monday and `date_trunc('month')`
   on the 1st, so on those mornings the board was empty until someone finished a
   wird — which reads as broken, not as "a new week". The sub-filter's labels say
   «آخر ٧ أيام» / «آخر ٣٠ يوماً» for the same reason, and the metric under a name
   reads **«نشاط اليوم»** — the words, never a bare «N نقاط», which looked like the
   member's lifetime total. The number itself is on the «ترتيبك» card.
4. **السلسلة** — the member's best current personal streak across their groups
   (`global_totals.streak`).
5. **الدعوات** — confirmed referrals (`global_totals.invitations`): the friends
   who joined with the member's code **and** finished their first wird.

The **«؟»** beside the filter at the top of the screen explains all five
(`RankingHelpDialog`, owner, 2026-12-13): it belongs to the ranking, not to one
board's chips, and it names each board with a sentence and the tie rule. A podium
name is drawn **alone** and ellipsised, with a small gold «أنت» pill underneath —
the old `( أنت )` suffix took the width the name needed and cut long names in
half.

`get_global_leaderboard(sort_by, period, limit, offset)` answers all three, and
`my_global_rank` answers the caller's own line so the «ترتيبك» card never claims
a place it did not receive. The place is the true global place even for one page:
the window function runs before `LIMIT`.

**Ties are never decided by chance.** Every board orders by points, then by the
pages that earned them, then by who finished earlier — and equal on all three,
members **share** the place (`rank()`), so two identical days can never be split
by a UUID. The same rule applies inside a group (`group_leaderboard`). The
economy behind those points is in `docs/points-economy.md`.

`global_totals` is **live, not nightly.** It used to be reconciled only by the
`khatwa_global_totals` cron at 00:25 Damascus, so points earned during the day did
not reach النقاط الكلية until midnight — after the launch wipe the tab showed
**nobody** while the groups showed points (reported 2026-12-12). The row is now
maintained where the numbers change: an `after` trigger on `global_points_days`
(a member's day across every group) and on `khatmah_members` re-sums just that
member (`refresh_global_total_for`) after each insert, update or delete. The
nightly job stays as the reconciler for everything else.

Tapping a row opens a read-only profile: the numbers the board already showed,
plus the member's khatmah count. The **«شجّعه» button is drawn only inside a group
the caller belongs to**; on the app-wide board it is not drawn at all, because a
member there may share no group with the caller and a button the server would
refuse is a dead control.

## Device checks

1. Open الترتيب → the scope chip «الترتيب العام» shows the real board (names,
   places, points), not a "coming soon" note.
2. The **«؟»** sits beside the filter at the top, and opens the five-board help
   (scrollable, readable in both themes). Switch to «النشاط الدوري»: the
   day/week/month sub-filter appears and every row's metric reads
   **«نشاط اليوم»**; the other four hide the sub-filter.
3. Switch to «الختمات»: the list re-orders by khatmah count and its values read
   «N ختمة». Switch to «السلسلة» and «الدعوات»: each re-orders and shows its own
   metric.
4. A long name on the podium shows its own ellipsis, with the gold «أنت» pill
   underneath your own name — never a name cut short by a bracket.
5. Tap a row on the app-wide board: the profile opens with no «شجّعه».
6. Switch the scope to your group and tap a member who has not finished: the
   profile shows «شجّعه», and sending it settles to «شجّعته».
7. Pull the board down: it refreshes by hand (no live ticking).
8. Your own profile shows «الختمات المكتملة» beside pages, points and freezes.
9. In a group above 30 members, a member finishing does not update the roster by
   itself; a pull does.
