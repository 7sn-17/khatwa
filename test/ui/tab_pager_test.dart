import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/ui/widgets/horizontal_swipe_guard.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/tab_pager.dart';
import 'package:material_ui/material_ui.dart';

/// The swipeable tab surface, held down by tests instead of prose.
///
///   * the four tabs live in one `PageView` and every tab that has been shown
///     stays mounted (its state and its scroll position survive a swipe
///     away and back);
///   * in the Arabic (RTL) layout tab 0 sits at the **right**, exactly like the
///     bottom bar mirrors it, and the pages follow the finger — so a left swipe
///     lands on the tab whose icon is on the right;
///   * the swipe is only live while the shell is the route on top: **the reader
///     takes it away for the whole time it is open** and gives it back when it
///     closes, which is what keeps a page turn from changing tabs;
///   * a blocking overlay takes it away too;
///   * the shell can move the pages itself (a bar tap, a tapped notification)
///     without reporting the tabs it slides through, and the bar follows the
///     finger without a spring, then settles.
///
/// What a widget test cannot hold down — how it *feels* on a phone — is what
/// the device pass is for.
Widget _host({
  required KhatwaTabController controller,
  required ValueChanged<int> onChanged,
  bool blocking = false,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  return MaterialApp(
    navigatorKey: navigatorKey,
    home: Directionality(
      // The app is Arabic: the whole point of these tests is the mirroring.
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: KhatwaTabPager(
          controller: controller,
          pages: const <Widget>[
            _PlainPage(tag: 'today'),
            _PlainPage(tag: 'mushaf'),
            _PlainPage(tag: 'groups'),
            _PlainPage(tag: 'ranking'),
          ],
          onPageChanged: onChanged,
          blocking: blocking,
        ),
      ),
    ),
  );
}

/// A full-width tab with a key, so a test can say where each page is.
class _PlainPage extends StatelessWidget {
  const _PlainPage({required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF101010),
      child: Center(child: Text(tag, key: ValueKey<String>('page-$tag'))),
    );
  }
}

/// A tab whose state is worth keeping: it counts its own creation and scrolls.
class _ScrollingPage extends StatefulWidget {
  const _ScrollingPage({required this.tag, required this.log});

  final String tag;
  final List<String> log;

  @override
  State<_ScrollingPage> createState() => _ScrollingPageState();
}

class _ScrollingPageState extends State<_ScrollingPage> {
  final ScrollController scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.log.add('init ${widget.tag}');
  }

  @override
  void dispose() {
    widget.log.add('dispose ${widget.tag}');
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      key: ValueKey<String>('list-${widget.tag}'),
      controller: scroll,
      itemCount: 40,
      itemBuilder: (_, index) =>
          SizedBox(height: 64, child: Text('${widget.tag}-$index')),
    );
  }
}

