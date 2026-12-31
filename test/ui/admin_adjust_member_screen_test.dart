import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/app_admin/admin_adjust_member_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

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

  testWidgets('decrease sends page target with auto points and reason', (
    tester,
  ) async {
    phone(tester);
    int? pages;
    bool? auto;
    String? sentReason;
    await tester.pumpWidget(
      app(
        AdminAdjustMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required increase,
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required days,
                required reason,
              }) async {
                pages = pagesTarget;
                auto = autoPoints;
                sentReason = reason;
                return null;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('adjust-pages-field')),
      '6',
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'خصم صفحات زائدة',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('adjust-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('adjust-submit')));
    await tester.pumpAndSettle();
    expect(pages, 6);
    expect(auto, isTrue);
    expect(sentReason, 'خصم صفحات زائدة');
  });

  testWidgets('increase distributes equally across selected days', (
    tester,
  ) async {
    phone(tester);
    List<Map<String, Object?>>? sentDays;
    await tester.pumpWidget(
      app(
        AdminAdjustMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required increase,
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required days,
                required reason,
              }) async {
                sentDays = days;
                return null;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminAdjustMemberScreen)),
    );
    await tester.tap(find.text(l10n.adminAdjustIncrease));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final todayKey =
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    await tester.tap(find.text(todayKey));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('adjust-total-pages')),
      '5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-total-points')),
      '4',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('adjust-distribute-equal')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('adjust-distribute-equal')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'زيادة موزعة',
    );
    await tester.tap(find.byKey(const ValueKey('adjust-submit')));
    await tester.pumpAndSettle();
    expect(sentDays, isNotNull);
    expect(sentDays!.length, 1);
    expect(sentDays!.first['pages'], 5);
    expect(sentDays!.first['points'], 4);
  });

  testWidgets('reason is optional: an empty reason saves normally', (
    tester,
  ) async {
    phone(tester);
    var calls = 0;
    String? sentReason;
    await tester.pumpWidget(
      app(
        AdminAdjustMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit:
              ({
                required increase,
                required pagesTarget,
                required pointsTarget,
                required autoPoints,
                required days,
                required reason,
              }) async {
                calls++;
                sentReason = reason;
                return null;
              },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('adjust-pages-field')),
      '6',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('adjust-submit')));
    await tester.tap(find.byKey(const ValueKey('adjust-submit')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(sentReason, '');
  });

  testWidgets('server refusal stays inline and keeps the screen open', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        AdminAdjustMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          currentPoints: 20,
          currentPages: 10,
          onSubmit: ({
            required increase,
            required pagesTarget,
            required pointsTarget,
            required autoPoints,
            required days,
            required reason,
          }) async => 'لا توجد صفحات كافية للخصم.',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('adjust-pages-field')),
      '6',
    );
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reason-field')),
      'سبب كافٍ للخصم',
    );
    await tester.tap(find.byKey(const ValueKey('adjust-submit')));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد صفحات كافية للخصم.'), findsOneWidget);
    expect(find.byType(AdminAdjustMemberScreen), findsOneWidget);
  });

  testWidgets('reading pointer shows the real page instead of a dash', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        AdminAdjustMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          currentPoints: 20,
          currentPages: 10,
          currentStreak: 3,
          currentPointer: 42,
          onSubmit: ({
            required increase,
            required pagesTarget,
            required pointsTarget,
            required autoPoints,
            required days,
            required reason,
          }) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('42'), findsWidgets);
    expect(find.text('—'), findsNothing);
  });

  testWidgets('reading page field shows the next page hint', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        AdminAdjustMemberScreen(
          userId: 'u1',
          memberName: 'عضو',
          currentPoints: 20,
          currentPages: 10,
          currentPointer: 120,
          onSubmit: ({
            required increase,
            required pagesTarget,
            required pointsTarget,
            required autoPoints,
            required days,
            required reason,
          }) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('adjust-reading-page-field')),
      findsOneWidget,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminAdjustMemberScreen)),
    );
    expect(find.text(l10n.adminAdjustNextPageShort(121)), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('adjust-reading-page-field')),
      '604',
    );
    await tester.pump();
    expect(find.text(l10n.adminAdjustNextPageShort(605)), findsNothing);
  });
}
