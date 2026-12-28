import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/report_form_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// The one report form, and the quiet row that opens it.
///
/// The form is shared by both scopes (inside a group, and app-wide from the
/// leaderboard); what differs is the caller's submit, so that is all the
/// tests substitute. Nothing here can file a report — the server owns that —
/// but the form must never send something the server would refuse, and it
/// never lose what was typed when the answer is no.
void main() {
  /// A real phone's surface, so `ScreenUtil` scales as it does on the device
  /// (the harness default of 800×600 doubles every `.sp` and pushes the form's
  /// own controls off the bottom of the screen).
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget harness(Widget child, {Locale locale = const Locale('ar')}) =>
      ScreenUtilInit(
        designSize: const Size(392.73, 800.73),
        splitScreenMode: true,
        builder: (context, _) => MaterialApp(
          theme: AppTheme.light,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: child),
        ),
      );

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(ReportFormSheet)));

  testWidgets('the action row names itself and hands the tap on', (
    tester,
  ) async {
    phone(tester);
    var taps = 0;
    await tester.pumpWidget(
      harness(ReportMemberAction(onPressed: () => taps++)),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(ReportMemberAction)),
    );
    expect(find.text(l10n.reportMemberAction), findsOneWidget);

    await tester.tap(find.byType(ReportMemberAction));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('an empty form sends nothing, and says what is missing', (
    tester,
  ) async {
    phone(tester);
    var calls = 0;
    await tester.pumpWidget(
      harness(
        ReportFormSheet(
          userId: 'u1',
          memberName: 'هو',
          onSubmit: (_, _, _) async {
            calls++;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    await tester.ensureVisible(find.text(l10n.reportSubmitLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.reportSubmitLabel));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(find.text(l10n.reportCategoryRequired), findsNothing);
    expect(find.text(l10n.reportReasonRequired), findsOneWidget);
    // The classification selector was removed: only the reason is a dropdown.
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    // A yellow striped overflow is an exception, not a visual detail.
    expect(tester.takeException(), isNull);
  });

  testWidgets('the form names the application administration', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      harness(
        ReportFormSheet(
          userId: 'u1',
          memberName: 'هو',
          onSubmit: (_, _, _) async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('إدارة التطبيق'), findsWidgets);
  });

  testWidgets('a complete form hands over exactly what was chosen', (
    tester,
  ) async {
    phone(tester);
    String? sentCategory;
    String? sentReason;
    String? sentDetails;
    await tester.pumpWidget(
      harness(
        ReportFormSheet(
          userId: 'u1',
          memberName: 'هو',
          onSubmit: (category, reason, details) async {
            sentCategory = category;
            sentReason = reason;
            sentDetails = details;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);

    // Only the reason and details remain; the compatibility category is
    // 'other' because there is no classification choice anymore.
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.reportReasonSpam).last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'تفاصيل البلاغ');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text(l10n.reportSubmitLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.reportSubmitLabel));
    await tester.pumpAndSettle();

    expect(sentCategory, 'other');
    expect(sentReason, l10n.reportReasonSpam);
    expect(sentDetails, 'تفاصيل البلاغ');
  });

  testWidgets('a refusal keeps the form open with what was typed', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      harness(
        ReportFormSheet(
          userId: 'u1',
          memberName: 'هو',
          onSubmit: (_, _, _) async => false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.reportReasonSpam).last);
    await tester.pumpAndSettle();

    const typed = 'هذا النص يجب أن يبقى';
    await tester.enterText(find.byType(TextFormField), typed);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text(l10n.reportSubmitLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.reportSubmitLabel));
    await tester.pumpAndSettle();

    expect(find.byType(ReportFormSheet), findsOneWidget);
    expect(find.text(typed), findsOneWidget);
  });
}
