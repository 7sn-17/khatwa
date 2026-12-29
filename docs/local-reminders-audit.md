# Local reminders — audit and redesign (2026-12-15)

Status: **audit only. Nothing here is built.** The release is on hold.

## What exists

| Piece | Where |
| --- | --- |
| The service | `lib/logic/services/reminder_service.dart` (`flutter_local_notifications`) |
| The store | `lib/logic/services/reminder_prefs_store.dart` (`ReminderSlot`, prefs keys) |
| The provider | `lib/logic/providers/reminder_provider.dart` |
| The screen | `lib/ui/screens/notifications/reminders_screen.dart` |
| The manifest side | `tool/patch_android_release.py` (`android/` is generated, not committed) |
| Channel | `wird_reminders_v2` / «تذكيرات الورد», `Importance.max` (fresh identity for existing installs), created in `init()` |
| Adhkar reminders | `AdhkarReminderService` / `adhkar_reminder_plan.dart`, one persisted «تذكير الأذكار» switch (default on), morning 07:00 / evening 17:00 / sleep 21:30 Damascus, channel `adhkar_reminders_v1` (`Importance.max`); tap opens that adhkar section via `OpenAdhkar` |
| Return reminder | `ReturnReminderService` / `return_reminder_plan.dart` / `return_reminder_provider.dart`, `ReturnReminderGate` at the app root; 30 one-shots per open (first +2 days at 18:00 device local time, then +3 days), three cycling fixed texts, reserved ids `0x7FFD0000…`, channel `return_reminders_v1` «تذكير بالعودة» created at runtime (system settings only, no app switch), tap opens Today; cancelled on sign-out |

Slots (`ReminderSlot`, Damascus wall-clock, 12-hour UI):

| Slot | Default | Band | Title / body |
| --- | --- | --- | --- |
| `morning` | 06:00 | 06:00–11:00 | «وِرد اليوم» |
| `afternoon` | 16:00 | 13:00–18:00 | «تذكير: وِردك لم يكتمل» |
| `evening` | 22:00 | 20:00–23:00 | «آخر تنبيه قبل منتصف الليل» |

## The day-end warning does exist — under another name

There is **no string** «أنهِ وردك قبل أن ينتهي اليوم» anywhere in the repo. The
day-end warning is `ReminderSlot.evening` at 22:00, titled «آخر تنبيه قبل منتصف
الليل». So the owner's complaint is not "the feature is missing" but "it is not
arriving" (and its words are not the ones they want). The words are a trivial
fix; delivery is the real work.

## The server warning is already gone — no dedupe needed

`supabase/migrations/20261211132000_stage_c_reminders_go_local.sql` **removed**
the server's afternoon and evening reminders, keeping only the 06:00 wird
assignment. There is therefore **no server 22:00 push to collide with**, and the
mission's dedupe item is stale: no server change is required. Worth confirming
against the live cron list before deciding anything.

## Concrete defects (root causes)

1. **Cancel-then-schedule is not atomic.** `syncAll()` calls `cancelAll()`
   first, then reschedules. Each is a separate call to the plugin; a kill
   between them leaves the device with **no reminders at all** until the next
   launch. This is the most likely cause of "the warning was not seen".
2. **`cancelAll()` is a broad sweep.** The mission is right to flag it: it also
   removes the test notification and anything else the app posted. Cancellation
   must be by the app's own ids (the `(group, slot)` hash already exists).
3. **Default-on can be empty.** The master switch defaults to **on**
   (`_preferences.getBool('reminder_master_enabled') ?? true`), but a launch
   schedules only groups the store already knows (`knownGroupIds()`). A member
   who has never opened «التذكيرات» has an empty list, so the promise is on and
   nothing is armed.
4. **Permission is only asked inside the reminders sub-screen.** `requestPermission()`
   is called on that screen's first open. If the first-run prompt is dismissed,
   POST_NOTIFICATIONS may never be granted and the OS silently drops every
   reminder, with no UI reflecting it until the screen is opened.
5. **Only one day ahead.** `_rearmForTomorrow` arms a single one-shot for
   tomorrow. A member who does not open the app for two days gets no afternoon
   or evening reminder on the second — the mission's "next 2–3 days, explicitly"
   rule is exactly the fix.
6. **The repeating slot relies on `matchDateTimeComponents: time`.** The code
   already documents one trap this creates (a repeating alarm matches the next
   *time-of-day*, so "tomorrow 22:00" armed at 20:00 fires tonight) and works
   around it with a one-shot. Replacing repeats with explicit next-occurrence
   scheduling removes the whole class of bug.
7. **Exact alarms.** `canScheduleExactNotifications()` gates
   `exactAllowWhileIdle` vs `inexactAllowWhileIdle`, and
   `requestExactAlarmsPermission()` is offered — good. The mission's Android 14
   denial path is therefore partly present; the **fallback is not surfaced**
   beyond a clamped-time line.
8. **Manifest is complete for what exists**: `POST_NOTIFICATIONS`,
   `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM`, and
   `ScheduledNotificationBootReceiver` for `BOOT_COMPLETED`
   (`tool/patch_android_release.py:213–268`). No `USE_EXACT_ALARM`, and no
   timezone/time-change receiver.

## Proposed design (to implement after approval)

