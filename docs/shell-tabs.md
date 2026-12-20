# The shell and its four tabs

The app's home is one shell (`AppShell`, `lib/core/router/app_router.dart`) with
four bottom tabs — اليوم، عُدّة، مجموعات، الترتيب — that can be **tapped** and
**swiped**. Everything about the swipe lives in one place:
`lib/ui/widgets/tab_pager.dart` (`KhatwaTabPager` + `KhatwaTabController`), and
everything about the bar's own motion stays in `KhatwaBottomNav`
(`lib/ui/widgets/navigation_and_feedback.dart`). The profile is not a tab: it
opens from the top-bar avatar.

The second tab is the «عُدّة» gateway (three cards: المصحف عريضاً، ومواقيت الصلاة
والأذكار تحته) — see `docs/udda-gateway.md`. The Mushaf screen is **pushed above
it** on `KhatwaSubRoute` with its own `ScrollController`, so back returns to the
gateway and the gateway keeps its own scroll position. Every other mushaf entry
(wird, group, the reader's own entries) still opens the reader directly.

## Structure

- The four screens are built **once**, in the shell, and handed to the pager. The
  pager wraps each in a one-purpose keep-alive
  (`AutomaticKeepAliveClientMixin`), so a tab that has been shown once stays
  **mounted**: its state, its scroll offset, its open providers and its
  animations survive any number of swipes. That is what the old `IndexedStack`
  guaranteed; the difference is that the tabs that have never been visited are
  now built on their first visit instead of all four on the first frame.
- The shell owns one `KhatwaTabController` (the `PageController` plus the finger
  position below). It is disposed with the shell.
- The shell's own per-tab `ScrollController`s still drive that tab's outside
  list, which is what makes "tap the current tab to scroll it to the top" work.

## Swipe ↔ bar synchronisation

Two directions, one fact:

- **Swipe → bar.** The pager reports the settled tab through `onPageChanged`,
  and the shell moves the bottom bar with it. `onPageChanged` fires as soon as
  the page value rounds to a new tab, i.e. *mid-drag*, so the bar reacts while
  the finger is still down.
- **Bar → pages.** A tab tap calls `KhatwaTabController.goTo(index)`, which
  **animates** the pages over `kTabArrival` (340 ms) — matched to the bar's own
  spring (stiffness 175, 0.96 damping), so the pages and the travelling circle
  finish together. The shell still moves its own idea of the index on the tap
  frame, so the bar's circle takes the destination icon immediately.
- The old `_tabTransition` fade/rise is gone. It existed because the content
  swapped instantly under a travelling circle; the slide *is* the arrival now,
  and a settled transition opens no layer.
- **A move the shell started is not reported back to it.** A tap's own
  animation slides *through* the tabs in between; reporting those would pull the
  bar's circle backwards on its way to the target, and the shell has already
  moved its index on the tap frame. `onPageChanged` is therefore dropped while
  `KhatwaTabController.shellDriving` is true — keyed on the shell's own
  animation rather than on "was this a finger", because an accessibility scroll
  moves the pages too and that one *is* news.

## The bar follows the finger

While a finger is dragging the pages, the pager publishes its fractional page
(1.4 = 40 % of the way from tab 1 to tab 2) through
`KhatwaTabController.fingerPage`, and `KhatwaBottomNav` **places** its circle at
that position instead of springing to a tab — the member's finger *is* the
motion. The icon inside the circle swaps at the halfway point. When the finger
lifts (and the fling finishes), the notifier clears and the spring takes over
**from exactly where the circle already is**, so a release mid-swipe never
strands the circle between two tabs and never makes it jump.

Only a real drag hands the pages over: the pager checks
`ScrollStartNotification.dragDetails != null` (an animation — a tap's own
`goTo` — has no drag details), and only the pager's own notifications count
(`notification.depth == 0`).

## The gate: the swipe never fights another screen

`tabSwipeAllowed(routeIsCurrent, overlayBlocking)` decides, and the pager reads
the first half itself from `ModalRoute.of(context)?.isCurrent`. Whenever the
shell is **not the route on top**, its physics become
`NeverScrollableScrollPhysics`:

- **the reader** — `openMushafReader` pushes `MushafReaderScreen` as a route, and
  its own horizontal gesture turns Quran pages. While it is open, `isCurrent` is
  false for the covered shell, so the pager cannot move at all: a swipe turns a
  page, never a tab. Closing the reader gives the swipe straight back;
- **a sheet, a dialog, the profile, any pushed screen** — same thing;
- **the app's own overlays** (a toast, the success card) arrive as
  `KhatwaOverlays.blockingVisible`, which the shell passes in, so a swipe cannot
  change the tab under an overlay that is mid-celebration.

Two properties are deliberate. First, it is a **fact, not a flag**: nothing has
to remember to release it — a new route covers the swipe automatically, and a
route that is popped restores it. Do not replace it with a boolean that a screen
sets and clears. Second, the gate is expressed once, in a pure function that a
test can hit from all four sides.

## RTL

The pager is deliberately **not** pinned to LTR and does not set `reverse`: it
takes the ambient `Directionality`. In an RTL context Flutter lays a horizontal
`PageView` out right-to-left, so tab 0 (اليوم) sits at the **right** — the same
side `KhatwaBottomNav` mirrors its tab 0 to — and the page that arrives is the
one whose icon sits where the content came from. Swiping left therefore moves to
the tab on the right of the bar, and swiping right to the tab on the left, which
is what an Arabic reader expects. `test/ui/tab_pager_test.dart` pins both the
index change and the pixel geometry.

## Edge cases

- **Modals and sheets:** covered by the route half of the gate. A bottom sheet's
  own vertical drag never reaches the pager.
- **Text selection:** no tab contains `SelectableText`/`SelectionArea` (only the
  startup error screen does), and a horizontal drag is not a selection gesture
  anyway.
- **Horizontal lists:** the only horizontal scrollable in the app is on the
  reminders screen, which is a pushed route. If a tab ever grows one, the inner
  list wins the gesture arena by being deeper in the tree, and the bar cannot be
  moved by it in any case (`depth == 0`).
- **A list inside a tab scrolling:** its notifications bubble through the pager,
  are ignored by the `depth` check, and never touch `fingerPage`. A vertical drag
  does start a scroll (so the pager *thinks* a finger owns the pages for a
  moment) — harmless, because the pager's own page value does not change.
- **A swipe that never crosses halfway:** `onPageChanged` never fires, the pages
  spring back, and the circle springs back to the tab it never left.

## Verification

`test/ui/tab_pager_test.dart` holds down what a widget test can:

- the gate's four combinations;
- RTL: a right swipe from tab 0 lands on tab 1 and the geometry proves the
  content followed the finger (tab 0 leaves through the right edge); a left
  swipe from tab 1 comes back to tab 0;
- state: a tab that was scrolled is swiped away and back with its `initState`
  still run once, never disposed, and its offset unchanged;
- a blocking overlay kills the swipe;
- **a pushed route takes the swipe away and gives it back** — the pager's
  physics are read directly while the shell is covered, and a swipe works again
  after the pop;
- the shell's own `goTo` animation reaches the target, and the bar follows a
  finger and settles without throwing.

What only a phone can answer — how the swipe *feels*, and that a page turn in
the reader feels untouched — is the device pass.
