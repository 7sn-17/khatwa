import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/udda/presentation/udda_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Widget _app({
  required void Function(String) onTap,
  ThemeData? theme,
  double textScale = 1,
}) {
  return MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: theme ?? AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: UddaScreen(
      onOpenMushaf: () => onTap('mushaf'),
      onOpenPrayer: () => onTap('prayer'),
      onOpenAdhkar: () => onTap('adhkar'),
      hijriLabel: '٩ رجب ١٤٤٨هـ',
    ),
  );
}

void main() {
  testWidgets('gateway shows exactly three cards, icon + name only', (
    tester,
  ) async {
    await tester.pumpWidget(_app(onTap: (_) {}));
    await tester.pumpAndSettle();

    expect(find.text('عُدّة'), findsOneWidget);
    expect(find.text('المصحف'), findsOneWidget);
    expect(find.text('مواقيت الصلاة'), findsOneWidget);
    expect(find.text('الأذكار'), findsOneWidget);
    // No hadith (future idea, not shown), no subtitles of any kind.
    expect(find.textContaining('أحاديث'), findsNothing);
    expect(find.textContaining('قريباً'), findsNothing);
    expect(find.textContaining('صباح'), findsNothing);
    expect(find.byType(Image), findsNWidgets(3));
  });

  testWidgets('each card fires only its own callback', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(_app(onTap: taps.add));
    await tester.pumpAndSettle();

    // The gateway scrolls: on the 800×600 test surface the lower row sits
    // below the fold, so each card is brought into view before its tap.
    await tester.tap(find.text('المصحف'));
    await tester.ensureVisible(find.text('مواقيت الصلاة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مواقيت الصلاة'));
    await tester.ensureVisible(find.text('الأذكار'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الأذكار'));
    await tester.pump();

    expect(taps, <String>['mushaf', 'prayer', 'adhkar']);
  });

  testWidgets('dark mode and large system font do not overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(onTap: (_) {}, theme: AppTheme.dark, textScale: 2),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('الأذكار'), findsOneWidget);
  });

  test('tabular Hijri label is sane for a known date', () {
    // 1 Ramadan 1446 fell on 1 March 2025.
    expect(uddaHijriLabel(DateTime(2025, 3)), '١ رمضان ١٤٤٦هـ');
  });
}
