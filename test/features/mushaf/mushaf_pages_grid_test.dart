import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_tab_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<
    ({
      ValueNotifier<TextScaler> scaler,
      SliverGridDelegateWithFixedCrossAxisCount delegate,
    })
  >
  pumpPages(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        currentUserProvider.overrideWithValue(null),
        qcfSearchWarmupProvider.overrideWith((ref) async {}),
      ],
    );
    addTearDown(container.dispose);
    final scaler = ValueNotifier<TextScaler>(TextScaler.noScaling);
    addTearDown(scaler.dispose);
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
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
            builder: (context, child) => ValueListenableBuilder<TextScaler>(
              valueListenable: scaler,
              builder: (context, value, _) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: value),
                child: child!,
              ),
            ),
            home: MushafScreen(scrollController: ScrollController()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(MushafScreen)));
    await tester.tap(find.text(l10n.mushafPages));
    await tester.pumpAndSettle();
    final grid = tester.widget<GridView>(find.byType(GridView));
    return (
      scaler: scaler,
      delegate: grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount,
    );
  }

  testWidgets(
    'page tiles keep a uniform two-line label slot and grow with text',
    (tester) async {
      final first = await pumpPages(tester);
      expect(first.delegate.crossAxisCount, 3);
      expect(first.delegate.mainAxisSpacing, 8);
      expect(first.delegate.crossAxisSpacing, 8);
      expect(first.delegate.mainAxisExtent, greaterThanOrEqualTo(78));

      first.scaler.value = const TextScaler.linear(1.6);
      await tester.pumpAndSettle();
      final scaledGrid = tester.widget<GridView>(find.byType(GridView));
      final scaled =
          scaledGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(
        scaled.mainAxisExtent,
        greaterThan(first.delegate.mainAxisExtent!),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
