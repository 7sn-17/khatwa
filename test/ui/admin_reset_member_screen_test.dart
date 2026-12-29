import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/app_admin/admin_reset_member_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget child) => ProviderScope(
    child: ScreenUtilInit(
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
        home: child,
      ),
    ),
  );

  testWidgets('lists cleared and preserved facts, confirms then writes', (
    tester,
  ) async {
    String? reasonSent;
    await tester.pumpWidget(
      app(
        AdminResetMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          onSubmit: (reason) async {
            reasonSent = reason;
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminResetMemberScreen)),
    );
    expect(find.text(l10n.adminResetWillClear), findsOneWidget);
    expect(find.text(l10n.adminResetWillKeep), findsOneWidget);
    expect(find.text(l10n.adminResetKeepBookmarks), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('reset-all-reason-field')),
      'تصفير كامل للاختبار',
    );
    await tester.tap(find.byKey(const ValueKey('reset-all-submit')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.adminResetConfirmTitle), findsOneWidget);
    expect(reasonSent, isNull);
    await tester.tap(find.text(l10n.adminResetConfirmAction));
    await tester.pumpAndSettle();
    expect(reasonSent, 'تصفير كامل للاختبار');
  });

  testWidgets('short reason is refused before confirmation', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      app(
        AdminResetMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          onSubmit: (reason) async {
            calls++;
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminResetMemberScreen)),
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-all-reason-field')),
      'ه',
    );
    await tester.tap(find.byKey(const ValueKey('reset-all-submit')));
    await tester.pump();
    expect(find.text(l10n.resetReasonTooShort), findsOneWidget);
    expect(find.text(l10n.adminResetConfirmTitle), findsNothing);
    expect(calls, 0);
  });

  testWidgets('server refusal stays inline and keeps the screen open', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        AdminResetMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          onSubmit: (reason) async => 'لا يمكنك تصفير هذا العضو.',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminResetMemberScreen)),
    );
    await tester.enterText(
      find.byKey(const ValueKey('reset-all-reason-field')),
      'سبب كافٍ للتصفير',
    );
    await tester.tap(find.byKey(const ValueKey('reset-all-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.adminResetConfirmAction));
    await tester.pumpAndSettle();
    expect(find.text('لا يمكنك تصفير هذا العضو.'), findsOneWidget);
    expect(find.byType(AdminResetMemberScreen), findsOneWidget);
  });
}
