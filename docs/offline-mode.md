# Full offline mode (2026-12-31)

Offline is not a reduced mode: the same screens, buttons, dialogs and reader
work with no connection and every action is saved with its **real local time**
and idempotency key, then synced in order when a connection returns.

## Client queue and sync engine

- `lib/logic/services/offline_sync_service.dart` holds:
  - `OfflineQueueStore`: one ordered, durable SharedPreferences list
    (`khatwa.offline.actions.v1`, sequence counter, bounded at 2000 actions,
    corruption-tolerant per entry). Every action stores `id`, `kind`, `seq`,
    `at` (real occurrence time), optional `group_id`, and payload.
  - Kinds: `complete_wird`, `undo_wird`, `place_bid`, `cancel_bid`,
    `complete_mazayada`, `record_mazayada_session`, `record_page`,
    `record_adhkar`.
  - `OfflineSyncEngine`: online-first mutations that queue on confirmed
    offline errors (and mark connectivity offline), order-preserving `syncNow`
    that stops at the first retryable failure so later actions never overtake
    an earlier one, persists partial progress after every success, drops only
    permanent server refusals (e.g. bidding off, expired day), and removes the
    matching legacy `PendingWirdStore` / `MazayadaSessionStore` entry on
    success. Old `PendingWirdStore`, `MazayadaSessionStore` and reading-activity
    queues are adopted once on first sync so an app update loses nothing.
  - `applyBidOverlay`: merges queued bid actions onto the cached/server
    `group_bids` rows so the member sees their bid, increase, cancel, finish
    and measured session immediately; the cache is refreshed from the server
    and the overlay disappears as actions land.
- Idempotency: wird completion key, measured session key, page credits,
  adhkar unique key; bid placement is idempotent at the same target; cancel is
  idempotent; confirm returns 0 if nothing is open. A retry/replay/offline sync
  never double-counts or re-notifies.
- Sign-out clears the queue and caches along with the other device stores.
- A mutation's `onChanged` bumps `offlineRevisionProvider`, invalidates the
  points/group families (optimistic UI updates immediately) and updates the
  WorkManager schedule.

## Server: late actions keep their real day

`supabase/migrations/20261231110000_offline_sync_server.sql`:

- `offline_client_time(timestamptz)` rejects times more than 15 minutes in the
  future (`invalid_client_time`) and clamps small skew; each action allows up
  to 7 days back on its own assignment/day.
- `complete_wird` and `undo_wird` accept optional `p_client_time`; a late
  offline finish applies to its assignment day, sets `completed_at` to the
  real time, finalizes the group day, refreshes the streak, snapshot and
  today's pending assignment when the pointer moved. A day frozen at midnight
  before the sync is repaired: the consumed freeze is returned, the absence
  penalty cleared, the freeze-used notice removed, and the day completed and
  scored.
- `place_bid`, `cancel_bid`, `complete_mazayada` accept optional
  `p_client_time`; `record_mazayada_session` validates `p_started_at`;
  `record_reading_page` accepts `p_seen_at` on its real day; `record_adhkar_item` (maps the real completion timestamp to its window anchor via `adhkar_window_for`; sleep/Isha/evening before Fajr keep the previous day anchor)
  accepts completions within 7 days and rejects future/too-old timestamps.
- Any old day touched refreshes today's pending assignment
  (`refresh_today_assignments`) so tomorrow's/current wird follows the pointer.
