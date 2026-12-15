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

The **«؟»** beside the filter at the top of the screen explains the whole tab
(`RankingHelpDialog`, owner, 2026-12-13; expanded 2026-12-15): it belongs to the
ranking, not to one board's chips. Its first version answered "which board is
which" and stopped there, so the question the screen actually raises — «من أين
جاءت هذه النقاط؟» — was left open (owner's report, 2026-12-15). It now opens
with **the economy itself**, in the order a day happens — finishing (+10), the
wird's own pages (1 a page, up to 20), finishing before noon Damascus time (+5),
being one of the group's first three (+3/+2/+1), and every extra page read after
the wird (1 a page, with no cap) — then the day's range (10 to about 38, more
with extra reading) and the two things that pay nothing: backlog pages, and
achievements, whose khatmah is counted on its own board alone. The five boards
follow, one heading each, and the tie rule closes the window in its own section.
Sections are separated by their headings and space, never by rules or boxes, and
a value sits on its own line under its label so a large system font wraps
instead of clipping. The copy restates `docs/points-economy.md`; a number a
screen *shows* is still the server's own.

A podium name is drawn **alone** and ellipsised, with a small gold «أنت» pill
underneath —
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
refuse is a dead control. That is also where **«أبلغ عنه»** appears instead: the
app-wide board is the one place a member can be flagged without sharing a group
with the reporter, and that report reaches the app admin only
(`docs/reports-penalties.md`).

## Device checks

1. Open الترتيب → the scope chip «الترتيب العام» shows the real board (names,
   places, points), not a "coming soon" note.
2. The **«؟»** sits beside the filter at the top, and opens the help window —
   scrollable, readable in both themes. Its **first section is «من أين تأتي
   نقاطك؟»** with all six sources and the day's range; the five boards and
   «عند التساوي» follow. Switch to «النشاط الدوري»: the
   day/week/month sub-filter appears and every row's metric reads
   **«نشاط اليوم»**; the other four hide the sub-filter.
3. Switch to «الختمات»: the list re-orders by khatmah count and its values read
   «N ختمة». Switch to «السلسلة» and «الدعوات»: each re-orders and shows its own
   metric.
4. A long name on the podium shows its own ellipsis, with the gold «أنت» pill
   underneath your own name — never a name cut short by a bracket.
5. Tap a row on the app-wide board: the profile opens with no «شجّعه», and
   offers «أبلغ عنه» instead — the form opens, and sending it confirms.
6. Switch the scope to your group and tap a member who has not finished: the
   profile shows «شجّعه», and sending it settles to «شجّعته».
7. Pull the board down: it refreshes by hand (no live ticking).
8. Your own profile shows «الختمات المكتملة» beside pages, points and freezes.
9. In a group above 30 members, a member finishing does not update the roster by
   itself; a pull does.
