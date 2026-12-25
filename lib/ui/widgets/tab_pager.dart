import 'package:khatwa/ui/widgets/horizontal_swipe_guard.dart';
import 'package:material_ui/material_ui.dart';

/// How long the pages take when the shell moves them itself — a tap on the
/// bottom bar, a tapped notification that asks for اليوم.
///
/// Matched to the bottom bar's own spring (stiffness 175, 0.96 damping): the
/// circle is visually on the new tab after roughly a third of a second, so the
/// pages and the circle finish on the same beat instead of one waiting for the
/// other.
const Duration kTabArrival = Duration(milliseconds: 340);

/// Whether the tab surface may be swiped right now.
///
/// Two things can take the swipe away, and both are facts rather than flags
/// somebody has to remember to clear:
///
/// - **another route is on top** — the reader, whose horizontal gesture turns
///   Quran pages, a bottom sheet, a dialog, the profile, anything pushed. The
///   pager reads `ModalRoute.isCurrent`, so *every* route covers the swipe,
///   including routes that do not exist yet;
/// - **an app overlay is up** (a toast, the success card), which the shell
///   passes in from `KhatwaOverlays.blockingVisible`. A swipe must not move the
///   tabs under an overlay that is mid-celebration.
bool tabSwipeAllowed({
  required bool routeIsCurrent,
  required bool overlayBlocking,
}) => routeIsCurrent && !overlayBlocking;

/// The shell's handle on the swipeable tab surface.
///
/// Owns the [PageController] the shell animates with, and the pager's own
/// page value while a finger is dragging it — which is what the bottom bar
/// follows so its circle is never out of step with the pages ([fingerPage]).
class KhatwaTabController {
  /// Creates the handle; [initialPage] is the tab shown first.
  KhatwaTabController({int initialPage = 0})
    : pageController = PageController(initialPage: initialPage);

  /// The pages' controller. Nothing outside this file builds a `PageView`.
  final PageController pageController;

  /// The pager's page as a fraction (e.g. 1.4 between tabs 1 and 2) while a
  /// finger is dragging it; `null` otherwise (a tap, an idle bar).
  final ValueNotifier<double?> fingerPage = ValueNotifier<double?>(null);

  /// True while [goTo] is animating the pages.
  ///
  /// The pager asks this before reporting a settled tab: a shell-driven move
  /// slides *through* the tabs in between, and the shell has already moved its
  /// own idea of the index to the one it aimed at, so those in-between pages
  /// are not news. A finger, or an accessibility scroll, is.
  bool get shellDriving => _driving > 0;
  int _driving = 0;

  /// Moves to [index] the way a tap on the bar does: the pages slide, the bar's
  /// circle springs, and both arrive together.
  Future<void> goTo(int index, {Duration duration = kTabArrival}) {
    if (!pageController.hasClients) {
      // No layout yet (a request that arrives during the first frame): the
      // controller's `initialPage` already decides what is shown.
      return Future<void>.value();
    }
    _driving++;
    return pageController
        .animateToPage(index, duration: duration, curve: Curves.easeOutCubic)
        .whenComplete(() => _driving--);
  }

  /// Releases the controller and the notifier.
  void dispose() {
    pageController.dispose();
    fingerPage.dispose();
  }
}

/// The shell's tab surface: one [PageView] whose pages may be swiped, with
/// every tab that has been shown kept **mounted**.
///
/// Swiping and the bottom bar are two views of one fact: the pager reports the
/// settled tab through [onPageChanged], and the shell moves the bar with it. In
/// the other direction the shell calls [KhatwaTabController.goTo], so a tap
/// animates the pages rather than switching them instantly.
///
/// **RTL.** The pager is deliberately left in the ambient direction instead of
/// pinning LTR: in an RTL context Flutter lays a horizontal page view out
/// right-to-left, so tab 0 (اليوم) sits at the right — the same side the bottom
/// bar mirrors it to — and the page that arrives is the one whose icon sits
/// where the content came from. Swiping left therefore moves to the tab on the
/// right of the bar, and swiping right to the tab on the left, which is what an
/// Arabic reader expects. `test/ui/tab_pager_test.dart` pins it.
class KhatwaTabPager extends StatefulWidget {
  /// Creates the tab surface.
  const KhatwaTabPager({
    required this.controller,
    required this.pages,
    required this.onPageChanged,
    this.blocking = false,
    super.key,
  });

  /// The pages' controller, owned by the shell.
  final KhatwaTabController controller;

  /// The tabs, in bottom-bar order (today, mushaf, groups, ranking).
  final List<Widget> pages;

  /// Called when a swipe settles on another tab.
  final ValueChanged<int> onPageChanged;

  /// True while an app overlay (a toast, the success card) is up — see
  /// [tabSwipeAllowed].
  final bool blocking;

