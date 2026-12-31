# Ranking, points, and the push tiers

## Ranking V2/V3 — the current tab (2026-12-25/26)

> This section supersedes the earlier five-board/filter description below.

- **One app-wide tab**, title «الترتيب» in IBM Plex Sans Arabic, help «؟» with
  two tabs: «النقاط» and «التصنيفات». No bottom-nav change; day/night follows
  the app settings.
- **Classifications, in order:** النقاط (default), الصفحات, الختمات, السلسلة,
  الدعوات. «النشاط الدوري» is gone.
- **Pages are completion facts + live reading (V3, dwell 25s from 2026-12-31):**
  finishing/marking the wird and completing a bid credit their pages immediately;
  `record_reading_page` credits a page only after the reader stays on it for
  **25 continuous seconds** (one cancellable Timer per page; leaving cancels and
  returning restarts), before «أنهيت وردي»; there is no 30-second display rule.
  The page behind the completion card never counts while it is open: finish
  leaves it uncounted and mazayada starts its 25s from that press. Live pages
  outside the assignment range count as extra pages on the pages board (kept
  when turning back), while extra points still follow the wird-done rule. A
  completed assignment credits its **full range** (backlog + today's due
  portion) for the pages board, counted once per member/day across groups, with
  **no daily cap**; backlog/late pages earn 1 point per two pages per day (due-only points: 2/page
  up to 20, cap 40 — no completion bonus). Undo keeps live-read pages and drops
  completion-credited pages. Older completed catch-up days from
  2026-12-25 were repaired by the backlog backfill. A frozen day cannot be completed;
  streak counters stay live on the board without waiting for midnight; the
  legacy `record_page_display` is a no-op. Past completions blocked by the old
  rule were repaired by `backfill_completion_pages()` (counts in
  `ranking_backfill_log`; closed-season badges reconciled where still
  correctable). See `docs/points-economy.md` and
  `supabase/tests/ranking_v3_completion_pages.sql`.
- **Fixed seasons:** أسبوعي = Saturday–Friday (Asia/Damascus), شهري = calendar
  month, كل الأوقات = lifetime. السلسلة has no period. Sliding pill ~380ms and
  reduce-motion aware; the selected pill is flat (a subtle border, no blur
  shadow) so all three segments render identically without clipping. Countdown
  reads «باقي على نهاية الأسبوع/الشهر N أيام»; on the last day only «اليوم
  الأخير» with a live HH:MM:SS in server time.
- **Classification chips** are a guarded horizontal scroller with an enlarged
  hit area and `AlwaysScrollableScrollPhysics`: a drag that starts on the chips
  row (or its padding) scrolls chips and never changes the bottom tab. Other
  horizontal scrollers in the app use the same `KhatwaHorizontalSwipeGuard`.
- **Board data:** `get_ranking_board(classification, period)` from
  `ranking_values` over `global_points_days`/`global_totals`/`referrals`/
  `khatmah_members`; `my_ranking_position`; `ranking_season_clock`;
  `snapshot_ranking_places` writes the daily places for the movement arrows.
  Weekly movement compares the live place with the current week's start-day
  (Saturday) snapshot, and monthly with the current month's start-day snapshot
  — from the beginning of the current season until now, never against the
  previous week or month; if the exact start-day snapshot is missing, the
  earliest snapshot inside the season is used instead of falsely reporting
  «ثابت». All-time compares with the earliest recorded snapshot (app start).
  Late writes and backfills refresh affected snapshots, and past-day all-time
  snapshots are computed from that day's dated facts. Ties: metric,
  then active days, then pages, then shared `rank()`.
- **Podium + rows + movement arrows** match the reference. The podium is used
  for every non-empty board (1, 2 or 3 people too; missing steps are empty
  spacers so first place stays centred), with a small 10px gap before the rows
  card. Its entrance rises the steps in sequence (staggered ~950ms,
  transform/opacity only); **seven small, subtle golden stars twinkle
  continuously** (appear, fade, drift a couple of pixels, reappear — painted
  opacity/offset only, one controller, no per-frame layout or saveLayer).
  Reduce-motion shows the final state immediately with a few static subtle
  stars. Each step shows the value, then the classification's unit word with
  its icon («صفحة»، «نقطة»، «ختمة»، «يوماً»، «دعوة»). Names, row names and the
  my-rank name use the shared `KhatwaFitName`: shrink until the **whole** name
  fits one line at a 10px effective readable minimum, then allow up to two
  centred lines at that minimum before ellipsis is ever a last resort. The
  **my-rank card is in-flow at the end of the list**, emerald hero gradient,
  radius 18, flat, avatar 44, «ترتيبك N من M» with gold «أنت», the user's own
  value + icon on the left for the selected classification/period, then the
  name and scope • period; no progress bar, no «ينقصك».
