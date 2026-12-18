import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:material_ui/material_ui.dart';

const _items = [
  AdhkarItem(id: 'a', text: 'سُبْحَانَ اللَّهِ', repeat: 2),
  AdhkarItem(
    id: 'b',
    text: 'الْحَمْدُ لِلَّهِ',
    repeat: 1,
    initialRemaining: 0,
  ),
];

Future<void> _pump(WidgetTester t, {List<String>? shared}) async {
  t.view.physicalSize = const Size(1080, 2200);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: AdhkarReadingScreen(
        title: 'أذكار الصباح',
        items: _items,
        onShareText: (s) async => shared?.add(s),
      ),
    ),
  );
}

void main() {
  testWidgets('repeat decrements, completes, never negative; card stays', (
    t,
  ) async {
    await _pump(t);
    expect(find.text('تم إنجاز 1 من 2'), findsOneWidget); // b starts completed
    await t.tap(find.byKey(const ValueKey('repeat_a')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('repeat_a')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('تم إنجاز 2 من 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('text_a')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('repeat_a'))); // no-op
    await t.pump();
    expect(find.text('0'), findsNWidgets(2));
  });

  testWidgets('share sends only that card text and keeps count', (t) async {
    final shared = <String>[];
    await _pump(t, shared: shared);
    await t.tap(find.byKey(const ValueKey('share_a')));
    await t.pump();
    expect(shared, ['سُبْحَانَ اللَّهِ']);
    expect(find.text('2'), findsOneWidget); // remaining unchanged
  });

  testWidgets('global font control scales every card', (t) async {
    await _pump(t);
    double size(String id) =>
        t.widget<Text>(find.byKey(ValueKey('text_$id'))).style!.fontSize!;
    final before = size('a');
    await t.tap(find.byKey(const ValueKey('font_increase')));
    await t.pump();
    expect(size('a'), before + 2);
    expect(size('b'), before + 2);
  });
}
