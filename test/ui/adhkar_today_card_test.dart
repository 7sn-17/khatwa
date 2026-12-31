import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/adhkar/application/adhkar_card_schedule.dart';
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
  test('card schedule follows all windows and priorities', () {
    final day = DateTime(2026, 12, 20);
    DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 20, h, m);
    final fajr = at(5, 30);
    final sunrise = at(6, 30);
    final dhuhr = at(12, 15);
    final asr = at(15, 20);
    final maghrib = at(17, 45);
    final isha = at(19, 15);
    AdhkarCardSlot slot(DateTime now, {bool Function(String key)? done}) =>
        adhkarCardSlotFor(
          now: now,
          fajr: fajr,
          sunrise: sunrise,
          dhuhr: dhuhr,
          asr: asr,
          maghrib: maghrib,
          isha: isha,
          isCompleted: done,
        );

    // Before Fajr the night still belongs to sleep.
    expect(slot(at(3)).state, AdhkarCardState.sleep);
    expect(slot(at(3)).progressKey, 'sleep');

    // Fajr: after-prayer wins over waking; completing it moves straight to
    // the secondary morning card before sunrise (owner example).
    expect(slot(fajr).state, AdhkarCardState.afterPrayer);
    expect(slot(fajr).progressKey, 'after_prayer:fajr');
    expect(
      slot(at(6), done: (k) => k == 'after_prayer:fajr').state,
      AdhkarCardState.morning,
    );
    // If Fajr after-prayer was missed, sunrise leaves waking until 09:00.
    expect(slot(sunrise).state, AdhkarCardState.waking);
    expect(slot(at(8, 59)).state, AdhkarCardState.waking);

    // 09:00 waking ends and morning begins.
    expect(slot(at(9)).state, AdhkarCardState.morning);

    // Dhuhr enters: one-hour after-prayer window; completing it returns to
    // morning immediately.
    expect(slot(dhuhr).state, AdhkarCardState.afterPrayer);
    expect(slot(dhuhr).progressKey, 'after_prayer:dhuhr');
    expect(
      slot(at(12, 30), done: (k) => k == 'after_prayer:dhuhr').state,
      AdhkarCardState.morning,
    );
    // After the hour without completion, back to secondary morning.
    expect(slot(at(13, 16)).state, AdhkarCardState.morning);

    // Asr window then back to morning.
    expect(slot(asr).progressKey, 'after_prayer:asr');
    expect(slot(at(16, 21)).state, AdhkarCardState.morning);

    // 18:00 evening; Maghrib window (17:45–18:45) takes priority until done.
    expect(slot(at(18)).progressKey, 'after_prayer:maghrib');
    expect(
      slot(at(18), done: (k) => k == 'after_prayer:maghrib').state,
      AdhkarCardState.evening,
    );
    expect(slot(at(18, 46)).state, AdhkarCardState.evening);

    // Isha window until 20:15, then sleep; completing Isha returns to evening.
    expect(slot(isha).progressKey, 'after_prayer:isha');
    expect(
      slot(isha, done: (k) => k == 'after_prayer:isha').state,
      AdhkarCardState.evening,
    );
    expect(slot(at(20, 16)).state, AdhkarCardState.sleep);

    // Fixed fallback still gives sensible phases without location.
    expect(adhkarCardSlotFor(now: at(18)).state, AdhkarCardState.evening);
    expect(day.year, 2026);
  });

  testWidgets('card shows each category and reports the tapped state', (
    tester,
  ) async {
    const expected = <AdhkarCardState, (String, IconData)>{
      AdhkarCardState.waking: ('أذكار الاستيقاظ', LucideIcons.sunrise),
      AdhkarCardState.morning: ('أذكار الصباح', LucideIcons.sun),
      AdhkarCardState.evening: ('أذكار المساء', LucideIcons.sunset),
      AdhkarCardState.sleep: ('أذكار النوم', LucideIcons.moonStar),
      AdhkarCardState.afterPrayer: ('أذكار بعد الصلاة', LucideIcons.sparkles),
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

    final eveningSlot = adhkarCardSlotFor(
      now: DateTime(2026, 12, 20, 18),
      fajr: DateTime(2026, 12, 20, 5, 30),
      sunrise: DateTime(2026, 12, 20, 6, 30),
      dhuhr: DateTime(2026, 12, 20, 12, 15),
      asr: DateTime(2026, 12, 20, 15, 10),
      maghrib: DateTime(2026, 12, 20, 17, 45),
      isha: DateTime(2026, 12, 20, 19, 15),
      isCompleted: (_) => false,
    );
    final eveningState = eveningSlot.state;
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