- **Empty state copy follows the selected classification** (pages, points,
  khatmahs, streak, invitations) and keeps the existing design; the scope-neutral
  wording works for a group board too.
- **Profile V2:** server sends real streak/join date on both general and group
  reaches; join date numeric (`12 / 3 / 2026`); no role row on the general
  board; no sanctions section; no «شجّعه» anywhere in profile; red report
  button stays; shared groups are name-only rows with no hint/count; week strip
  is labelled السبت…الجمعة (green check = done, x = missed, gold clock = today,
  future days empty) with no summary sentence; badges section after rows shows
  **earned badges only** with ×N/الآن/مكتسبة, never locked/progress.
- **Season announcements (2027-01-01):** the in-app weekly/monthly top-three
  popup names the actual month and year (`أوائل شهر ديسمبر 2026`), shows the
  week's two dates (`26 ديسمبر 2026 – 1 يناير 2027`) using standard Gregorian
  Arabic month names (يناير…ديسمبر, never Levantine names), and removes the
  repeated «الشهر المنتهي» from title/section/subtitle/podium; inbox/notification
  title/body carry the same dated wording and month/week labels.
- **Statistics — «مصدر النقاط» (redesigned 2026-12-31):** a sliding
  **«يومي» / «الكل»** selector; an animated donut with the total at its centre;
  only non-zero rows with circular library icons, coloured values and a gold
  total bar at the bottom; light/dark follow the app tokens and reduce-motion
  is respected. Rows cover الورد، المزايدة، نقاط التراكم، أذكار الصباح/المساء/
  النوم/بعد الصلاة/الاستيقاظ/أخرى، السلسلة، المكافآت (once only)، الدعوات،
  تعديلات النقاط، الخصومات، and «نقاط سابقة» only when a legacy remainder is
  non-zero. Zero rows never render; earning rules stay in the points
  explanation. «يومي» reads `my_points_sources_today` and «الكل» reads
  `my_points_sources`; the displayed total equals the itemized rows, the sum of
  those rows, and the adjusted ranking total. Rewards open
  `my_points_reward_details` (achievement: khatmah/legacy speed; encouragement:
  full week) and deductions open `my_points_deduction_details` (absence, freeze,
  administrative adjustment) with cause/value/date, daily filtering today and
  all-time filtering everything. All 16 badges remain in three groups (المواسم،
  كل الأوقات، الإنجازات) with locked state and progress from `my_badge_stats`;
  readings fit large fonts without clipping.
- **Badges/celebrations:** 16 badge artworks rendered from the approved
  `medalArt` SVG (`assets` not needed — `flutter_svg`); `BadgeCelebration`
  pops one at a time from `my_badge_celebrations`, plain dim + gold radial glow
  (never `BackdropFilter`), slow ~1.4s transform/fade spring that **settles
  completely still after the entrance** (no idle float/bob loop; the glow is
  static), reduce-motion respected, dismissed by «الحمد لله» and marked shown
  server-side via `mark_badge_celebration_shown`. Queued backfilled badges pop
  on the next app open; in-session awards refresh the queue after
  points/adhkar/pages. The member profile's avatar header keeps 28px of top
  headroom inside its scroll view so the gold ring and its 22px glow are never
  clipped at the viewport edge in light or dark.
- **Engine of the tab:** `lib/logic/providers/ranking_provider.dart`,
  `lib/data/repositories/ranking_repository.dart`,
  `lib/ui/screens/ranking/ranking_screen.dart`.

---

This step closes Stage D: what a group's size costs, what a page is worth, and
how the app-wide board is put together.

## The push tiers

A big group's chatter is load, so the server budgets it by the group's size. The
boundaries live in **one** function (`public.push_tier`) and in **one** app
constant (`kRealtimeMaxMembers`); no rule re-hardcodes them.

| Members | «صديقك أنهى» | A bid | Realtime |
| --- | --- | --- | --- |
| ≤10 | every finisher (≤10) | every bidder | on |
| 11–15 | first 5 finishers | first 5 bidders | on (no Realtime above 30) |
| 16–300 | first finisher only | first bidder only | off above 30 |

The 2026-12-31 owner rules replace the old first-3 tiers: the rest of each
group still gets the inbox row with `push_enabled=false`; first-bid rank is each
person's first bid of the day, increases keep that rank and send delta only;
undo removes unsent finish rows and sent rows stay deduped.

The bid cap holds at **every** size (owner, 2026-12-12): a busy small group
should not ring for every raise. It changed from "every bid in a group of 1–10"
because the four-person test group pushed all of them.

A row is never hidden by a tier: what is not pushed is still written, still
rendered into the inbox, and still counted by the bell. And the kinds a member
must not miss — a nudge, a warning, a group announcement, a join request or a
report, a khatmah finishing, an app broadcast — are **never** tiered.

Above 30 members the group carries no Realtime stream at all, so its day view
and ranking are refreshed by a pull. Nothing polls.

