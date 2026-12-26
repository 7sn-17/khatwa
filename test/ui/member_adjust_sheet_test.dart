import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/member_adjust_sheet.dart';
import 'package:material_ui/material_ui.dart';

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

  testWidgets('reducing pages with auto points sends only the page target', (
    tester,
  ) async {
    int? sentPages;
    int? sentPoints;
    var sentAuto = false;
    await tester.pumpWidget(
      app(
        MemberAdjustSheet(
          title: 'تعديل نقاط عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required reason,
              }) async {
                sentPages = pagesTarget;
                sentPoints = pointsTarget;
                sentAuto = autoPoints;
                return null;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberAdjustSheet)),
    );
    expect(find.text(l10n.adjustCurrentTotals(20, 10)), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('adjust-pages-field')),
      '6',
    );
    await tester.pump();
    final pointsField = tester.widget<TextField>(
      find.byKey(const ValueKey('adjust-points-field')),
    );
    expect(pointsField.enabled, isFalse);
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'خصم صفحات زائدة',
    );
    await tester.pump();
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.tap(find.text(l10n.confirm));
    await tester.pumpAndSettle();

    expect(sentPages, 6);
    expect(sentPoints, isNull);
    expect(sentAuto, isTrue);
  });

  testWidgets('turning auto off allows an explicit points target', (
    tester,
  ) async {
    int? sentPages;
    int? sentPoints;
    var sentAuto = true;
    await tester.pumpWidget(
      app(
        MemberAdjustSheet(
          title: 'تعديل نقاط عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required reason,
              }) async {
                sentPages = pagesTarget;
                sentPoints = pointsTarget;
                sentAuto = autoPoints;
                return null;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberAdjustSheet)),
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-pages-field')),
      '6',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('adjust-auto-points')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('adjust-points-field')),
      '12',
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'تصحيح الصفحات والنقاط',
    );
    await tester.pump();
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.tap(find.text(l10n.confirm));
    await tester.pumpAndSettle();

    expect(sentPages, 6);
    expect(sentPoints, 12);
    expect(sentAuto, isFalse);
  });

  testWidgets('points-only leaves the page target null', (tester) async {
    int? sentPages;
    int? sentPoints;
    await tester.pumpWidget(
      app(
        MemberAdjustSheet(
          title: 'تعديل نقاط عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required reason,
              }) async {
                sentPages = pagesTarget;
                sentPoints = pointsTarget;
                return null;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberAdjustSheet)),
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-points-field')),
      '15',
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'خصم نقاط فقط',
    );
    await tester.pump();
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.tap(find.text(l10n.confirm));
    await tester.pumpAndSettle();

    expect(sentPages, isNull);
    expect(sentPoints, 15);
  });

  testWidgets('nothing changed and a short reason are refused inline', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      app(
        MemberAdjustSheet(
          title: 'تعديل نقاط عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required reason,
              }) async {
                calls++;
                return null;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberAdjustSheet)),
    );
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.tap(find.text(l10n.confirm));
    await tester.pump();
    expect(find.text(l10n.adjustNothingChanged), findsOneWidget);
    expect(calls, 0);

    await tester.enterText(
      find.byKey(const ValueKey('adjust-pages-field')),
      '6',
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'ه',
    );
    await tester.pump();
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.tap(find.text(l10n.confirm));
    await tester.pump();
    expect(find.text(l10n.resetReasonTooShort), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('a server refusal stays inline and keeps the form open', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        MemberAdjustSheet(
          title: 'تعديل نقاط عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required reason,
              }) async {
                return 'لا توجد صفحات كافية للخصم.';
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberAdjustSheet)),
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-pages-field')),
      '6',
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'خصم صفحات',
    );
    await tester.pump();
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.tap(find.text(l10n.confirm));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد صفحات كافية للخصم.'), findsOneWidget);
    expect(find.byType(MemberAdjustSheet), findsOneWidget);
  });
}
