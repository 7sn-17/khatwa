import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/reader_chrome.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget app(Widget child, {TextScaler textScaler = TextScaler.noScaling}) =>
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: Center(child: child),
          ),
        ),
      );

  test('the sixteen approved reader themes are in picker order', () {
    expect(kReaderThemes, hasLength(16));
    expect(kReaderThemes.map((theme) => theme.id), <String>[
      'light',
      'cream',
      'sand',
      'rose',
      'green',
      'olive',
      'sea',
      'paper_brown',
      'dark',
      'night_blue',
      'violet',
      'black',
      'sky',
      'mint',
      'charcoal',
      'wine',
    ]);
    expect(resolveReaderTheme(null, Brightness.light).id, 'light');
    expect(resolveReaderTheme(null, Brightness.dark).id, 'dark');
    expect(resolveReaderTheme('sand', Brightness.dark).id, 'sand');
    expect(resolveReaderTheme('unknown', Brightness.light).id, 'light');
  });

  testWidgets('appearance swatches are opaque true colours with borders', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ReaderThemePickerPanel(
          theme: readerThemeLight,
          selected: readerThemeSand,
          onSelect: (_) {},
        ),
      ),
    );
    await tester.pump();
    for (final theme in kReaderThemes) {
      final swatch = tester.widget<Container>(
        find.byKey(ValueKey<String>('theme_swatch_${theme.id}')),
      );
      final decoration = swatch.decoration! as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      expect(gradient.colors, <Color>[
        for (final color in theme.bg) color.withValues(alpha: 1),
      ], reason: theme.id);
      expect(
        gradient.colors.every((color) => color.a == 1),
        isTrue,
        reason: theme.id,
      );
      final border = decoration.border! as Border;
      expect(border.top.color.a, greaterThan(0.2), reason: theme.id);
    }
  });

  test('the reader theme persists without touching the app theme', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    expect(container.read(readerThemeControllerProvider), isNull);

    await container
        .read(readerThemeControllerProvider.notifier)
        .setTheme(readerThemeSand);
    expect(container.read(readerThemeControllerProvider), 'sand');
    expect(prefs.getString(ReaderThemeController.key), 'sand');

    final next = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(next.dispose);
    expect(next.read(readerThemeControllerProvider), 'sand');
  });

  testWidgets(
    'theme picker shows sixteen preview circles and a gold selected ring',
    (tester) async {
      ReaderTheme? picked;
      await tester.pumpWidget(
        app(
          ReaderThemePickerPanel(
            theme: readerThemeLight,
            selected: readerThemeSand,
            onSelect: (theme) => picked = theme,
          ),
        ),
      );
      expect(find.text('ع'), findsNWidgets(16));
      expect(find.text('للمصحف فقط'), findsOneWidget);
      expect(find.text('فاتح'), findsOneWidget);
      expect(find.text('زيتوني هادئ'), findsOneWidget);
      expect(find.text('بحري فاتح'), findsOneWidget);
      expect(find.text('أرجواني ليلي'), findsOneWidget);
      expect(find.text('أسود نقي'), findsOneWidget);
      expect(find.text('أزرق سماوي'), findsOneWidget);
      expect(find.text('نعناعي'), findsOneWidget);
      expect(find.text('فحمي دافئ'), findsOneWidget);
      expect(find.text('عنابي'), findsOneWidget);
      final goldRings = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).shape == BoxShape.circle &&
            (widget.decoration! as BoxDecoration).border != null &&
            ((widget.decoration! as BoxDecoration).border! as Border)
                    .top
                    .color ==
                kReaderGold,
      );
      expect(goldRings, findsOneWidget);

      await tester.tap(find.text('داكن'));
      expect(picked?.id, 'dark');
    },
  );

  testWidgets('the three-dot menu carries every approved item', (tester) async {
    var copied = 0;
    await tester.pumpWidget(
      app(
        ReaderMenuPanel(
          theme: readerThemeDark,
          currentThemeLabel: 'داكن',
          onAppearance: () {},
          onGoToPage: () {},
          onBookmarks: () {},
          onTafsir: () {},
          onRecitation: () {},
          onCopyPage: () => copied++,
          onSettings: () {},
        ),
      ),
    );
    for (final label in <String>[
      'مظهر القارئ',
      'الانتقال إلى صفحة',
      'العلامات',
      'التفسير',
      'التلاوة',
      'نسخ الصفحة',
      'إعدادات القراءة',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('داكن'), findsOneWidget);
    expect(find.text('حجم خط الآيات'), findsNothing);
    await tester.tap(find.text('نسخ الصفحة'));
    expect(copied, 1);
  });

  testWidgets('a flat reader surface draws no backdrop blur', (tester) async {
    await tester.pumpWidget(
      app(
        const SizedBox(
          width: 200,
          child: ReaderGlass(
            theme: readerThemeDark,
            radius: 24,
            blurred: false,
            child: SizedBox(height: 60),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ReaderGlass), findsOneWidget);
  });

  testWidgets('the go-to picker edits the page, shows surah/juz and confirms', (
    tester,
  ) async {
    var confirmed = 0;
    var cancelled = 0;
    await tester.pumpWidget(
      app(
        ReaderGoToPagePanel(
          theme: readerThemeDark,
          currentPage: 20,
          onConfirm: (page) => confirmed = page,
          onCancel: () => cancelled++,
        ),
      ),
    );
    expect(find.text('الانتقال إلى صفحة'), findsOneWidget);
    expect(find.textContaining('البقرة'), findsWidgets);
    expect(find.textContaining('الجزء'), findsOneWidget);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller?.text, '20');
    expect(tester.widget<Slider>(find.byType(Slider)).value, 20);

    await tester.enterText(field, '604');
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 604);
    await tester.tap(find.text('انتقال'));
    expect(confirmed, 604);

    await tester.tap(find.text('إلغاء'));
    expect(cancelled, 1);
  });

  testWidgets('the progress pill page number follows the finger live', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        SizedBox(
          width: 360,
          child: ReaderProgressPill(
            theme: readerThemeLight,
            page: 20,
            onSeek: (_) {},
            onSeekStart: () {},
            onSeekEnd: () {},
            onQuickSettings: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('20'), findsOneWidget);
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(70, 0));
    await tester.pump();
    final preview = tester.widget<Slider>(slider).value.round();
    expect(preview, isNot(20));
    expect(find.text('$preview'), findsOneWidget);
    expect(find.text('20'), findsNothing);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('top chrome leaves exactly 6dp between title and tools', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ReaderChromeTopBar(
          page: 20,
          bookmarked: false,
          menuActive: true,
          theme: readerThemeDark,
          onClose: () {},
          onToggleBookmark: () {},
          onShowBookmarks: () {},
          onShare: () {},
          onOpenMenu: () {},
        ),
      ),
    );
    expect(find.textContaining('604'), findsOneWidget);
    final glasses = find.byType(ReaderGlass);
    expect(glasses, findsNWidgets(3));
    final rects = <Rect>[
      for (var i = 0; i < 3; i++) tester.getRect(glasses.at(i)),
    ]..sort((a, b) => a.left.compareTo(b.left));
    // RTL: tools capsule is leftmost, title capsule beside it, close at right.
    expect(rects[1].left - rects[0].right, closeTo(6, 0.1));
    expect(find.byType(BackdropFilter), findsWidgets);
  });

  testWidgets('menu and theme panels stay overflow-free at 2x text', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReaderMenuPanel(
              theme: readerThemeLight,
              currentThemeLabel: 'فاتح',
              onAppearance: () {},
              onGoToPage: () {},
              onBookmarks: () {},
              onTafsir: () {},
              onRecitation: () {},
              onCopyPage: () {},
              onSettings: () {},
            ),
          ],
        ),
        textScaler: const TextScaler.linear(2),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      app(
        ReaderThemePickerPanel(
          theme: readerThemeLight,
          selected: readerThemeLight,
          onSelect: (_) {},
        ),
        textScaler: const TextScaler.linear(2),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