## What a page is worth (historical Stage D3 — superseded by Ranking V2/V3 above)

> The formula below is kept as history. Days from 2026-12-25 use Ranking V2/V3
> above; backlog/late pages count for pages and earn 1 point per two backlog pages per day.

`recompute_day_points` writes, for each member-day:

- **10 points a page read** (an assignment's pages plus a bid's extra pages);
- **+30** for finishing before 12:00 in Damascus;
- **+50** for a bid completed that day;
- Backlog/late pages count on the pages board and earn 1 point per two backlog
  pages completed per day; due points stay 2/page.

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
with **the economy itself**, in the order a day happens — each due page of
today's assignment (2 points per due page up to 20; backlog 1 point per two pages per day; no
completion bonus), extra reading (1 point a page, uncapped),
adhkar (10/10/5, cap 25), unlimited sublinear streak (`ceil(sqrt(days))`), and
rewards (15 full week, 100 khatmah) — then the five boards
follow, one heading each, and the tie rule closes the window in its own section.
Sections are separated by their headings and space, never by rules or boxes, and
a value sits on its own line under its label so a large system font wraps
instead of clipping. The copy restates `docs/points-economy.md`; a number a
screen *shows* is still the server's own.

A podium name is drawn **alone** and ellipsised — the old `( أنت )` suffix took
the width the name needed and cut long names in half. The caller's gold «أنت»
badge appears **only once**, inside the in-flow «ترتيبك» card at the bottom;
it is absent from the podium, the classification chips and the podium header.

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
4. A long name on the podium shows its own ellipsis; the gold «أنت» badge
   appears only in the bottom «ترتيبك» card, never under your podium name or
   chips, and tied steps at 1st/2nd/3rd show balanced overlapping avatars
   without names.
5. Tap a row on the app-wide board: the profile opens with no «شجّعه», and
   offers «أبلغ عنه» instead — the form opens, and sending it confirms.
6. Switch the scope to your group and tap a member who has not finished: the
   profile shows «شجّعه», and sending it settles to «شجّعته».
7. Pull the board down: it refreshes by hand (no live ticking).
8. Your own profile shows «الختمات المكتملة» beside pages, points and freezes.
9. In a group above 30 members, a member finishing does not update the roster by
   itself; a pull does.

## 2026-12-27 — tied podium

- Ranking board rows are grouped by the server's `place` (competition ranking
  from the shared `rank()`: ties keep the same place and the next place skips,
  e.g. two tied at 1st → next is 3rd). The podium groups every row whose
  `place` is 1–3 on its own step; tied users never sit on a higher step.
- A tied step shows overlapping avatars (up to three circles, then a `+N`
  bubble), with the rank medal below. Names show on one line if they fit;
  otherwise one name per line, with each name's verification badge.
- Three or more tied on a step open a bottom sheet listing each member as a
  row (avatar + name + value); tapping a row opens that member's profile. Two
  tied users remain individually tappable.
- Rows below the podium start after place 3, and rows plus the in-flow
  «ترتيبك» card keep the server's own place numbers.


## 2026-12-27 round 3 — dense ranks and tied podium without names

- Places now use dense ranking: tied members share a rank and the next
distinct rank is the next number (three tied at 1st → next is 2nd), applied
consistently in `get_ranking_board`, `my_ranking_position` and
`snapshot_ranking_places`.
- Tied podium steps show overlapping avatars only (no names, which cluttered
the podium); single-member podium steps keep their name and badge. Tapping a
tied avatar opens the tied-member sheet for any tie of 2+ (2 included).
- Visual balance on the podium: second/third avatars sit closer to their name
  (gap lowered) so a tied first step's avatars no longer appear lower than the
  neighbours; tied second/third steps reserve the hidden-name space so they
  stay on the same visual line as untied second/third instead of dropping below
  the next step. Ties are handled the same way at every podium step (1st, 2nd
  and 3rd); rows below the podium stay as they are.
- The caller's gold «أنت» badge appears only inside the bottom «ترتيبك» card,
  never under the chips or on a podium name.


## 2026-12-27 round 3 — default period all-time

The ranking opens on **كل الأوقات** (general) by default for every
classification (streak remains all-time only), and the period switch order is
كل الأوقات، شهري، أسبوعي.

## 2026-12-29 — historical ranking values, unified season standings and snapshot rebuild

- `ranking_values` now computes historical `weekly`/`monthly` values inside the
  requested day's `season_bounds`; only historical `all_time` accumulates
  through that day. A zero real value is still the only reason a member is
  hidden.
- `season_standings` uses `adjusted_global_points_days` and `dense_rank()`
  with the same ordering as `get_ranking_board`, so `close_season` badges match
  the displayed board. Previously closed seasons and already-granted badges
  are not revoked.
- `ranking_places` was rebuilt from launch (`2026-12-25`) through today with
  the corrected values; `snapshot_ranking_places` uses dense ranks.
