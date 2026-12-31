import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/repositories/points_repository.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/reading_activity_sync.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/mazayada_provider.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:khatwa/logic/providers/reading_activity_provider.dart';
import 'package:khatwa/logic/services/mazayada_session_store.dart';
import 'package:khatwa/logic/services/offline_sync_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingSync extends ReadingActivitySync {
  _RecordingSync(SharedPreferences prefs)
    : super(prefs, ReadingActivityRepository(), (_) {});

  final List<int> recorded = <int>[];

  @override
  Future<void> recordPage(PageReadEvent event) async {
    recorded.add(event.page);
  }
}

class _RecordingPoints extends PointsRepository {
  final List<({List<int> pages, String key})> recorded =
      <({List<int> pages, String key})>[];

  @override
  Future<int?> recordMazayada({
    required String assignmentId,
    required List<int> pages,
    required DateTime startedAt,
    required String idempotencyKey,
  }) async {
    recorded.add((pages: List<int>.from(pages), key: idempotencyKey));
    return pages.length;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
  });

  ProviderContainer container(_RecordingSync sync) {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(null),
        readingActivitySyncProvider.overrideWithValue(sync),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Widget reader(_RecordingSync sync) => UncontrolledProviderScope(
    container: container(sync),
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
        initialPage: 1,
        assignmentId: 'assignment-1',
        resumeFromSaved: false,
      ),
    ),
  );

  Future<void> goToPage(WidgetTester tester, String page) async {
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MushafReaderScreen)),
    );
    await tester.tap(find.byTooltip(l10n.readerMore));
    await tester.pump();
    await tester.tap(find.text(l10n.goToPage));
    await tester.pump();
    await tester.enterText(find.byType(TextField), page);
    await tester.pump();
    await tester.tap(find.text(l10n.readerGo));
    await tester.pump();
  }

  testWidgets('a page counts only after twenty-five continuous seconds', (
    tester,
  ) async {
    final sync = _RecordingSync(preferences);
    await tester.pumpWidget(reader(sync));
    await tester.pump();
    expect(sync.recorded, isEmpty);

    await tester.pump(const Duration(seconds: 24));
    expect(sync.recorded, isEmpty);

    await tester.pump(const Duration(seconds: 1));
    expect(sync.recorded, [1]);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets(
    'leaving a page before 25 seconds cancels and restarts the timer',
    (tester) async {
      final sync = _RecordingSync(preferences);
      await tester.pumpWidget(reader(sync));
      await tester.pump();

      await goToPage(tester, '80');
      await tester.pump(const Duration(seconds: 24));
      expect(sync.recorded, isEmpty);

      // Turn away before the 25-second mark (the default reading direction
      // advances with a rightward swipe): page 80 is never credited.
      await tester.drag(find.byType(PageView), const Offset(500, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      expect(sync.recorded, isEmpty);
      await tester.pump(const Duration(seconds: 24));
      expect(sync.recorded, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(sync.recorded, [81]);
      await tester.pump(const Duration(seconds: 26));
    },
  );

  testWidgets('fast flipping moves browsing only; 25s moves reading', (
    tester,
  ) async {
    final sync = _RecordingSync(preferences);
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(null),
        readingActivitySyncProvider.overrideWithValue(sync),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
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
            initialPage: 72,
            wirdPages: [72, 73, 74, 75, 76],
            wirdStart: 72,
            assignmentId: 'assignment-1',
            resumeFromSaved: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await goToPage(tester, '74');
    await tester.pump(const Duration(milliseconds: 1200));
    expect(c.read(mushafBrowsingPositionProvider), 74);
    expect(c.read(mushafReadingPositionProvider), isNull);
    // Complete the continuous 25-second dwell: only now does 74 count.
    await tester.pump(const Duration(seconds: 25));
    expect(c.read(mushafReadingPositionProvider), 74);
    // Flip onwards and leave before 25 seconds: browsing moves, reading stays.
    // Chrome auto-hid after 4s, so use the pager's own swipe rather than the
    // menu helper.
    await tester.drag(find.byType(PageView), const Offset(500, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    expect(c.read(mushafBrowsingPositionProvider), 75);
    expect(c.read(mushafReadingPositionProvider), 74);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(c.read(mushafBrowsingPositionProvider), 75);
    expect(c.read(mushafReadingPositionProvider), 74);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('leaving closes an open mazayada and counts only a 25s page', (
    tester,
  ) async {
    final sync = _RecordingSync(preferences);
    final points = _RecordingPoints();
    final engine = OfflineSyncEngine(preferences, pointsRepository: points);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(null),
        readingActivitySyncProvider.overrideWithValue(sync),
        offlineSyncProvider.overrideWithValue(engine),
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
            initialPage: 1,
            wirdPages: [1, 2],
            wirdStart: 1,
            assignmentId: 'assignment-1',
            resumeFromSaved: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await container
        .read(mazayadaSessionControllerProvider('assignment-1').notifier)
        .start(groupId: 'g1', fromPage: 2);
    await tester.pump();
    await goToPage(tester, '80');
    await tester.pump(const Duration(seconds: 24));
    // Leaving before the last page completes its 25s: the page is not counted
    // and the session is closed on the spot.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(MazayadaSessionStore(preferences).readOpen('assignment-1'), isNull);
    expect(points.recorded, isEmpty);
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('the last page counts when it completed 25s before exit', (
    tester,
  ) async {
    final sync = _RecordingSync(preferences);
    final points = _RecordingPoints();
    final engine = OfflineSyncEngine(preferences, pointsRepository: points);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(null),
        readingActivitySyncProvider.overrideWithValue(sync),
        offlineSyncProvider.overrideWithValue(engine),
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
            initialPage: 1,
            wirdPages: [1, 2],
            wirdStart: 1,
            assignmentId: 'assignment-1',
            resumeFromSaved: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await container
        .read(mazayadaSessionControllerProvider('assignment-1').notifier)
        .start(groupId: 'g1', fromPage: 2);
    await tester.pump();
    await goToPage(tester, '80');
    await tester.pump(const Duration(seconds: 25));
    expect(
      container.read(mazayadaSessionControllerProvider('assignment-1'))!.pages,
      <int>[80],
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
    expect(points.recorded.map((r) => r.pages), <List<int>>[
      <int>[80],
    ]);
    expect(MazayadaSessionStore(preferences).readOpen('assignment-1'), isNull);
    await tester.pump(const Duration(seconds: 26));
  });
}
