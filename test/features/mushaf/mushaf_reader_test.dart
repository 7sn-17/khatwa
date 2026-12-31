import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/repositories/reading_position_repository.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_view.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/logic/services/mushaf_prefs_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoopPositionRepository implements ReadingPositionRepository {
  @override
  Future<AccountReadingPosition?> fetch() async => null;

  @override
  Future<AccountReadingPosition?> save({
    required int page,
    required DateTime at,
    String? scope,
    String? idempotencyKey,
  }) async => AccountReadingPosition(page: page, updatedAt: at, scope: scope);
}

class _FixedPositionRepository implements ReadingPositionRepository {
  _FixedPositionRepository(this.position);

  final AccountReadingPosition position;

  @override
  Future<AccountReadingPosition?> fetch() async => position;

  @override
  Future<AccountReadingPosition?> save({
    required int page,
    required DateTime at,
    String? scope,
    String? idempotencyKey,
  }) async => position;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
  });

  /// The device-local dependencies the reader reads, overridden the way the
  /// other tests do it: one container, disposed with the test.
  ///
  /// The QCF runtime is deliberately **not** overridden: in a widget test its
  /// storage lookup cannot resolve, so every page stays in the loading state —
  /// which is exactly the state these gesture tests need, with no font loaded
  /// and no sweep left running behind them.
  ProviderContainer container() {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        // These tests are about the tree and its gestures: no account, so the
        // reading position stays in memory and nothing reaches the network.
        currentUserProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Widget reader({
    ThemeData? theme,
    int initialPage = 1,
    List<int> wirdPages = const <int>[],
  }) => UncontrolledProviderScope(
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
      home: MushafReaderScreen(
        initialPage: initialPage,
        wirdPages: wirdPages,
        wirdStart: wirdPages.isEmpty ? null : wirdPages.first,
      ),
    ),
  );

  /// The page the reader considers current: the scrubber's value.
  int currentPage(WidgetTester tester) =>
      tester.widget<Slider>(find.byType(Slider)).value.round();

  /// Pumps past the page-turn animation without waiting for a network that
  /// deliberately never answers.
  Future<void> settleTurn(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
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
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<PageScrollPhysics>(),
      );

      // The forward swipe of this mode: down = swipe up, right = swipe right,
      // left = swipe left.
      final forward = switch (direction) {
        ReadingDirection.down => const Offset(0, -400),
        ReadingDirection.right => const Offset(500, 0),
        ReadingDirection.left => const Offset(-500, 0),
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

  testWidgets(
    'a forward quarter-page drag with a natural rebound never turns back',
    (tester) async {
      await tester.pumpWidget(reader(initialPage: 3));
      await tester.pump();

      // The old custom gesture formula read a forward 25% drag plus a small
      // backward lift as a turn to the PREVIOUS page. Native PageScrollPhysics
      // must never do that: the settled page stays 3 or advances, never 2.
      final width = tester.getSize(find.byType(PageView)).width;
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      await gesture.moveBy(Offset(width * 0.25, 0));
      await tester.pump(const Duration(milliseconds: 80));
      // The tiny natural rebound of lifting a finger on a touch screen.
      await gesture.moveBy(const Offset(-6, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await settleTurn(tester);

      expect(
        currentPage(tester),
        greaterThanOrEqualTo(3),
        reason:
            'a forward drag with rebound must never go to the previous page',
      );
      await settleOverlay(tester);
    },
  );

  testWidgets('two-finger pinch zooms without turning; one finger pages', (
    tester,
  ) async {
    await tester.pumpWidget(reader(initialPage: 4));
    await tester.pump();

    final center = tester.getCenter(find.byType(PageView));
    final first = await tester.startGesture(
      center - const Offset(40, 0),
      pointer: 1,
    );
    final second = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 2,
    );
    await tester.pump();
    await first.moveBy(const Offset(-60, 0));
    await second.moveBy(const Offset(60, 0));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pump();
    expect(currentPage(tester), 4);
    final zoomed = tester
        .widgetList<Transform>(find.byType(Transform))
        .any((transform) => transform.transform.getMaxScaleOnAxis() > 1.01);
    expect(zoomed, isTrue, reason: 'pinch must scale the page');

    // A one-finger drag still pages while the page is zoomed.
    await tester.drag(find.byType(PageView), const Offset(500, 0));
    await settleTurn(tester);
    expect(currentPage(tester), 5);
    await settleOverlay(tester);
  });

  testWidgets('a fresh install opens on the natural page turn', (tester) async {
    await tester.pumpWidget(reader());
    await tester.pump();

    // Nothing stored: the default is swipe-right, so a left swipe must NOT
    // advance.
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await settleTurn(tester);
    expect(currentPage(tester), 1);

    await tester.drag(find.byType(PageView), const Offset(500, 0));
    await settleTurn(tester);
    expect(currentPage(tester), 2);

    await settleOverlay(tester);
  });

  testWidgets('a wird opens on its own first page, not on a page outside it', (
    tester,
  ) async {
    // The wird is pages 20–24 and the caller hands page 300 (what the account
    // might say). A saved position is account-wide and freely movable, so it
    // can neither seed nor skip today's wird: the reader opens on the wird's
    // own first page.
    await tester.pumpWidget(
      reader(initialPage: 300, wirdPages: <int>[20, 21, 22, 23, 24]),
    );
    await tester.pump();

    expect(currentPage(tester), 20);
    await settleOverlay(tester);
  });

  testWidgets('a wird keeps the member inside it when the page is its own', (
    tester,
  ) async {
    await tester.pumpWidget(
      reader(initialPage: 22, wirdPages: <int>[20, 21, 22, 23, 24]),
    );
    await tester.pump();

    expect(currentPage(tester), 22);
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
      // The page comes from the pack, not a PNG image; night is
      // the theme's own colours — never a colour filter over an image.
      expect(find.byType(QcfPageView), findsWidgets);
      expect(find.byType(ColorFiltered), findsNothing);

      await settleOverlay(tester);
    },
  );

  testWidgets('the three-dot menu opens and go-to page jumps to the page', (
    tester,
  ) async {
    await tester.pumpWidget(reader());
    await tester.pump();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MushafReaderScreen)),
    );

    await tester.tap(find.byTooltip(l10n.readerMore));
    await tester.pump();
    expect(find.text(l10n.readerAppearance), findsOneWidget);
    expect(find.text(l10n.goToPage), findsOneWidget);
    expect(find.text(l10n.mushafBookmarksTab), findsOneWidget);
    expect(find.text(l10n.tafsirTitle), findsOneWidget);
    expect(find.text(l10n.readerMenuRecitation), findsOneWidget);
    expect(find.text(l10n.readerCopyPage), findsOneWidget);
    expect(find.text(l10n.readerQuickSettings), findsOneWidget);

    await tester.tap(find.text(l10n.goToPage));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '5');
    await tester.pump();
    await tester.tap(find.text(l10n.readerGo));
    await tester.pump();
    expect(currentPage(tester), 5);

    await settleOverlay(tester);
  });

  testWidgets('the go-to panel stays visible while the keyboard is open', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(reader());
    await tester.pump();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MushafReaderScreen)),
    );
    await tester.tap(find.byTooltip(l10n.readerMore));
    await tester.pump();
    await tester.tap(find.text(l10n.goToPage));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    final field = tester.getRect(find.byType(TextField));
    expect(field.top, greaterThanOrEqualTo(0));
    expect(field.bottom, lessThanOrEqualTo(500));
    expect(tester.takeException(), isNull);
    await settleOverlay(tester);
  });

  testWidgets('a wird opens on the unified saved page inside it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    const userId = 'account-resume';
    final user = User.fromJson(<String, dynamic>{
      'id': userId,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'resume@khatwa.test',
      'app_metadata': <String, dynamic>{'provider': 'google'},
      'user_metadata': <String, dynamic>{'full_name': 'قارئ'},
      'created_at': '2026-12-26T08:00:00.000Z',
    })!;
    await MushafPrefsStore(preferences).writePosition(
      userId,
      StoredReadingPosition(
        page: 89,
        updatedAt: DateTime(2026, 12, 26, 10),
        scope: 'free',
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(user),
        readingPositionRepositoryProvider.overrideWithValue(
          _NoopPositionRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: MushafReaderScreen(
            initialPage: 34,
            wirdPages: <int>[for (var page = 34; page <= 94; page++) page],
            wirdStart: 34,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(currentPage(tester), 89);
    await settleOverlay(tester);
  });

  testWidgets('a wird follows the account position when it is newer', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    const userId = 'account-follow';
    final user = User.fromJson(<String, dynamic>{
      'id': userId,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'follow@khatwa.test',
      'app_metadata': <String, dynamic>{'provider': 'google'},
      'user_metadata': <String, dynamic>{'full_name': 'قارئ'},
      'created_at': '2026-12-26T08:00:00.000Z',
    })!;
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(user),
        readingPositionRepositoryProvider.overrideWithValue(
          _FixedPositionRepository(
            AccountReadingPosition(
              page: 89,
              updatedAt: DateTime(2026, 12, 28, 10),
              scope: 'free',
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: MushafReaderScreen(
            initialPage: 34,
            wirdPages: <int>[for (var page = 34; page <= 94; page++) page],
            wirdStart: 34,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(currentPage(tester), 89);
    await settleOverlay(tester);
  });

  testWidgets('read now opens page 120 after a mazayada session ended there', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    const userId = 'account-mazayada';
    final user = User.fromJson(<String, dynamic>{
      'id': userId,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'mazayada@khatwa.test',
      'app_metadata': <String, dynamic>{'provider': 'google'},
      'user_metadata': <String, dynamic>{'full_name': 'قارئ'},
      'created_at': '2026-12-26T08:00:00.000Z',
    })!;
    await MushafPrefsStore(preferences).writePosition(
      userId,
      StoredReadingPosition(
        page: 120,
        updatedAt: DateTime.now(),
        scope: 'free',
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(user),
        readingPositionRepositoryProvider.overrideWithValue(
          _NoopPositionRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('ar'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: MushafReaderScreen(
            initialPage: 110,
            wirdPages: [110, 111, 112, 113, 114],
            wirdStart: 110,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(currentPage(tester), 120);
    await settleOverlay(tester);
  });

  testWidgets(
    "a new day opens on today's start after yesterday's finished page",
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      preferences = await SharedPreferences.getInstance();
      const userId = 'account-new-day';
      final user = User.fromJson(<String, dynamic>{
        'id': userId,
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'newday@khatwa.test',
        'app_metadata': <String, dynamic>{'provider': 'google'},
        'user_metadata': <String, dynamic>{'full_name': 'قارئ'},
        'created_at': '2026-12-26T08:00:00.000Z',
      })!;
      await MushafPrefsStore(preferences).writePosition(
        userId,
        StoredReadingPosition(
          page: 110,
          updatedAt: DateTime.now().subtract(const Duration(days: 1)),
          scope: 'free',
        ),
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          currentUserProvider.overrideWithValue(user),
          readingPositionRepositoryProvider.overrideWithValue(
            _NoopPositionRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ar'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: MushafReaderScreen(
              initialPage: 120,
              wirdPages: [120, 121, 122],
              wirdStart: 120,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(currentPage(tester), 120);
      await settleOverlay(tester);
    },
  );

  testWidgets('picking a reader theme persists it without changing the app', (
    tester,
  ) async {
    await tester.pumpWidget(reader());
    await tester.pump();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MushafReaderScreen)),
    );

    await tester.tap(find.byTooltip(l10n.readerMore));
    await tester.pump();
    await tester.tap(find.text(l10n.readerAppearance));
    await tester.pump();
    expect(find.text(l10n.readerThemesMushafOnly), findsOneWidget);
    await tester.tap(find.text(l10n.readerThemeDark));
    await tester.pump();
    expect(preferences.getString('mushaf_reader_theme_v1'), 'dark');

    await settleOverlay(tester);
  });
}
