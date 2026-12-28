import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/create_group/create_group_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Creating a group must not default to a privacy mode: the owner picks one of
/// the three clear choices explicitly, and the form refuses until they do.
void main() {
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('privacy starts unselected and is required before creating', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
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
            home: CreateGroupScreen(onCreated: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('ar'));

    expect(find.text(l10n.privacySelectHint), findsOneWidget);
    expect(find.text(l10n.privacySelectRequired), findsNothing);
    // The icon grid must not inherit MediaQuery padding: that made a large
    // empty gap under its label while the colour row had none.
    final grid = tester.widget<GridView>(
      find.byKey(const ValueKey<String>('group-icons-grid')),
    );
    expect(grid.padding, EdgeInsets.zero);

    await tester.enterText(find.byType(TextField).first, 'مجموعة تجريبية');
    final scroll = find.byType(SingleChildScrollView);
    final create = find.byKey(const ValueKey<String>('create-confirm'));
    await tester.dragUntilVisible(create, scroll, const Offset(0, -220));
    await tester.pumpAndSettle();
    await tester.tap(create);
    await tester.pumpAndSettle();

    expect(find.text(l10n.privacySelectRequired), findsWidgets);
    expect(find.byType(CreateGroupScreen), findsOneWidget);

    final publicChoice = find.byKey(const ValueKey<String>('privacy-public'));
    await tester.dragUntilVisible(publicChoice, scroll, const Offset(0, 220));
    await tester.pumpAndSettle();
    await tester.tap(publicChoice);
    await tester.pumpAndSettle();

    expect(find.text(l10n.privacySelectRequired), findsNothing);
    expect(find.text(l10n.privacyPublicHint), findsOneWidget);
  });
}