- `20261231120000_pointer_sync_and_session_refresh.sql` keeps the account
  pointer in step with completion and late measured sessions (trigger and
  legacy `complete_bid` update `user_progress.page_pointer`; late session
  refreshes today's assignment).

## Connectivity, battery and background sync

- `Connectivity.probe()` is one DNS lookup of the backend host (4s timeout),
  run on first frame, on resume, and on a single adaptive retry timer while
  confirmed offline (8/16/32/60s; cancelled on pause/dispose/online). No
  polling while online, no periodic UI ticker, no connectivity plugin.
- `ConnectivityWatch` reacts to confirmed offline/online transitions without
  showing any offline card/toast: it schedules the retry timer, and on
  reconnect immediately invalidates all dynamic providers
  (`KhatwaInvalidation.afterReconnect`) so the saved-data label disappears and
  the screens update without a tap, then drains the queue and bumps the offline
  revision. A small completion toast appears only if actions were waiting and
  the shell route is current (never over the reader).
- WorkManager: `OfflineWorkScheduler` registers one periodic task
  (`khatwa.offline.sync`, 15min, unique name) only while the queue is
  non-empty and cancels it when empty. The shared background dispatcher
  (`travel_service.dart`) handles it in a headless isolate by loading `.env`,
  initializing Supabase and running `OfflineSyncEngine.syncNow()`. It is
  Dart-only and reuses the already-shipped WorkManager plugin.

## Offline UI

- **No offline card, strip or announcement.** First entry shows the loading
  skeleton while the network read runs: success paints real data directly;
  failure paints the saved data on the exact same Today/Group/Mushaf/Adhkar/
  Prayer screens and design. The only marker is a small centred
  `OfflineSavedLabel` at the top of the wird card: «وضع عدم اتصال بالإنترنت
  (آخر بيانات محفوظة تُعرض الآن)» while `connectivityProvider == false`; it
  disappears the moment the connection returns and the screen refreshes. Weak
  loading (DNS still not confirmed offline) keeps its small top notice.
- **Mushaf screen:** unchanged; the Mushaf tab is as before (no added card).
- **Caches:** `GroupDayStore` caches my groups, today counts and group bids;
  `MyGroups` is network-first with saved-group fallback on failure;
  `groupsToday`, `GroupDay`, `TodayWird`, `WeekSummary` and `groupBids` fall
  back to cache offline. Pull-to-refresh on Today, Groups, Group (all tabs:
  members/done, bids, group streak, khatmah), Ranking, Profile, Statistics and
  the notifications/group-log sheets awaits real network reloads and shows
  «تعذّر تحديث البيانات» on failure while keeping the old data.
- Reader: every page uses one cancellable 25-second Timer (see
  `docs/mushaf-reader.md`); offline reads queue through the same ordered queue;
  reconnecting never closes or interrupts the reader. Reading position is one
  unified record: every exit saves the current page locally at once and
  uploads it (retried on reconnect/next launch/background); the latest moment
  wins across devices. Leaving the reader/app closes an open mazayada session
  (killed app sessions are recovered/closed on next launch); only a page whose
  25s dwell completed is counted.
- Bid sheet: state-aware (never/active/completed), shows old → new range and
  delta before confirm, disables every button and shows a spinner on the
  pressed action while in flight, inline Arabic failure and success toast;
  offline successes show the saved notice and overlay immediately.
- All similar server buttons audited: create group, join by code/public,
  finish/undo wird, finish mazayada, cancel bid, confirm bid, admin adjust and
  nudge guard with in-flight locks + spinners + failure sentences.

## Edge cases covered

- Connection drop mid-request: online-first catches offline, queues once;
  server idempotency absorbs a request that actually landed.
- Flapping connection: retry timer resets, sync lock prevents concurrent
  drains, per-action persistence keeps partial progress; background and
  foreground duplicates are idempotent.
- App kill/restart: queue, legacy queues and caches live in SharedPreferences
  and are adopted/synced on next launch; corrupted entries are skipped.
- Multi-day offline / midnight: server accepts up to 7 days on the real
  assignment day, repairs frozen/missed days, recomputes points/streak/day
  results and updates today's assignment; device drops an open mazayada that
  crossed midnight and refuses non-today sessions.
- Group change/wird change on another device: server remains authority; a
  stale action that can no longer apply is dropped on permanent refusal and
  the UI refreshes; pointers/cycles prevent double pages.
- Clock skew/manipulation: future >15min refused, future within skew clamped,
  old >7 days refused, assignment-day equality checked.
- Storage full/corrupt: per-entry decode guards, bounded queue, shared
  preferences failures are fail-soft; no silent loss in normal use.

## Verification

- `supabase/tests/offline_sync.sql`: late wird on its day, late page/adkhar,
  late bid/confirm pointer, frozen-day repair, late undo, future refusal.
- `supabase/tests/mazayada_audit.sql`: uncapped points/pages, live-credited
  session, notification first/increase/decrease/cancel/new session, undo live
  pages, safe admin pointer correction.
- `test/logic/offline_sync_test.dart`: ordered drain, stop on retryable,
  permanent drop continues, overlay active/complete/cancel, corrupted queue.
- `test/features/mushaf/reader_dwell_test.dart`: 25s dwell, cancel/restart.
- `test/ui/offline_saved_label_test.dart`: the single centred offline label
  (no card, no icon, no extra explanation).
- `supabase/functions/send-notifications/render_test.mjs`: addition wording.
