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
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_tab_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every card in the Mushaf tab's three grids must fill its press area: the
/// visible card and the ripple hit region are exactly the same cell box.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Widget> app({double textScale = 1, bool dark = false}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        qcfSearchWarmupProvider.overrideWith((ref) async {}),
      ],
    );
    addTearDown(container.dispose);
    return UncontrolledProviderScope(
      container: container,
      child: ScreenUtilInit(
        designSize: const Size(392.73, 800.73),
        splitScreenMode: true,
        builder: (context, _) => MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: MushafScreen(scrollController: controller),
        ),
      ),
    );
  }

  void expectFillsPressArea(WidgetTester tester, Finder label, Type cardType) {
    // The ripple InkWell is a sibling of the visible card inside the Stack;
    // both must occupy the same full press cell.
    final stack = find.ancestor(of: label, matching: find.byType(Stack)).first;
    final ink = find
        .descendant(of: stack, matching: find.byType(InkWell))
        .first;
    final card = find
        .ancestor(of: label, matching: find.byType(cardType))
        .first;
    final inkSize = tester.getSize(ink);
    final cardSize = tester.getSize(card);
    expect(cardSize.width, moreOrLessEquals(inkSize.width, epsilon: 0.5));
    expect(cardSize.height, moreOrLessEquals(inkSize.height, epsilon: 0.5));
  }

  testWidgets('pages grid cards fill the full press cell', (tester) async {
    tester.view
      ..physicalSize = const Size(392.73, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(MushafScreen)));
    await tester.tap(find.text(l10n.mushafPages));
    await tester.pumpAndSettle();

    expectFillsPressArea(tester, find.text('1'), Container);
  });

  testWidgets('surah grid cards fill the full press cell', (tester) async {
    tester.view
      ..physicalSize = const Size(392.73, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(MushafScreen)));
    final name = mushafSurahNames(l10n)[0];
    expectFillsPressArea(
      tester,
      find.text('${l10n.surahNamePrefix} $name'),
      Container,
    );
  });

  testWidgets('ajza grid cards fill the full press cell', (tester) async {
    tester.view
      ..physicalSize = const Size(392.73, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await app());
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(MushafScreen)));
    await tester.tap(find.text(l10n.mushafAjza));
    await tester.pumpAndSettle();

    expectFillsPressArea(tester, find.text('${l10n.juz} 1'), DecoratedBox);
    expect(kMushafAjza.length, 30);
  });

  testWidgets('all three grids stay overflow-free in dark mode at 1.6x', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(392.73, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await app(textScale: 1.6, dark: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final l10n = AppLocalizations.of(tester.element(find.byType(MushafScreen)));
    await tester.tap(find.text(l10n.mushafAjza));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text(l10n.mushafPages));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
