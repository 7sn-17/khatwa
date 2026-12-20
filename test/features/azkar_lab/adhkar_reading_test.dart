import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_share_image.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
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
  DateTime? progressDay,
}) async {
  t.view.physicalSize = const Size(1080, 2200);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.light,
      home: AdhkarReadingScreen(
        title: 'أذكار الصباح',
        items: _items,
        onShareImage: onShareImage,
        progressService: progressService,
        progressCategory: progressCategory,
        progressDay: progressDay,
      ),
    ),
  );
}

void main() {
  testWidgets('counter starts at 0, increments to complete, then resets to 0', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 1 من 2'), findsOneWidget);

    // One tap past complete resets the cycle to 0.
    await tester.tap(find.byKey(const ValueKey('repeat_a')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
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
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(find.text('تم إنجاز 1 من 2'), findsOneWidget);
  });

  testWidgets('share sends the image handler and keeps the count', (
    tester,
  ) async {
    final shared = <String>[];
    await _pump(tester, onShareImage: (item) async => shared.add(item.id));
    await tester.tap(find.byKey(const ValueKey('share_a')));
    await tester.pump();
    expect(shared, ['a']);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('repeat_a')),
        matching: find.text('0'),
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
        matching: find.text('2'),
      ),
      findsOneWidget,
    );

    // The next day starts from zero.
    await _pump(
      tester,
      progressService: service,
      progressCategory: AdhkarCategoryId.morning,
      progressDay: day.add(const Duration(days: 1)),
    );
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
    service.dispose();
  });
}
