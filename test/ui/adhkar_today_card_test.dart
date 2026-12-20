import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:khatwa/ui/widgets/adhkar_today_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child, {bool dark = false, double textScale = 1}) {
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpCard(
  WidgetTester tester,
  AdhkarTodayCard card, {
  bool dark = false,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(card, dark: dark, textScale: textScale));
  await tester.pump();
}

void main() {
  test('time-state logic follows Fajr and Asr, with a fixed-hour fallback', () {
    final day = DateTime(2026, 12, 20);
    final fajr = DateTime(2026, 12, 20, 5, 30);
    final asr = DateTime(2026, 12, 20, 15, 10);

    expect(
      adhkarCardStateFor(now: DateTime(2026, 12, 20, 3), fajr: fajr, asr: asr),
      AdhkarCardState.sleep,
    );
    expect(
      adhkarCardStateFor(now: fajr, fajr: fajr, asr: asr),
      AdhkarCardState.morning,
    );
    expect(
      adhkarCardStateFor(
        now: DateTime(2026, 12, 20, 14, 59),
        fajr: fajr,
        asr: asr,
      ),
      AdhkarCardState.morning,
    );
    expect(
      adhkarCardStateFor(now: asr, fajr: fajr, asr: asr),
      AdhkarCardState.evening,
    );
    expect(
      adhkarCardStateFor(
        now: DateTime(2026, 12, 20, 20, 59),
        fajr: fajr,
        asr: asr,
      ),
      AdhkarCardState.evening,
    );
    expect(
      adhkarCardStateFor(now: DateTime(2026, 12, 20, 21), fajr: fajr, asr: asr),
      AdhkarCardState.sleep,
    );

    // Without prayer times: 04:00–15:00 morning, 15:00–21:00 evening.
    expect(
      adhkarCardStateFor(now: DateTime(2026, 12, 20, 4)),
      AdhkarCardState.morning,
    );
    expect(
      adhkarCardStateFor(now: DateTime(2026, 12, 20, 15)),
      AdhkarCardState.evening,
    );
    expect(
      adhkarCardStateFor(now: DateTime(2026, 12, 20, 21)),
      AdhkarCardState.sleep,
    );
    expect(day.year, 2026);
  });

  testWidgets('card shows each category and reports the tapped state', (
    tester,
  ) async {
    const expected = <AdhkarCardState, (String, IconData)>{
      AdhkarCardState.morning: ('أذكار الصباح', LucideIcons.sun),
      AdhkarCardState.evening: ('أذكار المساء', LucideIcons.sunset),
      AdhkarCardState.sleep: ('أذكار النوم', LucideIcons.moonStar),
    };
    for (final entry in expected.entries) {
      final tapped = <AdhkarCardState>[];
      await _pumpCard(
        tester,
        AdhkarTodayCard(state: entry.key, onTap: tapped.add),
      );
      expect(find.text(entry.value.$1), findsOneWidget);
      expect(find.byIcon(entry.value.$2), findsOneWidget);
      await tester.tap(find.byType(AdhkarTodayCard));
      await tester.pump();
      expect(tapped, <AdhkarCardState>[entry.key]);
    }
  });

  testWidgets('no timing label or pill appears anywhere on the card', (
    tester,
  ) async {
    for (final state in AdhkarCardState.values) {
      await _pumpCard(tester, AdhkarTodayCard(state: state, onTap: (_) {}));
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((widget) => widget.data ?? '')
          .toList();
      for (final text in texts) {
        expect(text, isNot(contains('وقتها')));
        expect(text, isNot(contains('بعد الفجر')));
        expect(text, isNot(contains('بعد العصر')));
        expect(text, isNot(contains('الآن')));
      }
    }
  });

  testWidgets('in-progress shows real counts and a progress line', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      AdhkarTodayCard(
        state: AdhkarCardState.morning,
        completedCount: 3,
        totalCount: 24,
        onTap: (_) {},
      ),
    );
    expect(find.text('أكملت 3 من 24'), findsOneWidget);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, closeTo(3 / 24, 0.0001));
    expect(find.byIcon(LucideIcons.check), findsNothing);
  });

  testWidgets('completed state shows the check badge and stays tappable', (
    tester,
  ) async {
    final tapped = <AdhkarCardState>[];
    await _pumpCard(
      tester,
      AdhkarTodayCard(
        state: AdhkarCardState.morning,
        completedCount: 24,
        totalCount: 24,
        isCompleted: true,
        onTap: tapped.add,
      ),
    );
    expect(find.text('أتممتها اليوم، تقبل الله'), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.byType(AdhkarTodayCard));
    await tester.pump();
    expect(tapped, <AdhkarCardState>[AdhkarCardState.morning]);
  });

  testWidgets('light and dark render at a large text scale without overflow', (
    tester,
  ) async {
    for (final dark in <bool>[false, true]) {
      for (final state in AdhkarCardState.values) {
        await _pumpCard(
          tester,
          AdhkarTodayCard(
            state: state,
            completedCount: 3,
            totalCount: 24,
            onTap: (_) {},
          ),
          dark: dark,
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('period rollover presents the next category uncompleted', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final store = AdhkarProgressStore(prefs);
    final service = AdhkarProgressService(store);
    final day = DateTime(2026, 12, 20);
    await store.save(
      day: day,
      category: 'morning',
      counts: <String, int>{'a': 2},
      completedCount: 2,
      totalCount: 2,
    );

    final eveningState = adhkarCardStateFor(
      now: DateTime(2026, 12, 20, 17),
      fajr: DateTime(2026, 12, 20, 5, 30),
      asr: DateTime(2026, 12, 20, 15, 10),
    );
    expect(eveningState, AdhkarCardState.evening);
    final evening = service.progressFor(day, 'evening');
    expect(evening.isCompleted, isFalse);
    expect(evening.completedCount, 0);

    await _pumpCard(
      tester,
      AdhkarTodayCard(
        state: eveningState,
        completedCount: evening.completedCount,
        totalCount: evening.totalCount,
        isCompleted: evening.isCompleted,
        onTap: (_) {},
      ),
    );
    expect(find.text('أذكار المساء'), findsOneWidget);
    expect(find.text('اختم نهارك بذكر الله'), findsOneWidget);
    expect(find.text('أتممتها اليوم، تقبل الله'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(service.progressFor(day, 'morning').isCompleted, isTrue);
    service.dispose();
  });
}
