import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/adhkar_consistency_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget child, {bool dark = false, double scale = 1}) =>
      ScreenUtilInit(
        designSize: const Size(392.73, 800.73),
        splitScreenMode: true,
        builder: (context, _) => MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );

  const stats = AdhkarStats(
    morningStreak: 3,
    morningDays: 12,
    eveningStreak: 2,
    eveningDays: 7,
    sleepStreak: 1,
    sleepDays: 5,
    afterPrayerStreak: 4,
    afterPrayerDays: 9,
    wakingStreak: 0,
    wakingDays: 3,
  );

  testWidgets('shows every dhikr category except du\'a in one compact table', (
    tester,
  ) async {
    await tester.pumpWidget(app(const AdhkarConsistencyCard(stats: stats)));

    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdhkarConsistencyCard)),
    );
    expect(find.text(l10n.adhkarStatsTitle), findsOneWidget);
    for (final id in <String>[
      'morning',
      'evening',
      'sleep',
      'after_prayer',
      'waking',
    ]) {
      expect(find.byKey(ValueKey('adhkar_stats_$id')), findsOneWidget);
    }
    expect(find.text(l10n.adhkarMorning), findsOneWidget);
    expect(find.text(l10n.adhkarEvening), findsOneWidget);
    expect(find.text(l10n.adhkarSleep), findsOneWidget);
    expect(find.text(l10n.adhkarAfterPrayer), findsOneWidget);
    expect(find.text(l10n.adhkarMisc), findsOneWidget);
    expect(find.text(l10n.adhkarDuas), findsNothing);
    expect(find.text(l10n.adhkarStatsStreakLabel), findsOneWidget);
    expect(find.text(l10n.adhkarStatsDaysLabel), findsOneWidget);
    for (final value in <String>[
      '3',
      '12',
      '2',
      '7',
      '1',
      '5',
      '4',
      '9',
      '0',
      '3',
    ]) {
      expect(find.text(value), findsWidgets, reason: value);
    }
  });

  testWidgets('empty state is honest and still shows all five categories', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const AdhkarConsistencyCard(stats: AdhkarStats.empty)),
    );

    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdhkarConsistencyCard)),
    );
    expect(find.text(l10n.adhkarStatsEmpty), findsOneWidget);
    expect(find.text('0'), findsNWidgets(10));
  });

  testWidgets('dark mode and large text render without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const AdhkarConsistencyCard(stats: stats), dark: true, scale: 1.35),
    );
    expect(tester.takeException(), isNull);
  });
}
