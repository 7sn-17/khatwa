import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/adhkar_preview/adhkar_preview_app.dart';
import 'package:khatwa/features/adhkar_preview/adhkar_preview_home.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_category_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_hero_card.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:material_ui/material_ui.dart';

/// What the preview must actually do, held down by a widget test: show the
/// **real** screen, render in both themes, show **both** hero artworks, and
/// leave the cards inert until the simulation switch is turned on.
void main() {
  /// A viewport wide enough for the design's two columns and tall enough for
  /// the whole screen — the preview's own header included — so nothing is
  /// lazily unbuilt when a test looks for it. Nothing in the screen scales with
  /// the viewport's height, so only width matters for the design's proportions.
  Future<void> pumpPreview(
    WidgetTester tester, {
    ThemeMode initialMode = ThemeMode.dark,
  }) async {
    tester.view.physicalSize = const Size(1178, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AdhkarPreviewApp(initialMode: initialMode));
    await tester.pump();
  }

  /// Lets a tap's own animation finish without waiting on anything that a fake
  /// clock cannot complete.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  /// The InkWell a category card owns — the header's segmented controls have
  /// their own, so a count must be scoped to the cards.
  Finder cardInkWells() => find.descendant(
    of: find.byType(AdhkarCategoryCard),
    matching: find.byType(InkWell),
  );

  /// The asset behind the first [Image], seeing through the decode-size wrapper
  /// `Image.asset(cacheWidth:)` puts around it.
  String firstAsset(WidgetTester tester) {
    Object provider = tester.widget<Image>(find.byType(Image).first).image;
    if (provider is ResizeImage) provider = provider.imageProvider;
    return (provider as AssetImage).assetName;
  }

  Brightness brightnessOf(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(AdhkarPreviewHome))).brightness;

  testWidgets('the preview shows the real Adhkar screen, dark by default', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await pumpPreview(tester);

    expect(find.text(l10n.adhkar), findsOneWidget);
    // And it is the banner's own line: the preview must show the integrated
    // banner (owner, 2026-12-16), not a heading standing above the hero.
    expect(
      find.ancestor(
        of: find.text(l10n.adhkar),
        matching: find.byType(AdhkarHeroCard),
      ),
      findsOneWidget,
    );
    expect(find.byType(AdhkarCategoryCard), findsNWidgets(6));
    expect(find.text(l10n.adhkarReminder), findsOneWidget);
    expect(brightnessOf(tester), Brightness.dark);
  });

  testWidgets('the same screen renders in the light theme', (tester) async {
    await pumpPreview(tester, initialMode: ThemeMode.light);
    expect(brightnessOf(tester), Brightness.light);
    expect(find.byType(AdhkarCategoryCard), findsNWidgets(6));
  });

  testWidgets("the theme control drives the app's own theme notifier", (
    tester,
  ) async {
    await pumpPreview(tester);
    expect(khatwaThemeNotifier.value, ThemeMode.dark);

    await tester.tap(find.text('النظام'));
    await settle(tester);
    expect(khatwaThemeNotifier.value, ThemeMode.system);

    await tester.tap(find.text('فاتح'));
    await settle(tester);
    expect(khatwaThemeNotifier.value, ThemeMode.light);
  });

  testWidgets('both hero artworks can be shown, whatever the clock says', (
    tester,
  ) async {
    await pumpPreview(tester);

    await tester.tap(find.text('نهار'));
    await settle(tester);
    expect(firstAsset(tester), 'assets/adhkar/adhkar_image_01.jpg');

    await tester.tap(find.text('ليل'));
    await settle(tester);
    expect(firstAsset(tester), 'assets/adhkar/adhkar_image_08.jpg');

    // …and back to the real screen, whose hero follows the clock.
    await tester.tap(find.text('الشاشة'));
    await settle(tester);
    expect(find.byType(AdhkarCategoryCard), findsNWidgets(6));
  });

  testWidgets('the palette view shows one identity at a time', (tester) async {
    await pumpPreview(tester);

    await tester.tap(find.text('الألوان'));
    await settle(tester);
    // The action colour is the theme's own `pri` — the Morning green here,
    // never the Evening one.
    expect(find.text('الأساسي'), findsOneWidget);
    expect(find.byType(KhatwaButton), findsOneWidget);

    // In the Evening theme the same swatch row is built from the dark tokens,
    // so the primary green changes with the mode.
    await tester.tap(find.text('غامق'));
    await settle(tester);
    expect(khatwaThemeNotifier.value, ThemeMode.dark);
    expect(find.text('الأساسي'), findsOneWidget);
  });

  testWidgets('the simulation switch is what makes a card a live button', (
    tester,
  ) async {
    await pumpPreview(tester);

    // As shipped: no destination, so no tap layer at all.
    expect(cardInkWells(), findsNothing);

    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(cardInkWells(), findsNWidgets(6));

    // And a tap is a tap: the preview answers, the app does not.
    await tester.tap(cardInkWells().first);
    await settle(tester);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
