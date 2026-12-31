import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/adhkar_clock.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_fonts.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_share_image.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/widgets/design/khatwa_celebration.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _items = [
  AdhkarItem(id: 'a', text: 'سُبْحَانَ اللَّهِ', repeat: 2),
  AdhkarItem(id: 'b', text: 'الْحَمْدُ لِلَّهِ', repeat: 1),
];

Future<void> _pump(
  WidgetTester t, {
  Future<void> Function(AdhkarItem)? onShareImage,
  AdhkarProgressService? progressService,
  AdhkarCategoryId? progressCategory,
  String? progressKey,
  DateTime? progressDay,
  AdhkarWindowClock? windowClock,
  List<AdhkarItem> items = _items,
  bool reduceMotion = false,
}) async {
  t.view.physicalSize = const Size(1080, 2200);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child ?? const SizedBox.shrink(),
      ),
      home: AdhkarReadingScreen(
        title: 'أذكار الصباح',
        items: items,
        onShareImage: onShareImage,
        progressService: progressService,
        progressCategory: progressCategory,
        progressKey: progressKey,
        progressDay: progressDay,
        windowClock: windowClock,
      ),
    ),
  );
}

void main() {
  testWidgets('completing a dhikr reports its category and repeat', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final events = <AdhkarItemEvent>[];
    final service = AdhkarProgressService(
      AdhkarProgressStore(prefs),
      onItemCompleted: (event) async => events.add(event),
    );
    await _pump(
      tester,
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: DateTime(2026, 12, 20),
    );
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    expect(events, hasLength(1));
    expect(events.single.category, 'morning');
    expect(events.single.itemId, 'a');
    expect(events.single.repeat, 2);
    expect(events.single.totalItems, 2);
    service.dispose();
  });

  testWidgets('the floating pill shows the remaining count and decrements', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);

    // Tapping the card itself also decrements.
    await tester.tap(find.byKey(const ValueKey('text_a')));
    await tester.pump(const Duration(milliseconds: 450));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 1 من 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('done')), findsOneWidget);

    // A completed dhikr is final for today: further taps do nothing at all.
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('text_a')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 1 من 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('text_a')), findsOneWidget);
  });

  testWidgets('a one-repeat dhikr completes on its first tap', (tester) async {
    await _pump(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_b')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 1 من 2'), findsOneWidget);
  });

  testWidgets('share is a corner control that keeps the count', (tester) async {
    final shared = <String>[];
    await _pump(tester, onShareImage: (item) async => shared.add(item.id));
    await tester.tap(find.byKey(const ValueKey('share_a')));
    await tester.pump();
    expect(shared, ['a']);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('default font is the smallest step; increase grows every card', (
    tester,
  ) async {
    await _pump(tester);
    double size(String id) =>
        tester.widget<Text>(find.byKey(ValueKey('text_$id'))).style!.fontSize!;
    expect(size('a'), AdhkarStyles.minFontSize);
    await tester.tap(find.byKey(const ValueKey('font_decrease')));
    await tester.pump();
    expect(size('a'), AdhkarStyles.minFontSize);
    await tester.tap(find.byKey(const ValueKey('font_increase')));
    await tester.pump();
    expect(size('a'), AdhkarStyles.minFontSize + AdhkarStyles.fontStep);
    expect(size('b'), AdhkarStyles.minFontSize + AdhkarStyles.fontStep);
  });

  testWidgets('the floating bar picks a bundled font and persists it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final service = AdhkarProgressService(AdhkarProgressStore(prefs));
    final day = DateTime(2026, 12, 20);
    await _pump(
      tester,
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: day,
    );

    String family(String id) => tester
        .widget<Text>(find.byKey(ValueKey('text_$id')))
        .style!
        .fontFamily!;
    expect(family('a'), AdhkarStyles.arabicFontFamily);

    await tester.tap(find.byKey(const ValueKey('font_family')));
    await tester.pumpAndSettle();
    expect(find.text('نوع الخط'), findsOneWidget);
    final uiOption = find.byKey(
      const ValueKey('font_option_IBM Plex Sans Arabic'),
    );
    await tester.ensureVisible(uiOption);
    await tester.pumpAndSettle();
    await tester.tap(uiOption);
    await tester.pumpAndSettle();
    expect(family('a'), 'IBM Plex Sans Arabic');
    expect(service.fontFamily(), 'IBM Plex Sans Arabic');

    await _pump(
      tester,
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: day,
    );
    expect(family('a'), 'IBM Plex Sans Arabic');
    service.dispose();
  });

  testWidgets('chosen font also styles prefix, reference and note', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final service = AdhkarProgressService(AdhkarProgressStore(prefs));
    const rich = AdhkarItem(
      id: 'rich',
      prefix: 'أَعُوذُ بِاللهِ',
      text: 'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ',
      repeat: 1,
      reference: 'آية الكرسى - البقرة 255',
      note: 'من قالها حين يصبح',
    );
    await _pump(
      tester,
      items: const <AdhkarItem>[rich],
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: DateTime(2026, 12, 20),
    );
    await tester.tap(find.byKey(const ValueKey('font_family')));
    await tester.pumpAndSettle();
    final option = find.byKey(const ValueKey('font_option_Cairo'));
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();

    for (final key in <String>[
      'prefix_rich',
      'text_rich',
      'reference_rich',
      'note_rich',
    ]) {
      expect(
        tester.widget<Text>(find.byKey(ValueKey(key))).style!.fontFamily,
        'Cairo',
        reason: key,
      );
    }
    service.dispose();
  });

  test('many bundled dhikr fonts are offered, keeping existing faces', () {
    expect(kAdhkarFontOptions.length, greaterThan(20));
    expect(kAdhkarFontOptions.first.family, 'Muhannad');
    expect(AdhkarStyles.arabicFontFamily, 'Muhannad');
    expect(
      kAdhkarFontOptions.map((option) => option.family).toSet().length,
      kAdhkarFontOptions.length,
    );
    final families = kAdhkarFontOptions.map((o) => o.family).toSet();
    for (final existing in <String>[
      'DroidNaskhShiftAlt',
      'NotoNaskhArabic',
      'ScheherazadeNew',
      'Lateef',
      'Amiri',
      'ArefRuqaa',
      'ReemKufi',
      'ElMessiri',
      'Tajawal',
      'Almarai',
      'Cairo',
      'Mirza',
      'IBM Plex Sans Arabic',
    ]) {
      expect(families, contains(existing), reason: existing);
    }
    for (final added in <String>[
      'NotoKufiArabic',
      'NotoSansArabic',
      'Rakkas',
      'Lalezar',
      'Harmattan',
      'Changa',
      'ReadexPro',
      'Kufam',
    ]) {
      expect(families, contains(added), reason: added);
    }
  });

  test('Athkari default card metrics match the extracted card settings', () {
    final palette = AdhkarPalette.fromTokens(KhatwaTokens.light);
    final body = AdhkarStyles.adhkarText(
      palette,
      fontSize: 20,
      completed: false,
    );
    expect(body.fontFamily, 'Muhannad');
    expect(body.fontWeight, FontWeight.w400);
    expect(body.height, 1.6);
    expect(AdhkarStyles.alignmentFor('Muhannad'), TextAlign.justify);
    expect(AdhkarStyles.prefixSizeFor(20, 'Muhannad'), 14);
    expect(AdhkarStyles.prefixSizeFor(40, 'Muhannad'), 22);
    expect(AdhkarStyles.noteSizeFor(20, 'Muhannad'), 12);
    expect(AdhkarStyles.noteSizeFor(40, 'Muhannad'), 18);
    // Existing faces keep their previous metrics untouched.
    final old = AdhkarStyles.adhkarText(
      palette,
      fontSize: 20,
      completed: false,
      fontFamily: 'DroidNaskhShiftAlt',
    );
    expect(old.fontWeight, FontWeight.w500);
    expect(old.height, 1.7);
    expect(AdhkarStyles.alignmentFor('DroidNaskhShiftAlt'), TextAlign.center);
    expect(AdhkarStyles.prefixSizeFor(20, 'DroidNaskhShiftAlt'), 13.5);
    expect(AdhkarStyles.noteSizeFor(20, 'DroidNaskhShiftAlt'), 12);
  });

  testWidgets('prefix, reference and note render around the dhikr', (
    tester,
  ) async {
    const rich = AdhkarItem(
      id: 'rich',
      prefix: 'أَعُوذُ بِاللهِ مِنْ الشَّيْطَانِ الرَّجِيمِ',
      text: 'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ',
      repeat: 1,
      reference: 'آية الكرسى - البقرة 255',
      note: 'من قالها حين يصبح',
    );
    await _pump(tester, items: const <AdhkarItem>[rich]);
    expect(find.byKey(const ValueKey('prefix_rich')), findsOneWidget);
    expect(find.text('آية الكرسى - البقرة 255'), findsOneWidget);
    expect(find.text('من قالها حين يصبح'), findsOneWidget);
    expect(find.byKey(const ValueKey('text_rich')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long card with a large text scale never clips or overflows', (
    tester,
  ) async {
    const long = AdhkarItem(
      id: 'long',
      prefix: 'بِسْمِ اللهِ الرَّحْمنِ الرَّحِيم',
      text:
          'اللَّهُمَّ إِنِّي أَسْأَلُكَ الْعَفْوَ وَالْعَافِيَةَ '
          'فِي الدُّنْيَا وَالْآخِرَةِ، اللَّهُمَّ إِنِّي أَسْأَلُكَ '
          'الْعَفْوَ وَالْعَافِيَةَ فِي دِينِي وَدُنْيَايَ وَأَهْلِي '
          'وَمَالِي.',
      repeat: 3,
      reference: 'سنن أبي داود',
      note: 'كان النبي صلى الله عليه وسلم يدعو بها كل صباح ومساء.',
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(2),
            size: Size(390, 844),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: AdhkarCard(
                    item: long,
                    count: 0,
                    fontSize: AdhkarStyles.maxFontSize,
                    palette: AdhkarPalette.fromTokens(KhatwaTokens.light),
                    variant: AdhkarVariant.day,
                    onRepeat: () {},
                    onShare: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('text_long')), findsOneWidget);
  });

  testWidgets('finishing the whole group shows the celebration once', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(KhatwaCelebration), findsOneWidget);
    expect(find.text('أنهيته لليوم'), findsOneWidget);
    // Dismissible by tapping the overlay.
    await tester.tap(find.byType(KhatwaCelebration));
    await tester.pump();
    expect(find.byType(KhatwaCelebration), findsNothing);
  });

  testWidgets('the celebration respects reduce motion', (tester) async {
    await _pump(tester, reduceMotion: true);
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    await tester.pump();
    expect(find.text('أنهيته لليوم'), findsOneWidget);
    expect(tester.takeException(), isNull);
    KhatwaCelebration.dismiss();
    await tester.pump();
  });

  testWidgets('the bottom bar floats inside the screen margins', (
    tester,
  ) async {
    await _pump(tester);
    final bar = find.byKey(const ValueKey('adhkar_floating_bar'));
    expect(bar, findsOneWidget);
    final size = tester.getSize(bar);
    expect(size.width, lessThan(360));
  });

  testWidgets('the share renderer writes a complete PNG with the app mark', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('khatwa_share_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = await tester.runAsync(
      () => AdhkarCardShare.render(
        item: _items.first,
        palette: AdhkarPalette.fromTokens(KhatwaTokens.light),
        variant: AdhkarVariant.day,
        appName: 'خطوة',
        directoryProvider: () async => dir,
      ),
    );
    expect(file, isNotNull);
    final bytes = file!.readAsBytesSync();
    expect(bytes.length, greaterThan(1000));
    // PNG signature + complete IEND chunk.
    expect(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(bytes.sublist(bytes.length - 8), [73, 69, 78, 68, 174, 66, 96, 130]);
  });

  test('image share payload is the PNG alone with no caption or subject', () {
    final file = File('/tmp/khatwa_adhkar_test.png');
    final params = AdhkarCardShare.shareParamsFor(file);
    expect(params.files, isNotNull);
    expect(params.files, hasLength(1));
    expect(params.files!.single.path, file.path);
    expect(params.files!.single.mimeType, 'image/png');
    expect(params.text, isNull);
    expect(params.subject, isNull);
    expect(params.title, isNull);
  });

  testWidgets(
    'sleep partial progress resumes in the same window after midnight',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final service = AdhkarProgressService(AdhkarProgressStore(prefs));
      var wallNow = DateTime(2026, 12, 31, 23, 50);
      final base = fixedAdhkarWindowClock(wallNow);
      final clock = AdhkarWindowClock(
        now: () => wallNow,
        timesFor: base.timesFor,
      );
      await _pump(
        tester,
        progressService: service,
        progressCategory: AdhkarCategoryId.sleep,
        windowClock: clock,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('repeat_b')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('repeat_b')));
      await tester.pump();
      expect(find.text('تم إنجاز 1 من 2'), findsOneWidget);

      wallNow = DateTime(2027, 1, 1, 0, 10);
      await _pump(
        tester,
        progressService: service,
        progressCategory: AdhkarCategoryId.sleep,
        windowClock: clock,
      );
      expect(find.text('تم إنجاز 1 من 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('repeat_a')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('repeat_a')));
      await tester.pump();
      await tester.pump();
      KhatwaCelebration.dismiss();
      await tester.pump();
      final anchor = DateTime(2026, 12, 31);
      expect(service.progressFor(anchor, 'sleep').isCompleted, isTrue);
      service.dispose();
    },
  );

  testWidgets(
    'sleep completed before midnight stays complete after midnight until Fajr',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final service = AdhkarProgressService(AdhkarProgressStore(prefs));
      var wallNow = DateTime(2026, 12, 31, 23, 50);
      final clock = fixedAdhkarWindowClock(wallNow);
      // The clock reads the mutable wallNow through this closure.
      final liveClock = AdhkarWindowClock(
        now: () => wallNow,
        timesFor: clock.timesFor,
      );
      await _pump(
        tester,
        progressService: service,
        progressCategory: AdhkarCategoryId.sleep,
        windowClock: liveClock,
      );
      await tester.tap(find.byKey(const ValueKey('repeat_a')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('repeat_a')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('repeat_b')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('repeat_b')));
      await tester.pump();
      await tester.pump();
      KhatwaCelebration.dismiss();
      await tester.pump();
      final anchor = DateTime(2026, 12, 31);
      expect(service.progressFor(anchor, 'sleep').isCompleted, isTrue);

      wallNow = DateTime(2027, 1, 1, 0, 10);
      await _pump(
        tester,
        progressService: service,
        progressCategory: AdhkarCategoryId.sleep,
        windowClock: liveClock,
      );
      expect(find.text('تم إنجاز 2 من 2'), findsOneWidget);

      // After Fajr the night window is over and the next window is fresh.
      wallNow = DateTime(2027, 1, 1, 5, 31);
      await _pump(
        tester,
        progressService: service,
        progressCategory: AdhkarCategoryId.sleep,
        windowClock: liveClock,
      );
      expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
      wallNow = DateTime(2027, 1, 1, 19, 16);
      await _pump(
        tester,
        progressService: service,
        progressCategory: AdhkarCategoryId.sleep,
        windowClock: liveClock,
      );
      expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
      expect(service.progressFor(DateTime(2027), 'sleep').isCompleted, isFalse);
      service.dispose();
    },
  );

  testWidgets(
    'after-prayer screen carries across a prayer boundary under the new prayer',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final events = <AdhkarItemEvent>[];
      final service = AdhkarProgressService(
        AdhkarProgressStore(prefs),
        onItemCompleted: (event) async => events.add(event),
      );
      var wallNow = DateTime(2026, 12, 31, 12, 30);
      final base = fixedAdhkarWindowClock(wallNow);
      final clock = AdhkarWindowClock(
        now: () => wallNow,
        timesFor: base.timesFor,
      );
      await _pump(
        tester,
        progressService: service,
        progressCategory: AdhkarCategoryId.afterPrayer,
        progressKey: 'after_prayer:dhuhr',
        windowClock: clock,
        items: const <AdhkarItem>[
          AdhkarItem(id: 'p1', text: 'سُبْحَانَ اللَّهِ', repeat: 1),
          AdhkarItem(id: 'p2', text: 'الْحَمْدُ لِلَّهِ', repeat: 1),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('repeat_p1')));
      await tester.pump();
      expect(events.single.itemId, 'dhuhr:p1');

      // Asr enters before the set is complete: Dhuhr's point is gone and the
      // same screen starts Asr's window fresh.
      wallNow = DateTime(2026, 12, 31, 15, 21);
      await tester.tap(find.byKey(const ValueKey('repeat_p1')));
      await tester.pump();
      expect(events, hasLength(2));
      expect(events.last.itemId, 'asr:p1');
      expect(
        service
            .progressFor(DateTime(2026, 12, 31), 'after_prayer:dhuhr')
            .completedCount,
        1,
      );
      expect(
        service
            .progressFor(DateTime(2026, 12, 31), 'after_prayer:asr')
            .completedCount,
        1,
      );
      service.dispose();
    },
  );

  testWidgets('progress persists per day and restores when reopened', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final service = AdhkarProgressService(AdhkarProgressStore(prefs));
    final day = DateTime(2026, 12, 20);
    await _pump(
      tester,
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: day,
    );

    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('repeat_b')));
    await tester.pump();
    await tester.pump();
    KhatwaCelebration.dismiss();
    await tester.pump();

    final saved = service.progressFor(day, 'morning');
    expect(saved.counts, <String, int>{'a': 2, 'b': 1});
    expect(saved.completedCount, 2);
    expect(saved.totalCount, 2);
    expect(saved.isCompleted, isTrue);

    // Reopening the same day restores the real counts.
    await _pump(
      tester,
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: day,
    );
    expect(find.text('تم إنجاز 2 من 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );

    // The next day starts from zero remaining counts.
    await _pump(
      tester,
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: day.add(const Duration(days: 1)),
    );
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    service.dispose();
  });
}
