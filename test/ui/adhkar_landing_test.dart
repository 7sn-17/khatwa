// Fixtures are JSON documents concatenated without spaces on purpose.
// ignore_for_file: missing_whitespace_between_adjacent_strings
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/features/udda/presentation/udda_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_screen.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_style.dart';
import 'package:material_ui/material_ui.dart';

const String _me =
    '{"items":[{"id":"h-1","text":"سُبْحَانَ اللَّهِ","repeat":null,'
    '"type":"dhikr","reference":null,"grading":null,"verified":false}]}';
const String _one =
    '{"items":[{"id":"X","text":"ذِكْرٌ","repeat":null,'
    '"type":"dhikr","reference":null,"grading":null,"verified":false}]}';

AdhkarContent _content() => AdhkarContent.fromJson(const <String, String>{
  'morning_evening.json': _me,
  'waking.json': _one,
  'sleep.json': _one,
  'prayer.json': _one,
  'duas.json': _one,
  'daily.json': _one,
});

Widget _app(Widget home, {bool dark = false}) => MaterialApp(
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  locale: const Locale('ar'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: home,
);

void main() {
  testWidgets('a category opens the reading screen with the real items, and '
      'back returns to the landing', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(AdhkarLandingScreen(content: _content())));
    await tester.pumpAndSettle();
    expect(find.text('أذكار الصباح'), findsOneWidget);
    await tester.tap(find.text('أذكار الصباح'));
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarReadingScreen), findsOneWidget);
    expect(find.text('سُبْحَانَ اللَّهِ'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarReadingScreen), findsNothing);
    expect(find.byType(AdhkarLandingScreen), findsOneWidget);
  });

  testWidgets('the عُدّة adhkar card opens the landing, and back returns to '
      'عُدّة', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => UddaScreen(
            onOpenMushaf: () {},
            onOpenPrayer: () {},
            onOpenAdhkar: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AdhkarLandingScreen(content: _content()),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.uddaAdhkar));
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarLandingScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarLandingScreen), findsNothing);
    expect(find.byType(UddaScreen), findsOneWidget);
  });

  testWidgets('the reminder strip sits at the bottom, with no dead area', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await tester.pumpWidget(_app(AdhkarLandingScreen(content: _content())));
    await tester.pumpAndSettle();
    final bottom = tester.getBottomRight(find.text(l10n.adhkarReminder)).dy;
    expect(bottom, greaterThan(1500));
  });

  testWidgets('the daily dhikr sheet never shows the source disclaimer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(AdhkarLandingScreen(content: _content())));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(AdhkarLandingStyle.dhikrPillKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا يتوفّر مصدر موثّق'), findsNothing);
  });

  testWidgets('a large system font grows the cards instead of overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: AdhkarLandingScreen(content: _content()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('أذكار الصباح'), findsOneWidget);
  });

  testWidgets('the landing and a category read as the same app in dark mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(AdhkarLandingScreen(content: _content()), dark: true),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(AdhkarLandingScreen));
    expect(Theme.of(context).brightness, Brightness.dark);
    await tester.tap(find.text('أذكار الصباح'));
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarReadingScreen), findsOneWidget);
    final reading = tester.element(find.byType(AdhkarReadingScreen));
    expect(Theme.of(reading).brightness, Brightness.dark);
  });
}
