# The loading engine and the caching policy

How a Khatwa screen behaves while it waits: **nothing flashes, nothing stale,
and a failure tells the truth.** This is the write-up for the no-flash engine
(`lib/ui/widgets/design/khatwa_skeleton.dart`, `khatwa_load_gate.dart`), the
hybrid caching rule it sits on, and what a phone still has to prove.

## 1. The three rules

Every data-driven screen follows the same three rules, in this order. They live
in one place — `KhatwaLoadGate` (value-driven) and `KhatwaLoadingPlaceholder`
(the same rules where a screen already branches on `hasValue` itself):

| # | Rule | Why |
|---|---|---|
| 1 | **Existing data always wins.** If the provider has a value — a warm read, a Realtime push, a background refresh with the old value still in state — it paints immediately. No skeleton ever appears over data that exists. | This is what makes a Realtime update and a refresh feel instant instead of "reloaded". It is also why the app never flashes during an `invalidate`. |
| 2 | **Nothing yet → nothing for 300 ms, then the skeleton.** The first 300 ms show no loading UI at all. A read that lands inside the window produces no skeleton, no spinner and no flicker; the screen simply appears. | A skeleton that appears for 80 ms is a *worse* experience than no skeleton. The gate makes the loading UI a function of the real wait. |
| 3 | **A failure with no value → one sentence and «إعادة المحاولة».** The gate's error state names the problem and re-runs the read. A skeleton is never left spinning. | "DO NOT swallow errors": a failed read that looks like a slow one is a lie, and the member has no way to retry. |

A failure **after** data has arrived keeps showing that data — a working screen
is not blanked by a refresh that failed. Pull-to-refresh reports the failure
with one clear toast («تعذّر تحديث البيانات. حاول مرة أخرى.») and keeps the
old rows.

The state change is a **150 ms cross-fade** (`AnimatedSwitcher`), so a skeleton
dissolves into real content rather than snapping.

## 2. Skeletons are drawn at the size of the widget they stand in for

`KhatwaSkeleton` takes raw `width`/`height`/`radius` — not a shape name — for one
reason: a placeholder 4 px shorter than the real widget makes the layout jump the
instant the data lands, which is exactly the flash this engine exists to remove.
Each screen's skeleton therefore lives **next to the widget it mirrors**, and
quotes its geometry:

| Skeleton | Mirrors | Geometry it keeps |
|---|---|---|
| `_TodaySkeleton` | the Today card, stats row and emerald Adhkar card | card radius 24; the stats cards' 80 px height, radius 16 and 8 px gaps; the Adhkar card's radius 26 and compact height |
| `_GroupListSkeleton` | `_PublicGroupCard` | 16 px padding, radius 20, the 56×56 tile with radius 17 |
| `_RankingSkeleton` | `_Podium` and `_RankRow` | podium block radius 24; rows `14/12` padding with a 32 px rank circle and a 44 px avatar |
| `_StatsSkeleton` | `_QuickStats` | radius 18, `11/4` padding, four cells split by 1 px hairlines |

The shimmer is one sweep of the theme's own soft tint (no second palette, day or
night), and it degrades to a **flat fill** when the phone asks for reduced
motion. Every skeleton is wrapped in a `RepaintBoundary`: the sweep repaints on
every frame and nothing outside it changes.

## 3. Buttons: disabled, spinner inside, same shape

`KhatwaButton` (and `KhatwaGoldButton`, `_GsPrimaryButton`) take `busy` +
`busyLabel`. While busy the control is dead, a spinner sits **inside** it, and
the label stays laid out underneath in a `Stack` — so the button's size is
fixed and a second tap cannot get through. That is the client half of the
double-tap guard; `idempotency_key` and the server's own state checks are the
other half.

**One deliberate exception:** «أنهيت وردي». Finishing is queued offline on
purpose (PRD §15.4), so it is *not* a wait on the server: the card shows its
optimistic state and «سيُزامَن» instead of a spinner. Nothing else changes. The
queue is drained on the next load, and the server accepts a claimed finish for
**today or yesterday** only (PRD §16.15): an older entry is refused with
`wrong_day` and dropped, because a closed day is never reopened.

## 4. The caching policy (hybrid, and deliberately split)

