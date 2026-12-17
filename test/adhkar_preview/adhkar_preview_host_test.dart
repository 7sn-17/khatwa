// Fixtures are JSON documents concatenated without spaces on purpose.
// ignore_for_file: missing_whitespace_between_adjacent_strings
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/adhkar_preview/adhkar_content.dart';
import 'package:khatwa/adhkar_preview/adhkar_preview_host.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const String _me =
    '{"items":[{"id":"h-1","text":"سُبْحَانَ اللَّهِ","repeat":null,'
    '"type":"dhikr","reference":null,"grading":null,"verified":false}]}';
const String _one =
    '{"items":[{"id":"X","text":"ذِكْرٌ","repeat":null,'
    '"type":"dhikr","reference":null,"grading":null,"verified":false}]}';

void main() {
  testWidgets('a category card opens the existing reading screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final content = AdhkarContent.fromJson(const <String, String>{
      'morning_evening.json': _me,
      'waking.json': _one,
      'sleep.json': _one,
      'prayer.json': _one,
      'duas.json': _one,
      'daily.json': _one,
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: AdhkarPreviewHost(content: content),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('أذكار الصباح'), findsOneWidget);
    await tester.tap(find.text('أذكار الصباح'));
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarReadingScreen), findsOneWidget);
  });
}
