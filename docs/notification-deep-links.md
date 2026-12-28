# Notification deep links — audit and fix (2026-12-15)

Every notification is a **value the shell consumes**, never a route it navigates
to. A group's wird is a tab inside the shell and which group it shows is state
there, and «رأيك مسموع» is a pushed sub-screen; so a tap writes a request
provider and asks the router for the shell. That is what makes a cold start
work — the tap is handled before the shell exists at all.

## The paths

| State | How it arrives | Where it is handled |
| --- | --- | --- |
| Terminated | `getInitialMessage()` | `PushNotifications._openLaunchMessage` (post-frame) |
| Background | `onMessageOpenedApp` | `PushNotifications._open` |
| Foreground | `onMessage` | `PushNotifications._show` → the app's own banner, «عرض» calls `_open` |

All three end in the same `_open`, so one fix covers every state.

## What a tap now does

* **It marks that card read.** The sender now puts the row's own id in the push
  data (`notification_id`), so opening a notification from the system leaves the
  same unread count behind as tapping it inside the inbox; the badge providers
  are invalidated in the same breath. Fail-soft — a read that cannot be recorded
  never breaks the tap, and an older sender's notice (no id) is simply not
  marked.
* **A notice about a suggestion opens «رأيك مسموع», not a group's wird.** The
  sender carries `suggestion_id`; the tap requests `openSuggestionProvider`, the
  shell pushes the board and highlights that one idea — the same highlight a
  just-posted suggestion gets. A suggestion deleted in the meantime is simply
  not on the board: the member still lands where the notice pointed, and nothing
  crashes.
* **A group notice still selects that group's wird** (`group_id`), and a notice
  that names no group still opens Today.
* **A new-report notice opens the app-admin reports desk**
  (`report_received` → `openAdminReportsProvider` → app-admin dashboard on the
  reports section), from the inbox, the foreground banner, the background tap
  and a cold start alike (`PushNotifications._open` now handles the type before
  the group fallback). Reports belong to the application administration only;
  a report notice never opens a group.

## Still to do

* **`admin_new_suggestion`** opens the board but does not switch it into admin
  mode or focus the new idea.
* **A suggestion id on the inbox row.** The board opens on the list rather than
  focused, because `my_notifications` returns the notice and not its payload.
  Surfacing `data ->> 'suggestion_id'` as a column is what would let the inbox
  highlight the idea the way the push already does.
* **Android tag hygiene**: the FCM message carries no
  `android.notification.tag`, so a second notice of the same type can replace
  the first in the shade. Unverified on a device; needs a deliberate tag per
  type + target.
* **Penalty / system notices** have no dedicated destination; a group penalty
  opens that group's Today when the notice names one, and an app-wide
  penalty/warning/announcement stays put after marking read.
* **Widget tests** for the tap itself (cold / background / foreground) and the
  mark-read side effect; the mapping is already covered by
  `test/ui/notification_target_test.dart`.

## Built since

* **The inbox row routes.** Tapping a card marks it read and then travels the
  same value road a push does: a suggestion notice opens «رأيك مسموع», and every
  group event opens **that group's** Today — the group rides on the row, so a
  tap cannot land on whichever group happened to be selected. The decision is
  the pure `notificationTarget` in `lib/ui/models/notification_target.dart`
  (tested in `test/ui/notification_target_test.dart`), and `UiNotification` now
  carries the server's own `type` beside the pill's label.
* **The board can be asked for without a focus** (`OpenSuggestion.requestBoard`),
  which is exactly the inbox's case: it has the notice, not the payload.
