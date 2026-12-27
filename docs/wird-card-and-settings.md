# The wird card, the settings pass and the false errors

Device-test batch 2. Everything here is Dart-only, so it ships as an OTA patch
against the 1.2.3 host (no `versionCode` change, no plugin, no manifest).

## The two real causes of «حدث خطأ»

The report was that creating a group and placing a bid both *succeeded on the
server* and *showed an error*. Both were reproduced by reading the live schema,
not by guessing.

### `update_group` no longer has the reminder arguments

`supabase/migrations/20261211132000_stage_c_reminders_go_local.sql` dropped
`groups.remind_afternoon` / `remind_evening` and redefined `update_group`
without `p_remind_afternoon` / `p_remind_evening`. The repository still sent
both, and PostgREST resolves a function by the argument **names** it is given —
so *every* `update_group` call failed to resolve, whatever it was changing.

Creating a group calls `create_group` and then one `update_group` for the look
the owner picked, so the group was created and the screen still said it failed.
The same bug meant a **group picture could never be saved** either, which is why
uploaded pictures never appeared anywhere.

Fixed in `lib/data/repositories/group_repository.dart` (the two arguments are
gone) and in the admin screen and model that fed them.

### `place_bid` answers with a different shape than the client decoded

`place_bid` returns the `bids` table's own row (`id`, `user_id`, …) while
`GroupBid.fromJson` decodes the `group_bids` shape (`bid_id`, `bidder_id`,
`bid_status`, `is_me`, …). `json['bid_id']!` threw *after* the insert, so the
bid was stored and the sheet showed «حدث خطأ». `PointsRepository.placeBid` now
returns `void`: the write is acknowledged, and every screen reads the bid from
`group_bids` — the one shape that carries the bidder's name and `is_me`.

### A list re-read can no longer fail a successful action

`MyGroups._refreshList` awaited the list refetch and let it throw, so a failed
follow-up read turned a completed create/join/leave into an error. It is now
best-effort: the write already happened, and the list is re-read on the next
visit.

## The wird card: five states, one widget

`lib/ui/widgets/wird_actions.dart` owns the state machine and the actions:

| State | When | What is drawn |
| --- | --- | --- |
| `fresh` | nothing finished, no bid | «أنهيت وردي» |
| `bidBeforeFinish` | a bid, wird open | «أنهيت وردي ومزايدتي» — one press finishes both |
| `doneNoBid` | wird finished, no bid | the thanks box + today's points |
| `bidPending` | wird finished, bid waiting | the thanks box shrinks, «أنهيت مزايدتي» beside it |
| `allDone` | wird and bid finished | one merged box; «تراجع» releases both |

«تراجع» is inside the box in every state (never a separate button). Both اليوم
and a group's الورد tab render `WirdActionBlock`, so the two screens cannot
drift apart; each keeps its own card chrome (the Today card has no group
selector pill and shows the surah name in gold beside the count; the group card
keeps its title line).

**The points shown are the server's own number.** `TodayWirdView.pointsEarned`
is the day's `total_points` from the ledger — the wird's pages and its early
bonus, plus a confirmed bid's pages and its 50. The old done box added
`bidAwarded * 10` on top of that, so a finished bid was counted twice. Nothing
is summed on the phone now. Finishing the wird credits it immediately
(`recompute_day_points` writes the ledger on the write, and `complete()`
invalidates the week summary), and confirming the bid re-reads the same total
(`_finishBid` now invalidates the week summary too, which it never did).

**No empty bidders box.** «مزايدو اليوم» returns `SizedBox.shrink()` when there
are no bidders, on the group screen; it was never on اليوم.

## One identity for the signed-in member

`KhatwaTopBar` was called without a name or a photo, so the header always drew
the widget's placeholder name and its first letter. It now gets the member's own
name and picture, resolved exactly as the profile card resolves them (loaded
profile → the launch cache → Google), and the avatar is drawn through
`KhatwaAvatar`/`KhatwaImage`, so the emerald disc and initial are always
underneath a photo that is still loading.

A rename or a new photo also invalidates every read that carries it —
`profile`, the day view, both leaderboards, the group log, the bidders, the
admin roster and the inbox — so one edit reaches every screen at once.

## Group pictures, everywhere

`GroupTile` (`lib/ui/widgets/khatwa_widgets.dart`) draws a group's identity: its
uploaded picture through the shared ImageKit cover transform and the app's disk
cache, its gradient + icon otherwise. The Today groups card, the Groups tab's
«مجموعتي» card and the discovery list all use it, so one picture appears in all
of them. The
two unused widgets that drew the same thing with a raw `NetworkImage`
(`CoverTile`, `GroupAvatar`) are gone — a raw `NetworkImage` paints nothing
until the bytes arrive, which is what left holes (and the reported black
squares) behind a dialog or a celebration.

## Settings

The six notification switches moved **inline** into «الإعدادات» under their own
heading (`NotificationPrefsCard`); only «تذكيرات الورد» — real time pickers —
stays a sub-screen, reached from the first row's chevron. `settings_screen.dart`
became `notification_prefs_card.dart`.

The group admin screen lost «تذكير العصر» and «تحذير 10 مساءً» entirely: the
server has not had those columns since reminders went local, and a group admin
must not control a member's reminders. The start-page stepper floors at 1, and
its minus button is disabled there (a stored 0 is shown as 1).
> **Known gap, not a regression:** the start-page stepper has never been
> persisted — `update_group` has no start-page argument, so the draft is
> display-only. Left as-is and recorded here; it needs a product decision (wire
> it to `groups.current_group_page`, or remove the control).

## Smaller fixes

* The launch screen keeps its 2.6s sequence: the startup work and a floor run
  together, so a fast cold start still shows the animation.
* A `SegTabs` thumb with no explicit `selectedColor` now derives its label
  colour from the thumb's luminance — the ranking's emerald-on-emerald selected
  label was unreadable in both themes.
* The app-admin dashboard is wrapped in a `SafeArea`, so its header clears the
  status bar.

## Device checks

1. Create a group with a picture: the success popup shows the invite code, and
   **no** error appears; the picture is on the card in اليوم and in المجموعات.
2. Place a bid: the gold FX plays, and the bid row shows «زايدت +N».
3. Bid, then press «أنهيت وردي ومزايدتي»: you go straight to the merged box,
   and the points include the bid.
4. Finish the wird with no bid: the box says «تقبّل الله، أنهيت وردك» with
   today's points.
5. In the merged state press «تراجع»: both the wird and the bid are gone.
6. With no bidders in a group, «مزايدو اليوم» is not there at all (no box).
7. Settings → the six switches are inline under «الإشعارات»; the first row's
   chevron opens «تذكيرات الورد».
8. Group admin → الورد: no «تذكير العصر» / «تحذير 10 مساءً», and the start-page
   stepper cannot go below 1 (minus is greyed at 1).
9. Rename yourself (or change your photo): اليوم's header, the members list, the
   ranking and the log all show the new name/photo without a restart.
10. الترتيب → the selected tab's label is readable in day and night mode.
