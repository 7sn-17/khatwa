import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/application/mushaf_storage.dart';
import 'package:khatwa/features/mushaf/data/mushaf_downloader.dart';
import 'package:khatwa/features/mushaf/data/mushaf_page_store.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_view.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A downloader that never fetches anything.
///
/// These tests are about the reader tree and its gestures. A real sweep would
/// leave timers behind - the store's 30s request timeout and the sweep's
/// back-off - and `flutter_test` rightly refuses to pass a test with a timer
/// still pending, since neither of them dies with the widget tree.
class _QuietDownloader extends MushafDownloader {
  _QuietDownloader(super.store);

  @override
  void start() {}

  @override
  void hint(Iterable<int> pages, {required int priority}) {}

  @override
  void request(int page) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late SharedPreferences preferences;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('mushaf-reader-test');
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  /// A client that never answers: the reader is on screen, nothing is cached,
  /// and no download ever finishes — so the gestures are the only thing moving.
  http.Client silentClient() =>
      MockClient((_) => Completer<http.Response>().future);

  /// The three device-local dependencies the reader reads, overridden the way
  /// the other tests do it: one container, disposed with the test.
  ProviderContainer container() {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        // These tests are about the tree and its gestures: no account, so the
        // reading position stays in memory and nothing reaches the network.
        currentUserProvider.overrideWithValue(null),
        mushafPagesDirectoryProvider.overrideWithValue(directory),
        mushafHttpClientProvider.overrideWithValue(silentClient()),
        mushafDownloaderProvider.overrideWith(
          (_) => _QuietDownloader(
            MushafPageStore(directory, client: silentClient()),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Widget reader({ThemeData? theme}) => UncontrolledProviderScope(
    container: container(),
    child: MaterialApp(
      theme: theme,
      // The Arabic locale on purpose: the pager must obey the reading
      // direction, never the locale.
      locale: const Locale('ar'),
      // The same delegates the app itself passes (lib/app.dart), so nothing
      // warns that a delegate is missing for Arabic.
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const MushafReaderScreen(initialPage: 1),
    ),
  );

  /// The page the reader considers current: the scrubber's value.
  int currentPage(WidgetTester tester) =>
      tester.widget<Slider>(find.byType(Slider)).value.round();

  /// Pumps past the page-turn animation without waiting for a network that
  /// deliberately never answers.
  Future<void> settleTurn(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  /// Lets the overlay's auto-hide timer fire before the test ends, so nothing
  /// is left pending once the assertions are done.
  Future<void> settleOverlay(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 5));

  for (final direction in ReadingDirection.values) {
    testWidgets('${direction.storageKey}: the specified swipe turns the page', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ReadingDirectionController.key: direction.storageKey,
      });
      preferences = await SharedPreferences.getInstance();
      await tester.pumpWidget(reader());
      await tester.pump();

      expect(currentPage(tester), 1);

      // The forward swipe of this mode: down = swipe up, right = swipe right,
      // left = swipe left.
      final forward = switch (direction) {
        ReadingDirection.down => const Offset(0, -320),
        ReadingDirection.right => const Offset(320, 0),
        ReadingDirection.left => const Offset(-320, 0),
      };
      await tester.drag(find.byType(PageView), forward);
      await settleTurn(tester);
      expect(
        currentPage(tester),
        2,
        reason: '${direction.storageKey} must advance on $forward',
      );

      // …and the opposite swipe goes back.
      await tester.drag(find.byType(PageView), -forward);
      await settleTurn(tester);
      expect(currentPage(tester), 1);

      await settleOverlay(tester);
    });
  }

  testWidgets('a fresh install opens on the natural page turn', (tester) async {
    await tester.pumpWidget(reader());
    await tester.pump();

    // Nothing stored: the default is swipe-right, so a left swipe must NOT
    // advance.
    await tester.drag(find.byType(PageView), const Offset(-320, 0));
    await settleTurn(tester);
    expect(currentPage(tester), 1);

    await tester.drag(find.byType(PageView), const Offset(320, 0));
    await settleTurn(tester);
    expect(currentPage(tester), 2);

    await settleOverlay(tester);
  });

  testWidgets('the overlay stays while the scrubber is being held', (
    tester,
  ) async {
    await tester.pumpWidget(reader());
    await tester.pump();

    final slider = find.byType(Slider);
    expect(slider, findsOneWidget);

    // Hold the scrubber: the four-second auto-hide must not run while a finger
    // is on it, however long the drag lasts.
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await gesture.moveBy(const Offset(36, 0));
    await tester.pump(const Duration(seconds: 3));
    expect(
      find.byType(Slider),
      findsOneWidget,
      reason: 'the bar vanished under a finger that was still dragging it',
    );

    // Released: the idle timer starts again and the chrome hides on its own.
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets(
    'the reader shows the QCF page and takes its colours from the theme',
    (tester) async {
      await tester.pumpWidget(reader(theme: ThemeData.dark()));
      await tester.pump();

      // The overlay names the page.
      expect(find.textContaining('604'), findsWidgets);
      expect(find.byType(PageView), findsOneWidget);
      // The page is drawn from the pack, not from a PNG image, and night mode is
      // the theme's own colours — never a colour filter over an image.
      expect(find.byType(QcfPageView), findsWidgets);
      expect(find.byType(ColorFiltered), findsNothing);

      await settleOverlay(tester);
    },
  );
}