void main() {
  test('the swipe gate needs both: the shell on top, and no overlay', () {
    expect(
      tabSwipeAllowed(routeIsCurrent: true, overlayBlocking: false),
      isTrue,
    );
    expect(
      tabSwipeAllowed(routeIsCurrent: false, overlayBlocking: false),
      isFalse,
    );
    expect(
      tabSwipeAllowed(routeIsCurrent: true, overlayBlocking: true),
      isFalse,
    );
    expect(
      tabSwipeAllowed(routeIsCurrent: false, overlayBlocking: true),
      isFalse,
    );
  });

  testWidgets(
    'RTL: swiping right brings in the tab whose icon is on the left',
    (tester) async {
      final controller = KhatwaTabController();
      final settled = <int>[];
      await tester.pumpWidget(
        _host(controller: controller, onChanged: settled.add),
      );

      // Hold the finger part-way and look while it still owns the pages: tab 0
      // has moved *right* with the finger and tab 1 is arriving from the left.
      // (Asserted mid-drag on purpose — at rest the tab that left is culled by
      // the viewport, and a finder cannot see a page that is not painted.)
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      await gesture.moveBy(const Offset(300, 0));
      await tester.pump();
      // (Tolerances, not exact pixels: the gesture's touch slop is spent before
      // the scroll starts, and how much of it counts is Flutter's business. The
      // point is the direction: tab 0 moved right, tab 1 sits to its left.)
      expect(
        tester.getCenter(find.byKey(const ValueKey('page-today'))).dx,
        closeTo(700, 30),
      );
      expect(
        tester.getCenter(find.byKey(const ValueKey('page-mushaf'))).dx,
        closeTo(-100, 30),
      );
      // And the bar is being told where the finger is, which is how its circle
      // rides along instead of springing on its own.
      expect(controller.fingerPage.value, closeTo(0.375, 0.05));

      await gesture.moveBy(const Offset(300, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      // Tab 1, which the bar draws to the left of tab 0.
      expect(settled, <int>[1]);
      expect(controller.pageController.page, 1);
      // The finger is gone, so the bar is back on its own spring.
      expect(controller.fingerPage.value, isNull);
    },
  );

  testWidgets('RTL: swiping left comes back to the tab on the right', (
    tester,
  ) async {
    final controller = KhatwaTabController(initialPage: 1);
    final settled = <int>[];
    await tester.pumpWidget(
      _host(controller: controller, onChanged: settled.add),
    );

    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pumpAndSettle();

    expect(settled, <int>[0]);
    expect(controller.pageController.page, 0);
  });

  testWidgets('a tab keeps its state and its scroll position', (tester) async {
    final log = <String>[];
    final controller = KhatwaTabController();
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: KhatwaTabPager(
              controller: controller,
              pages: <Widget>[
                _ScrollingPage(tag: 'today', log: log),
                _ScrollingPage(tag: 'mushaf', log: log),
              ],
              onPageChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    // Read down the first tab.
    await tester.drag(
      find.byKey(const ValueKey<String>('list-today')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    final todayList = tester.widget<ListView>(
      find.byKey(const ValueKey<String>('list-today')),
    );
    final scrolled = todayList.controller!.offset;
    expect(scrolled, greaterThan(0));

    // Away to the next tab and back.
    await tester.drag(find.byType(PageView), const Offset(600, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pumpAndSettle();

    // The tab was never unmounted, so its state — and the reading position the
    // member left it at — is exactly where it was.
    expect(log.where((line) => line == 'init today').length, 1);
    expect(log, isNot(contains('dispose today')));
    final again = tester.widget<ListView>(
      find.byKey(const ValueKey<String>('list-today')),
    );
    expect(again.controller!.offset, scrolled);
  });

  testWidgets(
    'a horizontal scroller inside a tab keeps its drag from paging tabs',
    (tester) async {
      final controller = KhatwaTabController();
      final settled = <int>[];
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: KhatwaTabPager(
                controller: controller,
                onPageChanged: settled.add,
                pages: <Widget>[
                  Column(
                    children: <Widget>[
                      const SizedBox(height: 40, child: Text('outside')),
                      KhatwaHorizontalSwipeGuard(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: SizedBox(
                          height: 44,
                          child: SingleChildScrollView(
                            key: const ValueKey<String>('chips'),
                            controller: scroll,
                            scrollDirection: Axis.horizontal,
                            physics: const AlwaysScrollableScrollPhysics(),
                            child: Row(
                              children: <Widget>[
                                for (var i = 0; i < 12; i++)
                                  SizedBox(width: 90, child: Text('chip $i')),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const Expanded(
                        child: Center(child: Text('outside body')),
                      ),
                    ],
                  ),
                  const _PlainPage(tag: 'other'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_physics(tester), isA<PageScrollPhysics>());

      await tester.drag(
        find.byKey(const ValueKey<String>('chips')),
        const Offset(-260, 0),
      );
      await tester.pumpAndSettle();
      expect(settled, isEmpty);
      expect(controller.pageController.page, 0);
      expect(scroll.offset, greaterThan(0));

      // A deliberate swipe outside the horizontal scroller still changes tab.
      await tester.drag(find.text('outside body'), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(settled, <int>[1]);
      expect(controller.pageController.page, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a blocking overlay takes the swipe away', (tester) async {
    final controller = KhatwaTabController();
    final settled = <int>[];
    await tester.pumpWidget(
      _host(controller: controller, onChanged: settled.add, blocking: true),
    );

    await tester.drag(find.byType(PageView), const Offset(600, 0));
    await tester.pumpAndSettle();

    expect(settled, isEmpty);
    expect(controller.pageController.page, 0);
  });

  testWidgets(
    'a route above the shell takes the swipe away, and gives it back',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final controller = KhatwaTabController();
      final settled = <int>[];
      await tester.pumpWidget(
        _host(
          controller: controller,
          onChanged: settled.add,
          navigatorKey: navigator,
        ),
      );
      expect(_physics(tester), isA<PageScrollPhysics>());

      // The reader (or any pushed screen) is open: the covered shell is
      // offstage — which is why the finder has to reach past it — and its
      // pager is dead to the touch.
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('reader')),
        ),
      );
      await tester.pumpAndSettle();
      expect(_physics(tester), isA<NeverScrollableScrollPhysics>());

      // …and the swipe is handed straight back when it closes.
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(_physics(tester), isA<PageScrollPhysics>());
      await tester.drag(find.byType(PageView), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect(settled, <int>[1]);
    },
  );

  testWidgets(
    'the shell moves the pages itself, without reporting what it passes',
    (tester) async {
      final controller = KhatwaTabController();
      final settled = <int>[];
      await tester.pumpWidget(
        _host(controller: controller, onChanged: settled.add),
      );

      unawaited(controller.goTo(2));
      await tester.pumpAndSettle();

      // It passes tab 1 on the way, and the bar is not told about it: the shell
      // has already moved its own idea of the index to tab 2.
      expect(settled, isEmpty);
      expect(controller.pageController.page, 2);
    },
  );

  testWidgets('the bottom bar follows a finger, then settles', (tester) async {
    final finger = ValueNotifier<double?>(null);
    var tapped = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: KhatwaBottomNav(
                currentIndex: 0,
                onTap: (index) => tapped = index,
                labels: const <String>['اليوم', 'المصحف', 'مجموعات', 'الترتيب'],
                dragFraction: finger,
              ),
            ),
          ),
        ),
      ),
    );

    // A finger dragging the pages between tabs 0 and 1, then settling.
    for (final value in <double>[0.2, 0.6, 1]) {
      finger.value = value;
      await tester.pump(const Duration(milliseconds: 16));
    }
    finger.value = null;
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tapped, -1);
  });
}

/// The pager's physics, reached past the offstage shell the covered route
/// leaves behind.
ScrollPhysics? _physics(WidgetTester tester) {
  final pager = tester.widget<PageView>(
    find.byType(PageView, skipOffstage: false),
  );
  return pager.physics;
}