| Data | Policy | Where it comes from |
|---|---|---|
| Today's wird (`todayWirdProvider`), the group's day view (`groupDayProvider`), the leaderboards (`groupLeaderboardProvider`, `globalLeaderboardProvider`), the member's groups (`myGroupsProvider`) | **Network-first; fresh answer always replaces.** Saved rows (when present) paint the real screen immediately and a silent network refresh replaces them; a mutation invalidates immediately (`KhatwaInvalidation`), and Realtime pushes bypass the gate entirely (rule 1). Offline, the same screens keep the saved rows with no card/skeleton. | Supabase + `GroupDayStore` offline fallback |
| The member's profile (name, photo), the mushaf reading position and downloaded pages, the appearance and reading-direction settings, the reminder times | **Cache-first.** They are the member's own device facts: they paint on frame 1 from local storage, then the server read (when there is one) updates the cache silently behind them. | `SharedPreferences` through the existing stores (`name_cache`, `avatar_cache`, `mushaf_*`, `theme_mode_controller`, `reminder_prefs_store`). |
| Today's assignment **as an offline fallback** | The `GroupDayStore` row is written on every successful read and used **only** when the read fails (and only when it is *today's* row — a cached range from yesterday is a lie and is ignored). | device storage |

There is no third-party cache package, and no TTL layer: the policy is "the
server is the truth for anything dynamic, the device is the truth for anything
that is the member's own". `keepAlive` is kept on the providers that hold a
*session* view (`myGroupsProvider`, `todayWirdProvider`, `groupDayStore`) — it
is not what made data stale; missing invalidation was, and that is now the one
helper's job (`lib/logic/providers/invalidation.dart`).

## 5. Offline actions

A tap that needs the server and cannot reach it says so, in Arabic, and offers
the action again — it never spins forever:

- **The refusal is named.** The repositories map a socket failure, a timeout and
  a dropped connection to `GroupError.offline` / `PointsError.offline` — one
  kind, distinct from any server *answer* — and the UI shows
  «لا يوجد اتصال بالإنترنت. يرجى المحاولة لاحقاً.» instead of «حدث خطأ».
- **Finishing the wird stays the exception** (queued locally, «سيُزامَن»).
- Create group, the bid sheet, every admin save and the join flows all re-enable
  their control and keep what the member typed.

## 6. Verified, and what a phone still has to prove

`test/ui/khatwa_load_gate_test.dart` (run by CI) holds down the rules that a
widget test can:

- a load that finishes inside 300 ms **never** draws a skeleton;
- a load slower than the gate draws it — at 299 ms nothing, at 300 ms the
  skeleton;
- data that already exists paints at once, including mid-refresh
  (`isLoading` with a previous value);
- a failed first load shows the honest sentence and a working Retry;
- the skeleton shimmers, and goes flat under reduced motion;
- a busy button keeps its exact size, shows a spinner inside and eats a second
  tap.

A device must still prove: the real 2-second-delay pass (skeleton at 300 ms),
the Realtime pass (Device B finishes → Device A updates instantly, no skeleton),
the airplane-mode pass on Rankings (honest error + Retry) and on the bid sheet
(«لا يوجد اتصال بالإنترنت»), and that the Today card's content-driven height does
not visibly shift when the skeleton is replaced.

## Pull to refresh

Every **dynamic** screen can be pulled down to re-read itself: Today, the Groups
tab (discovery + the caller's groups), Group (all three tabs: members/done,
bids, group streak and khatmah progress), Rankings, Profile, Statistics, the
Mushaf tab (today's wird card/reading position), and the notifications and
group-log sheets. The rule is the cache rule, said with a gesture:

- the gesture **reloads** every provider the screen is made of (network-first
  `reload()` methods on the async notifiers, or invalidate + await `.future`),
  so the spinner is up exactly as long as the work takes — never a fake 600 ms,
  never a spinner that outlives the data;
- a failure shows one clear toast («تعذّر تحديث البيانات. حاول مرة أخرى.») and
  the old data stays on screen; nothing fails silently;
- lists use `AlwaysScrollableScrollPhysics`, so a short page (a single card, an
  empty state) still pulls;
- the spinner is the app's emerald, never the framework's blue.

Static surfaces are excluded on purpose: the Mushaf reader, Studio/Admin
settings and every sheet that is a form. A settings page that re-reads on a
gesture is a page that can lose what the admin typed.

The notifications sheet is a sheet, so the pull lives in the shell:
`showKhatwaSheet(onRefresh: …)` wraps its scroll view in the same
`RefreshIndicator`; a sheet that passes nothing behaves exactly as before.
