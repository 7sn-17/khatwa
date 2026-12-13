import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/points_breakdown.dart';
import 'package:material_ui/material_ui.dart';

/// «تفصيل نقاط اليوم»: the four parts with the server's own numbers, the total
/// the ledger holds, and the owner's gentle nothing-yet state.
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

  Future<AppLocalizations> pump(
    WidgetTester tester,
    UiPointsBreakdown breakdown,
  ) async {
    await tester.pumpWidget(app(PointsBreakdownCard(breakdown: breakdown)));
    return AppLocalizations.of(
      tester.element(find.byType(PointsBreakdownCard)),
    );
  }

  testWidgets('names the four parts and each one\'s own number', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      const UiPointsBreakdown(
        wird: 20,
        speed: 8,
        mazayada: 15,
        attendance: 10,
        total: 53,
      ),
    );
    expect(find.text(l10n.pointsBreakdownTitle), findsOneWidget);
    expect(find.text(l10n.pointsBreakdownToday), findsOneWidget);
    expect(find.text(l10n.pointsRowWird), findsOneWidget);
    expect(find.text(l10n.pointsRowSpeed), findsOneWidget);
    expect(find.text(l10n.pointsRowMazayada), findsOneWidget);
    expect(find.text(l10n.pointsRowAttendance), findsOneWidget);
    expect(find.text(l10n.pointsAmount(20)), findsOneWidget);
    expect(find.text(l10n.pointsAmount(8)), findsOneWidget);
    expect(find.text(l10n.pointsAmount(15)), findsOneWidget);
    expect(find.text(l10n.pointsAmount(10)), findsOneWidget);
  });

  testWidgets('shows the reading share and the ledger\'s total', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      const UiPointsBreakdown(
        wird: 20,
        speed: 8,
        mazayada: 15,
        attendance: 10,
        total: 53,
      ),
    );
    // (20 + 15) of 53 came from reading.
    expect(find.text('66%'), findsOneWidget);
    expect(find.text(l10n.pointsFromReading), findsOneWidget);
    expect(find.text(l10n.pointsRowTotal), findsOneWidget);
    expect(find.text(l10n.pointsAmount(53)), findsOneWidget);
  });

  testWidgets('the total is the server\'s, never a sum of the card\'s own', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      const UiPointsBreakdown(
        wird: 10,
        speed: 5,
        mazayada: 0,
        attendance: 10,
        total: 27,
      ),
    );
    expect(find.text(l10n.pointsAmount(27)), findsOneWidget);
    expect(find.text(l10n.pointsAmount(25)), findsNothing);
  });

  testWidgets('a day with nothing yet gets the owner\'s sentence', (
    tester,
  ) async {
    final l10n = await pump(
      tester,
      const UiPointsBreakdown(
        wird: 0,
        speed: 0,
        mazayada: 0,
        attendance: 0,
        total: 0,
      ),
    );
    expect(find.text(l10n.pointsEmpty), findsOneWidget);
    // No donut, no rows, no total: nothing is drawn that is not true.
    expect(find.text(l10n.pointsRowTotal), findsNothing);
    expect(find.text(l10n.pointsRowWird), findsNothing);
    expect(find.text('0%'), findsNothing);
  });
}
