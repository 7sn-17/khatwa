# Stage C — notifications, complete and reliable

What this batch did, what it deliberately did not do, how it is verified, and
what only a real phone can prove.

## The shape of it

Two halves, and the split is the whole design:

- **The device owns the reminders.** Three Damascus times per group, chosen by
  the member, scheduled locally. No round trip, no push quota, no dependence on a
  dispatcher that runs every fifteen minutes. The server's own afternoon (16:00)
  and last-warning (22:00) reminders were removed for exactly that reason, along
  with `groups.remind_afternoon` / `remind_evening` and
  `enqueue_reminder_notifications`. The 06:00 wird is **not** a reminder: it is
  the day being handed out, the one thing the device cannot produce, and it is
  unchanged.
- **The server owns everything that needs server state** — a nudge, a bid, a
  friend finishing, the khatmah's progress, streaks and freezes, and the two new
  kinds below — because only the server knows them. Six switches decide **whether**
  each is delivered, and the server enforces them where the row is queued.

## Decisions worth knowing

- **A missing preference row means ON.** Members have no row until they touch a
  switch, so absence has to mean the product default. `coalesce(..., true)` is
  that rule, in one place (`notification_allowed`).
- **The enforcement is at enqueue, not at send.** A kind the member turned off
  writes no row at all. That is stronger than filtering later: there is nothing to
  leak, nothing to "skip", and no second thing to keep in sync.
- **Administrative kinds have no switch and never will.** A warning, a group
  announcement, a join/leave/kick/ban and every app-admin decision map to `null`
  and are inserted unconditionally. The screen says so under the rows rather than
  offering a toggle that would not work. This is enforced client-side too:
  the two kinds are absent from the screen by construction, and the suite that
  enumerates what a client may call caught two helper functions that had been
  granted `EXECUTE` they did not need.
> **2026-12-31 update:** `winner` and `weekly_summary` are removed entirely;
> finish/bid push rules are now group-size based (≤10 all, 11–15 first 5,
> ≥16 first 1), nudge limit is unlimited ≤10 / first 5 >10, and retention is
> 7 days. Weekly/monthly top-three points use an in-app `season_announcement`
> popup; copy names the Gregorian month/year and week dates using standard
> Arabic month names (يناير…ديسمبر), never «الشهر المنتهي».
> See AGENTS.md and `20261231140000_group_notifications_announcements.sql`.

- **`winner` shares the bidding switch.** The day's leaderboard and the bids are
  the same competitive corner of the app, and the product owner's mapping says so.
