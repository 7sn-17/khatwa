import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/reading_activity_sync.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/reading_activity_provider.dart';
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
      await tester.drag(find.byType(PageView), const Offset(320, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(sync.recorded, isEmpty);
      await tester.pump(const Duration(seconds: 24));
      expect(sync.recorded, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(sync.recorded, [81]);
      await tester.pump(const Duration(seconds: 26));
    },
  );
}
