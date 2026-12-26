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
  );

  testWidgets('shows morning and evening streaks and totals separately', (
    tester,
  ) async {
    await tester.pumpWidget(app(const AdhkarConsistencyCard(stats: stats)));

    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdhkarConsistencyCard)),
    );
    expect(find.text(l10n.adhkarStatsTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('adhkar_stats_morning')), findsOneWidget);
    expect(find.byKey(const ValueKey('adhkar_stats_evening')), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text(l10n.adhkarStatsStreakLabel), findsNWidgets(2));
    expect(find.text(l10n.adhkarStatsDaysLabel), findsNWidgets(2));
  });

  testWidgets('empty state is honest and still shows both categories', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const AdhkarConsistencyCard(stats: AdhkarStats.empty)),
    );

    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdhkarConsistencyCard)),
    );
    expect(find.text(l10n.adhkarStatsEmpty), findsOneWidget);
    expect(find.text('0'), findsNWidgets(4));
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
