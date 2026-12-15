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

## Still to do

* **The inbox row itself does not route.** Tapping a card marks it read and
  stops there. `UiNotification` carries `kind` but not the notice's `data`, so
  routing from the sheet needs the suggestion id mapped through
  `ui_models`/its mapper first. The push path above is already correct; this is
  the remaining half.
* **`admin_new_suggestion`** opens the board but does not switch it into admin
  mode or focus the new idea.
* **Android tag hygiene**: the FCM message carries no
  `android.notification.tag`, so a second notice of the same type can replace
  the first in the shade. Unverified on a device; needs a deliberate tag per
  type + target.
* **Penalty / system notices** have no destination yet, because the penalties
  UI does not exist (see `docs/reports-penalties.md`).
* **Widget tests** for payload → route mapping (cold / background / foreground),
  the missing-target fallback, and mark-read.