- **The copy never repeats itself.** A notification's text must not restate its
  own title: the phone renders them one above the other, so «{name} يقول لك»
  followed by «{name} يقول: …» is the same sentence twice — and the name is
  what the title is for. The body carries only what the title does not say
  (owner's report, 2026-12-12): «{name} يقول لك» / «شدّ حيلك وأنهِ وِردك.».
- **A name is isolated, not trusted to render itself.** Every user-authored
  value dropped into an Arabic sentence (`name`, `group`, `group_name`,
  `reason`, `message`, `metric`) is wrapped in `U+2068`…`U+2069` by `fill()`.
  Android picks a notification's paragraph direction from its **first strong
  character**, so «John Smith أتمّ وِرده» used to render the whole line
  left-to-right; the isolate keeps the name its own run and the Arabic its own
  direction (owner's report, 2026-12-12). Verified live: the rendered title is
  «⁨John Smith⁩ يقول لك».
- ~~**The weekly summary is in-app, never a push.**~~ **Retired 2026-12-31:**
  `notify_weekly_summaries` is a no-op and no weekly-summary rows are generated
  or shown; the weekly/monthly top-three in-app announcement replaces it.
- **Milestones are personal and told once, ever** — at the highest milestone
  reached and not yet told. A jump from five days to nine congratulates seven
  rather than skipping it; a jump to thirty does not then tell them about seven the
  next night. Nothing goes to the group: a group-wide achievement push is news
  about one person sent to ten.
- **Delivery and push became separate concepts** (`push_enabled`). The friend
  finishing tail is delivered, not pushed.
- **There is no daily digest.** The product owner deferred it; it is recorded as a
  future task in `tasks.md`, not built.

## Streak alerts (2026-12-26)

The owner asked for alerts before a streak breaks, when it breaks, and for the
group too:

- **Before it breaks (device-local):** the existing one-per-device evening
  warning (`ReminderSlot.evening`, default 22:00, band 21:30–23:00) now words
  itself from the latest personal/group streak snapshot. When today's wird is
  unfinished and a personal streak is live it reads «سلسلتك في خطر» with the
  streak length (mentioning the group streak too when both are live); when only
  the group streak is live it reads «سلسلة المجموعة في خطر» with the group's
  name. The snapshot is stored per group in `ReminderPrefsStore`
  (`personal_streak`, `group_streak`, `group_name`, `streak_day`), updated when
  Today reads the member's group day, and ignored if it is not today's. Still
  one device-wide notification, never one per group.
- **When it breaks (server, midnight job):**
  - `streak_broken` — one per member per group whose personal streak broke
    (assignment `missed` with a completed run before it), data `{group, days}`;
  - `group_broken` — one per member per group when `finalize_group_day` marks
    the group broken and its old streak was above zero, data `{group, days}`.
  - Both are queued through `notifications_log`, rendered by
    `send-notifications` (v26), mapped to the member's «السلسلة» switch by
    `notification_pref_kind`, and shown in the inbox with the streak pill.
  - Re-finalizing a day (late offline finish) deletes pending `winner`,
    `group_frozen` and `group_broken` rows before rebuilding, so a repaired day
    never keeps a pending break notice. `group_frozen` is unchanged for freezes.
  - Tests: `supabase/tests/streak_break_notifications.sql`; prefs/enforcement
    suites updated for the two new switchable kinds.

## Points-deduction alerts (2026-12-31)

- Any insert into `member_adjustments` with `points_delta < 0` queues exactly
  one notification with dedupe key `points_deduction:<adjustment id>`:
  `points_deduction` for absence/freeze deductions (mapped to the existing
  «السلسلة» switch, and distinguished as absence vs freeze from the day's
  assignment) and `points_deduction_admin` for administrative/other deductions
  (no switch, always delivered). The statement-level poke sends it immediately
  through `send-notifications` with title «تم خصم من نقاطك» and body
  «تم خصم <المقدار بالعربية> بسبب <السبب>» (simple, blame-free, no review
  sentence); the same row is in the inbox. Partial report deductions suppress
  the legacy `penalty` row so one deduction produces one notice. Tapping a push
  or inbox row opens Statistics → «مصدر النقاط» (all-time) with the deductions
  detail sheet already open. Inbox kind pill is «خصم».
- A late offline finish that clears an absence penalty deletes its adjustment
  and its notice, so no stale deduction remains. Repeated sync/retry cannot
  duplicate a notice: the adjustment insert itself is idempotent and the unique
  dedupe key is the second guard. Tests: `points_source_details_test.sql`,
  `send-notifications/render_test.mjs`, `test/ui/notification_target_test.dart`.

## Local-notification reliability (all of it deliberate)

| # | Rule | How |
| --- | --- | --- |
| 4.1 | Damascus time, whatever the phone's zone is | the fire instant is built with `tz.getLocation(AppConstants.timeZone)`; no device-timezone dependency was added |
| 4.2 | Exact where allowed, inexact otherwise | `exactAllowWhileIdle` / `inexactAllowWhileIdle`, with the state exposed so the screen says which |
| 4.3 | POST_NOTIFICATIONS explained and asked at the **start of the first session** (and the exact-alarm access right after it) | never in the middle of a settings screen: `presentFirstRunPermissionPrompts` runs once from the shell after sign-in, shows the app's own reason («اسمح بالتذكيرات؟» / «ليصل التذكير في وقته»), and only then the OS dialog or the system exact-alarm screen. A permission already granted skips its dialog; both explanations are stored (`PermissionPromptStore`) so they are shown once per install. The reminders screen only *reports* the state (`areNotificationsEnabled` / `canScheduleExactNotifications`) |
| 4.4 | Survives a reboot | `RECEIVE_BOOT_COMPLETED` + the plugin's boot receiver, plus the launch reschedule as an idempotent backstop |
| 4.5 | Stable ids | a hand-rolled FNV-1a of `(group, slot)`, because Dart's own `String.hashCode` is not stable across runs and a changing id would orphan alarms. Never a timestamp |
| 4.6 | Reschedule on every launch | once per process, when a signed-in account is known; fail-soft, no timer, no network |
| 4.7 | Battery optimisation | one dismissible row that opens the system setting; the dismissal is stored, not remembered in memory |
| 4.8 | Finishing the wird | today's afternoon and evening reminders are silenced, the morning one the member asked for still fires, and the finish is remembered for the day so the launch reschedule cannot re-arm what it silenced; undoing re-arms only slots still ahead today |
| 4.9 | Quiet hours | an out-of-band stored time is clamped to its band's start (the 06:00 floor) and the screen is told; the stored value is never rewritten silently |

## Push delivery: the FID, and what happens with no device

FCM moved from registration tokens to **Firebase Installation IDs (FIDs)**, and
`firebase_messaging` 17 exposes the FID only through `onRegistered` —
`register()` does not return it, and `getToken()` is deprecated. Three rules keep
a device addressable:

1. **The app uploads every FID it is given.** `DeviceRegistration` subscribes to
   `onRegistered` for the whole session and calls `register_device` on each
   event (FCM fires it on routine syncs and on a rotation), and at sign-in it
   first uploads the FID it already cached. FCM's guidance is explicit that a
   cached id must still be re-sent: the server's row can be gone (a restore, a
   wipe, a prune) while the phone still holds the id — which is exactly how the
   account went silent after the 2026-12-12 wipe, when the cached FID was never
   re-uploaded and `device_tokens` stayed empty.
2. **An already-registered instance is forced to answer.** `onRegistered` is a
   broadcast event, so waiting for one emission on a device that is already
   registered timed out and left nothing registered, forever. The fallback is
   `unregister()` + `register()`, which reuses the same FID.
3. **The server addresses `message.fid`**, not the deprecated `message.token`,
   and **a member with no registered device still gets the notification in the
   inbox**: the function renders the row and marks it `sent` (keeping
   `error = 'no_device'` for diagnosis) instead of `skipped`. The inbox reads
   only `sent` rows, so a skipped notification used to vanish from the app
   entirely — no push, no bell, nothing.

Interactive kinds (an encouragement, a bid, a join decision, a warning, an
announcement, a kick) poke the sender **at enqueue time**
(`enqueue_notification`), so they arrive at once instead of at the next
quarter-hour dispatcher. The scheduled kinds (the 06:00 wird, the afternoon
reminder, the late warning) and the batch-generated ones keep the batched path
on purpose.

4. **The registration RPC itself was broken — the deepest cause.**
   `register_device` captured the caller's address into a PL/pgSQL variable
   named `ip`, the same name as the column it inserts into, so Postgres
   rejected every call as *ambiguous* (`42702`) and the API answered **400**.
   The app had been calling the RPC correctly all along (it reaches the
   function — the FID is in hand); nothing could ever be stored, so no device
   was addressable and every push was written off as `no_device`. The same
   collision sat in `assert_not_blocked` (`b.ip = ip`), which `register_device`
   calls first. The regression arrived with the ban feature, which added that
   capture — which is exactly why older builds worked. Both functions now use
   `client_ip`, and the capture runs in its own block so a failure in the ban
   bookkeeping can never cost a device its registration again.

## When it reaches the phone, and when it only reaches the bell

- **Immediately.** An `after insert … for each statement` trigger on
  `notifications_log` (`notify_after_insert`) pokes the sender once per
  transaction, coalesced with the transaction-local `khatwa.notification_poked`
  setting. A bulk `insert … select` — a bid to the whole group, a join — is one
  statement, so it costs one HTTP call, not one per member; and a poke that
  cannot be made is swallowed, because the dispatcher is the safety net and the
  row must never be rolled back. Before it, `place_bid` and the join paths
  queued their rows and forgot to poke, so a bid reached the phones 2–15
  minutes late (observed on 2026-12-12: queued 17:21, sent 17:23 by an
  unrelated nudge's poke).
- **The bid rule (owner, 2026-12-12).** A bid is pushed for the day's **first
  three** at **every** group size, then only into the inbox — `push_allowed`
  returns `p_ordinal < 3` for `friend_bid`. A finished wird keeps its tiered
  rule (the first three in a group of up to 30, nobody at 31+). Everything else
  — nudge, join, decision, warning, announcement, khatmah, app broadcast — is
  never tiered.
- **Heads-up channel identity (2026-12-26).** `send-notifications` v27 sets
  `android.notification.channel_id = khatwa_activity_v2`, and
  `ensureActivityChannel()` creates it at startup («أخبار المجموعة», MAX
  importance, sound + vibration), so every push is a heads-up pop-up with the
  app's name in Android's settings. A new identity is deliberate: Android
  freezes a channel's importance/sound at creation, so an old install's low or
  silent channel cannot be raised in place. The sender always sets
  `channel_id`, so the push targets this channel directly, and the
  `1.3.4+35` host adds the manifest default-channel meta-data naming
  `khatwa_activity_v2` so even a payload without `channel_id` lands on it (an
  OTA patch cannot change `AndroidManifest.xml`). Local alerts use their own fresh
  MAX channels: `wird_reminders_v2` (wird), `prayer_notifications_v2` (prayer),
  `adhkar_reminders_v1` (the three adhkar reminders) and `return_reminders_v1`
  (the return reminder, named «تذكير بالعودة» in Android's system settings only).
  The foreground in-app banner is unchanged.
- **Return reminder (device-local, 2026-12-29).** `ReturnReminderService` arms
  a 30-reminder batch on every app open and on every resume while signed in:
  first after 2 calendar days at 6:00 PM device local time, then every 3
  calendar days, cycling the three fixed Arabic texts from the first. Every
  open cancels the previous reserved ids, resets the rotation and schedules a
  fresh batch (≈3 months; a later open restarts it before it can end). It uses
  the existing `ic_notification` icon, default sound, reboot receivers and
  permission state — no new prompt and no app settings switch or mention
  (channel visible only in Android's system notification settings). Tapping a
  reminder opens Today. Channel: `return_reminders_v1`, `Importance.max`,
  created at runtime. Tests: `test/logic/return_reminder_plan_test.dart`.
- **While the app is open** the system shows nothing, so the message is shown as
  the app's own banner (`KhatwaToast`, using the same icon the bell will show,
  with «عرض» to open that group's wird) — not a bare `SnackBar`, which is how a
  live bid used to pass unnoticed.

## Verified

- **SQL, live, self-cleaning**: four new suites, **49 checks** —
  `stage_c_notification_prefs.sql` 15, `stage_c_notification_enforcement.sql` 10,
  `stage_c_friend_finished_cap.sql` 8, `stage_c_weekly_summary_achievements.sql`
  16 — plus `stage_c_notifications.sql` 16 again as the Part 8 inbox regression.
- **The whole existing set still passes** — **415 checks over 27 suites**, and the
  three suites that exercised the removed reminders were updated to assert the
  removal rather than deleted. (The repo holds 29 suite files; the two that need a
  scratch/restore database are not part of this run, as before.)
- **The client-API allowlist caught a real leak**: two new job helpers were
  callable by `anon`, and are closed now — with the default privilege hardened so
  the next function starts closed too.
- **The Edge Function, end to end** (deployed v12): an in-app-only row came back
  `sent` with «أحمد أتمّ وِرده» and did **not** touch FCM, a pushable row with no
  registered device was skipped as `no_device` (unchanged at the time; since
  2026-12-12 such a row is delivered to the inbox instead — see *Push delivery*
  above), and a weekly
  summary rendered as ««رفقة الختمة»: 35 صفحة في 5 أيام / «أصدقاء الفجر»: 20 صفحة
  في 3 أيام / المجموع: 55 صفحة في 6 أيام».
- **Dedupe audited across every kind.** `friend_bid` was the one key that broke the
  rule — it carried the bid's own page count, so raising a bid announced the same
  friend's bid twice. The key is the bidder's day, group and user now.
- **The database was left clean**: 2 real accounts, 0 test accounts, 0 groups, 0
  preference rows, 0 queued notifications beyond the owner's own three.

## Only a device can prove (never ticked from CI)

1. A reminder set a few minutes ahead arrives ±1 minute with the screen off.
2. It still arrives after a reboot.
3. It still arrives after an OTA patch.
4. Three groups × three reminders = nine correct notifications.
5. A muted member's «شجّعه» shows «هذا العضو أوقف إشعارات التشجيع» and sends nothing.
6. A second tap shows «لقد شجّعت هذا العضو اليوم — يمكنك تشجيع غدًا».
7. A sixth sender sees «هذا الشخص تلقّى تشجيعًا كثيرًا من باقي الأشخاص اليوم».
8. Toggling each switch off stops its server notifications.
9. Warnings and announcements still arrive with every switch off.
10. The friend-finished push follows the 2026-12-31 group-size rule (≤10 all,
    11–15 first five, ≥16 first one); the rest are inbox-only.
11. Changing the phone's timezone still lands the reminder at the Damascus time.
12. The weekly summary no longer appears; the season announcement does.
13. **Realtime under 3 seconds** (Part 9): a groupmate finishing updates the
    «لم يُنهوا بعد» row without reopening the screen. *Not verified in this
    checkout — there is no device here. If it exceeds 3 seconds on a phone, it is
    a real issue to log, not something to paper over.*

## A release-build risk worth its own line

`flutter_local_notifications` 23 asks for **AGP 9.1.1+ and `compileSdk` 37**, and
the generated `android/` folder is not in this repo — CI's analyze cannot see it
either. **Settled on 1.2.3+31:** the release build did refuse, at
`:app:checkReleaseAarMetadata`, exactly as this predicted, and the fix was the
predicted one — `tool/patch_android_release.py` (where the manifest permissions,
receivers and core-library desugaring already live) now sets `compileSdk = 37`.
Recorded in `docs/SETUP.md` too.

**That release must come before any further patch.** Adding a plugin with Android
code is a native change, so a patch against the previous host is refused with
`PATCH_NATIVE_CHANGE` — expected, and covered by the fourth rule in
`docs/OTA.md` → *Keeping OTA healthy*. Ship the release, confirm the health check
says **OTA health: OK**, and patching works again from that host onwards.