* **Explicit next occurrences, never repeats.** For each enabled slot, schedule
  the next 2–3 Damascus occurrences with deterministic ids
  (`hash(group, slot, date)`), skipping any instant already past. Re-arm on
  launch, resume, completion, undo, settings change, day rollover and boot.
* **Cancel by id, never `cancelAll()`** — and schedule *before* cancelling
  stale ids, so a kill can never leave the device empty.
* **A real day-end warning**: its own switch and time (default 22:00, band
  21:30–23:00), armed only while today's wird is incomplete, cancelled the
  moment it is completed, re-armed by `undo_wird` if time remains — and worded
  as «أنهِ وردك قبل أن ينتهي اليوم».
* **Permission and exact-alarm state are shown, not assumed**, each with the
  system-settings action; the test button proves the channel end to end.
* **Sign-out cancels, sign-in arms**, and the store's known-groups list stops
  being the only thing that decides whether anything is scheduled.

## Honest limits

No Flutter SDK or Android SDK here: nothing can be built, run or confirmed on a
device in this checkout. The delivery findings above are from reading the code
and the manifest patch; the "cancel-then-schedule" and "one day ahead" gaps are
certain from the source, while which of them the owner actually hit needs the
on-device checklist.

## Built so far

**Slice 1 — delivery and the day-end warning** (`audit-batch-2`):

* `syncAll` no longer cancels before it arms. A slot's id is deterministic, so
  arming it again replaces its own alarm; there was nothing to clear first. The
  old order could leave the device with **no** reminders at all if the process
  died between the cancel and the arming.
* Nothing calls the plugin's blanket `cancelAll()` any more: reminders are
  cancelled by the app's own `(group, slot)` ids, and a group the member has left
  is the only thing cancelled after arming. A group whose switch is off has its
  alarms cleared instead of silently kept.
* The day-end warning is worded as asked — «أنهِ وردك قبل أن ينتهي اليوم» — and
  its band is 21:30–23:00 (default 22:00, unchanged).
* `showTest()` posts a test notification on the real channel under a **reserved
  id** that a reschedule never sweeps (only signing out clears it), so the
  settings screen can prove the channel and the permission.

Still open: the non-repeating 2–3-day planner, user-level (not
known-groups) scheduling, the permission/exact-alarm status rows, the settings
screen, and the tests.

## 2026-12-26 — heads-up channels and adhkar reminders

All local alert channels moved to fresh MAX-importance identities so existing
installs are not stuck on an old low/silent channel: `wird_reminders_v2`,
`prayer_notifications_v2` and `adhkar_reminders_v1`; the prayer bootstrap
re-arms saved prayer settings on launch so already-scheduled alarms move over
without opening the prayer screen. The single «تذكير الأذكار» switch arms or
cancels all three daily adhkar reminders together (device-local, offline, dated
one-shots in Damascus time) and is separate from the wird master switch. The
`1.3.4+35` host adds the deferred manifest default-channel meta-data naming
`khatwa_activity_v2`, so any push without an explicit channel also uses the
MAX-importance heads-up channel.

## 2026-12-26 — streak-aware evening warning

The single device-wide evening warning now checks the latest per-group streak
snapshot (`ReminderPrefsStore.personalStreak` / `.groupStreak` / `.groupName` /
`.streakDay`, written by Today from the group day view). When today's wird is
still unfinished and the snapshot is for today, its copy is «سلسلتك في خطر»
(with the streak length, and the group streak when both are live) or «سلسلة
المجموعة في خطر» (with the group name when only the group streak is live); with
no live streak it keeps the generic day-end wording. It remains one notification
per device and is cancelled as soon as the wird is finished.

## 2026-12-25 — group picker, battery prompt and afternoon check

* **The group picker is a row of group cards, not bare chips.** Each card shows
  the group's real avatar (picture / cover + icon, via `KhatwaGroupAvatar` and
  `GroupLook`), its name on up to two lines, and a gold check when selected;
  the selected card wears the soft emerald surface and gold hairline. The
  selector keeps the swipe guard so it never turns the tab pager.
* **«توفير الطاقة» disappears once the exemption is granted.** The screen reads
  Android's real `isIgnoringBatteryOptimizations` answer on open and again on
  every resume (`BatteryOptimization` over the shared `khatwa/prayer_device`
  channel). Tapping the button still opens the system dialog; when the member
  returns with the exemption granted, the card is gone instead of lingering as
  a dead prompt. A dismissal still sticks for later opens.
* **The afternoon nudge is guarded explicitly.** `planReminders` keeps the
  afternoon slot for every enabled group and every planned day; the merged
  device-wide day-end warning never replaces it. `reminder_plan_test.dart`
  pins three afternoon occurrences for an unfinished day and proves the evening
  merge is evening-only. The battery-exemption fix is what lets that alarm run
  on time on ROMs that otherwise delay background work.

## Built in 1.2.1 — one 10 PM warning

The day-end warning is now **one notification per device**, not one per group:
`planDeviceEvening` (with `kDeviceEveningKey`) merges every unfinished, enabled
group's evening slot at the earliest configured time, and `ReminderService`
cancels the per-group evening ids. Morning and afternoon reminders stay per
group. This fixes the owner's 2026-12-18 report of two 10 PM notifications
from the same local reminder system. The legacy server `warning`/`afternoon`
types are also inbox-only in `send-notifications`, as a second guard.
