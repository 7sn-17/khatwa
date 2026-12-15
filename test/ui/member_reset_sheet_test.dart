import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/member_reset_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// The reset form's scope.
///
/// The owner's report (2026-12-16): «resetting points doesn't work; I get an
/// error». Reproduced against production: the form defaulted to «داخل
/// المجموعة» even when the member was opened with **no group** at all (the
/// app-admin user list, the leaderboard), so it sent `p_group = null` with
/// `p_scope = 'group'` and the server answered `group_required`.
///
/// So: a group scope is offered only when there is a group, and the only scope
/// a group-less surface can send is the app-wide one.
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
      home: Scaffold(body: child),
    ),
  );

  testWidgets('with no group the form sends the app-wide scope', (
    tester,
  ) async {
    MemberResetScope? sent;
    await tester.pumpWidget(
      app(
        MemberResetSheet(
          title: 'تصفير نقاط عضو',
          hint: 'سيُطبَّق فوراً.',
          allowGlobal: true,
          hasGroup: false,
          onSubmit: (scope, reason) async {
            sent = scope;
            return false;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberResetSheet)),
    );
    // No picker at all: there is no group to choose.
    expect(find.text(l10n.penaltyScopeGroup), findsNothing);
    expect(find.text(l10n.penaltyScopeApp), findsNothing);

    await tester.enterText(find.byType(TextField), 'سبب كافٍ للتصفير');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.pump();
    await tester.tap(find.text(l10n.confirm));
    await tester.pump();

    expect(sent, MemberResetScope.global);
  });

  testWidgets('inside a group the form offers both scopes and defaults to it', (
    tester,
  ) async {
    MemberResetScope? sent;
    await tester.pumpWidget(
      app(
        MemberResetSheet(
          title: 'تصفير نقاط عضو',
          hint: 'سيُطبَّق فوراً.',
          allowGlobal: true,
          onSubmit: (scope, reason) async {
            sent = scope;
            return false;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberResetSheet)),
    );
    // One dropdown, already answering the group scope: the other item lives in
    // its menu, which is closed until it is opened.
    final dropdown = find.byType(DropdownButtonFormField<MemberResetScope>);
    expect(dropdown, findsOneWidget);
    expect(find.text(l10n.penaltyScopeGroup), findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    // Both reaches are reachable from here — an app admin's surface offers the
    // app-wide scope as well.
    expect(find.text(l10n.penaltyScopeApp), findsWidgets);
    await tester.tap(find.text(l10n.penaltyScopeApp).last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'سبب كافٍ للتصفير');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l10n.confirm));
    await tester.pump();
    await tester.tap(find.text(l10n.confirm));
    await tester.pump();

    expect(sent, MemberResetScope.global);
  });

  testWidgets('a group admin never sees the app-wide scope', (tester) async {
    await tester.pumpWidget(
      app(
        MemberResetSheet(
          title: 'تصفير نقاط عضو',
          hint: 'سيُطبَّق فوراً.',
          // What a group admin's surface passes: the group scope only.
          allowGlobal: false,
          onSubmit: (scope, reason) async => false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberResetSheet)),
    );
    expect(find.text(l10n.penaltyScopeApp), findsNothing);
  });
}
