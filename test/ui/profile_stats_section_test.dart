import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/profile_stats_section.dart';
import 'package:material_ui/material_ui.dart';

/// «إحصائياتي» lives **directly under the points card** (owner, 2026-12-13):
/// reading a number and asking for the rest of it are one gesture apart, and
/// both halves of the block open the same screen.
void main() {
  Widget app(Widget child) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  ProfileStatsSection section({VoidCallback? onOpen}) => ProfileStatsSection(
    pages: 120,
    points: 640,
    freezes: 2,
    khatmahs: 1,
    pagesLabel: 'صفحة',
    pointsLabel: 'نقطة',
    freezesLabel: 'تجميد',
    onOpenStatistics: onOpen ?? () {},
  );

  testWidgets('the button sits directly under the points card', (tester) async {
    await tester.pumpWidget(app(section()));

    final card = tester.getRect(find.byType(ProfileStatsCard));
    final entry = tester.getRect(find.byType(ProfileStatsEntry));

    expect(
      entry.top,
      greaterThanOrEqualTo(card.bottom),
      reason: 'the button follows the card it explains, never above it',
    );
    // Nothing else may come between them: the gap is the block's own 8px.
    expect(entry.top - card.bottom, lessThan(12));
  });

  testWidgets('both halves open the statistics screen', (tester) async {
    var opened = 0;
    await tester.pumpWidget(app(section(onOpen: () => opened++)));

    await tester.tap(find.byType(ProfileStatsCard));
    await tester.pump();
    await tester.tap(find.byType(ProfileStatsEntry));
    await tester.pump();

    expect(opened, 2);
  });

  testWidgets('the entry names what it does', (tester) async {
    await tester.pumpWidget(app(section()));
    final l10n = AppLocalizations.of(
      tester.element(find.byType(ProfileStatsEntry)),
    );

    expect(find.text(l10n.myStatistics), findsOneWidget);
    expect(find.text(l10n.myStatisticsSub), findsOneWidget);
  });

  testWidgets('a number nothing has read yet is a dash, never a zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ProfileStatsSection(
          pages: null,
          points: 640,
          freezes: 2,
          khatmahs: 1,
          pagesLabel: 'صفحة',
          pointsLabel: 'نقطة',
          freezesLabel: 'تجميد',
          onOpenStatistics: () {},
        ),
      ),
    );

    expect(find.text('—'), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });
}
