import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/application/mushaf_storage.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  Widget reader() => ProviderScope(
    overrides: <Override>[
      sharedPreferencesProvider.overrideWithValue(preferences),
      mushafPagesDirectoryProvider.overrideWithValue(directory),
      mushafHttpClientProvider.overrideWithValue(silentClient()),
    ],
    child: MaterialApp(
      // The Arabic locale on purpose: the pager must obey the reading
      // direction, never the locale.
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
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
  });

  testWidgets('the reader adds nothing on the page and follows the app mode', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(preferences),
          mushafPagesDirectoryProvider.overrideWithValue(directory),
          mushafHttpClientProvider.overrideWithValue(silentClient()),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MushafReaderScreen(initialPage: 1),
        ),
      ),
    );
    await tester.pump();

    // The overlay names the page; the page itself carries no app text.
    expect(find.textContaining('604'), findsWidgets);
    expect(find.byType(PageView), findsOneWidget);
    // Night mode is a render filter, not a second image.
    expect(find.byType(ColorFiltered), findsWidgets);
  });
}
