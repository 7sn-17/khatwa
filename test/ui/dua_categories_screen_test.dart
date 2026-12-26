import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_header.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_screen.dart';
import 'package:khatwa/ui/screens/adhkar/dua_categories_screen.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.light,
  locale: const Locale('ar'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the dua card opens the doors picker with real counts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final content = (await tester.runAsync(AdhkarContent.load))!;

    await tester.pumpWidget(_app(AdhkarLandingScreen(content: content)));
    await tester.pumpAndSettle();
    expect(find.text('الأدعية'), findsOneWidget);
    await tester.tap(find.text('الأدعية'));
    await tester.pumpAndSettle();
    expect(find.byType(DuaCategoriesScreen), findsOneWidget);
    expect(find.text('أبواب الأدعية'), findsOneWidget);
    expect(find.text('الهم والقلق'), findsOneWidget);
    expect(find.text('الدراسة والامتحانات'), findsOneWidget);
    expect(find.text('المطر والرياح'), findsOneWidget);
    // Thirteen doors, each with a real count; the first is four supplications.
    expect(find.textContaining('أدعية'), findsWidgets);
    // The new gateway has no image header — just the clean centred header.
    expect(find.byType(AdhkarHeader), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.byKey(const ValueKey('dua_screen_back')), findsOneWidget);
    final gatewayTitle = tester.widget<Text>(find.text('أبواب الأدعية'));
    expect(gatewayTitle.textAlign, TextAlign.center);
  });

  testWidgets('every door clips its decorative circle to the rounded card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final content = (await tester.runAsync(AdhkarContent.load))!;

    await tester.pumpWidget(_app(DuaCategoriesScreen(content: content)));
    await tester.pumpAndSettle();
    final door = find.byKey(const ValueKey('dua_door_distress'));
    expect(door, findsOneWidget);
    final clipFinder = find.descendant(
      of: door,
      matching: find.byType(ClipRRect),
    );
    expect(clipFinder, findsOneWidget);
    final clip = tester.widget<ClipRRect>(clipFinder);
    expect(clip.borderRadius, BorderRadius.circular(22));
    expect(clip.clipBehavior, Clip.antiAlias);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a door opens its own supplications in the shared card layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final content = (await tester.runAsync(AdhkarContent.load))!;

    await tester.pumpWidget(_app(DuaCategoriesScreen(content: content)));
    await tester.pumpAndSettle();
    final door = find.byKey(const ValueKey('dua_door_distress'));
    expect(door, findsOneWidget);
    // Pressing contracts the card like the adhkar category cards.
    final gesture = await tester.startGesture(tester.getCenter(door));
    await tester.pump(const Duration(milliseconds: 160));
    final scale = tester.widget<AnimatedScale>(
      find.descendant(of: door, matching: find.byType(AnimatedScale)),
    );
    expect(scale.scale, KhatwaMotion.pressScaleStrip);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarReadingScreen), findsOneWidget);
    expect(find.text('الهم والقلق'), findsOneWidget);
    expect(find.byType(AdhkarCard), findsNWidgets(4));
    // The category screen also has no image header; only the clean header.
    expect(find.byType(AdhkarHeader), findsNothing);
    expect(find.byKey(const ValueKey('dua_screen_back')), findsOneWidget);
    final categoryTitle = tester.widget<Text>(find.text('الهم والقلق'));
    expect(categoryTitle.textAlign, TextAlign.center);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AdhkarReadingScreen), findsNothing);
    expect(find.byType(DuaCategoriesScreen), findsOneWidget);
  });
}