  @override
  State<KhatwaTabPager> createState() => _KhatwaTabPagerState();
}

class _KhatwaTabPagerState extends State<KhatwaTabPager> {
  /// True from the moment a finger takes the pages until the scroll settles —
  /// including the fling that follows the finger. The bar follows the pages for
  /// that whole time, so lifting the finger mid-flight never leaves the circle
  /// between two tabs.
  bool _fingerOwnsPages = false;

  /// True while a finger is down inside a guarded horizontal scroller in the
  /// current tab. The pages stay put for that whole gesture; the scroller
  /// itself receives the drag.
  bool _horizontalChildOwnsGesture = false;

  void _onHorizontalChildBlock(bool blocked) {
    if (!mounted || _horizontalChildOwnsGesture == blocked) return;
    setState(() => _horizontalChildOwnsGesture = blocked);
  }

  @override
  void initState() {
    super.initState();
    widget.controller.pageController.addListener(_publishFingerPage);
  }

  @override
  void didUpdateWidget(KhatwaTabPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.pageController.removeListener(_publishFingerPage);
      widget.controller.pageController.addListener(_publishFingerPage);
    }
  }

  @override
  void dispose() {
    widget.controller.pageController.removeListener(_publishFingerPage);
    super.dispose();
  }

  /// Publishes where the finger has dragged the pages (see
  /// [KhatwaTabController.fingerPage]) — one write per frame, and only when the
  /// fraction actually changed, so nothing is repainted for standing still.
  void _publishFingerPage() {
    if (!_fingerOwnsPages) return;
    final page = widget.controller.pageController.page;
    if (page == null) return;
    if (widget.controller.fingerPage.value != page) {
      widget.controller.fingerPage.value = page;
    }
  }

  bool _onScroll(ScrollNotification notification) {
    // `depth == 0` is this pager's own scrolling. A vertical list inside a tab,
    // or a horizontal one a tab may grow later, bubbles its notifications up
    // here too: those must move nothing on the bar.
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      // A finger, not an animation: only a real drag hands the pages over.
      if (notification.dragDetails != null) _fingerOwnsPages = true;
    } else if (notification is ScrollEndNotification && _fingerOwnsPages) {
      // Settled (finger lifted and the fling finished): the bar's spring takes
      // over from exactly where the circle already is.
      _fingerOwnsPages = false;
      widget.controller.fingerPage.value = null;
    }
    return false;
  }

  /// A swipe — or the fling after it — settled on another tab.
  ///
  /// Only a move the shell did **not** start is news:
  /// [KhatwaTabController.goTo] slides *through* the tabs in between and the
  /// shell has already moved its own idea of the index to the one it aimed at,
  /// so reporting those would yank the bar's circle back and forth on the way.
  /// A finger — or an accessibility scroll, which is why this is not keyed on
  /// the finger — is reported.
  void _onPageChanged(int index) {
    if (widget.controller.shellDriving) return;
    widget.onPageChanged(index);
  }

  @override
  Widget build(BuildContext context) {
    // The swipe is live only while the shell is the route on top. The reader is
    // the case that matters: its horizontal gesture turns pages, and it is a
    // pushed route, so `isCurrent` is false for the whole time it is open and
    // the pager's physics are `NeverScrollableScrollPhysics` — the reader's own
    // pager is the only thing that moves. The same is true of a sheet, a dialog
    // or any other pushed screen, with nothing to release when they close.
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final allowed = tabSwipeAllowed(
      routeIsCurrent: routeIsCurrent,
      overlayBlocking: widget.blocking,
    );
    final pagesCanMove = allowed && !_horizontalChildOwnsGesture;
    return KhatwaHorizontalSwipeScope(
      onBlockChanged: _onHorizontalChildBlock,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: PageView(
          controller: widget.controller.pageController,
          physics: pagesCanMove
              ? const PageScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          // Build the neighbouring tab too, so a swipe starts from a page that
          // is already laid out instead of one that decodes its first frame
          // during the gesture.
          allowImplicitScrolling: true,
          onPageChanged: _onPageChanged,
          children: <Widget>[
            for (final page in widget.pages) _KeptAlive(child: page),
          ],
        ),
      ),
    );
  }
}

/// Keeps a tab's whole subtree alive after the member swipes away from it:
/// its state, its scroll offset, its open providers and its animations —
/// exactly what the old `IndexedStack` guaranteed, but built the first time
/// the tab is visited rather than all four on the first frame.
class _KeptAlive extends StatefulWidget {
  const _KeptAlive({required this.child});

  final Widget child;

  @override
  State<_KeptAlive> createState() => _KeptAliveState();
}

class _KeptAliveState extends State<_KeptAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    // Required by the mixin: it is what registers the keep-alive handle.
    super.build(context);
    return widget.child;
  }
}
