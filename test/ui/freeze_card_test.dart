import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/my_freeze.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/freeze_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester, MyFreeze state) async {
    await tester.pumpWidget(
      ScreenUtilInit(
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
          home: Scaffold(
            body: SingleChildScrollView(child: FreezeCard(state: state)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('freeze card shows stock, progress and auto-use rule', (
    tester,
  ) async {
    const state = MyFreeze(
      available: 2,
      earnedTotal: 5,
      cycleEarned: 2,
      commitmentDays: 14,
      streakFrozen: false,
      nextFreezeNumber: 3,
      nextRequiredDays: 21,
      nextRemainingDays: 7,
      previousRequiredDays: 7,
    );
    await pump(tester, state);
    final l10n = AppLocalizations.of(tester.element(find.byType(FreezeCard)));
    expect(find.text(l10n.freezeCardTitle), findsOneWidget);
    expect(find.text(l10n.freezeDaysProgress(14, 21)), findsOneWidget);
    expect(find.text(l10n.freezeDaysRemainingMany(7)), findsOneWidget);
    expect(find.text(l10n.freezeNextNumber(3)), findsOneWidget);
    expect(find.text(l10n.freezeAutoNote), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('freeze card shows the protected state', (tester) async {
    const state = MyFreeze(
      available: 0,
      earnedTotal: 1,
      cycleEarned: 1,
      commitmentDays: 7,
      streakFrozen: true,
      nextFreezeNumber: 2,
      nextRequiredDays: 21,
      nextRemainingDays: 14,
      previousRequiredDays: 7,
    );
    await pump(tester, state);
    final l10n = AppLocalizations.of(tester.element(find.byType(FreezeCard)));
    expect(find.text(l10n.freezeFrozenToday), findsOneWidget);
    expect(find.text(l10n.freezeProtectedShort), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
