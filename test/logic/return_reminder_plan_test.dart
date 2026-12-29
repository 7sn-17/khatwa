import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/return_reminder_provider.dart';
import 'package:khatwa/logic/services/return_reminder_plan.dart';
import 'package:khatwa/logic/services/return_reminder_service.dart';
import 'package:khatwa/ui/widgets/return_reminder_gate.dart';
import 'package:material_ui/material_ui.dart';

class _FakeReturnReminderService extends ReturnReminderService {
  int initCalls = 0;
  int resetCalls = 0;
  int cancelCalls = 0;

  @override
  Future<void> init() async {
    initCalls++;
  }

  @override
  Future<void> resetAndSchedule() async {
    resetCalls++;
  }

  @override
  Future<void> cancelAll() async {
    cancelCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('starts two days later at 6 PM device time, then every three days', () {
    final now = DateTime(2026, 12, 28, 10, 5);
    final plan = planReturnReminders(now: now);

    expect(plan, hasLength(kReturnReminderCount));
    expect(plan.first.at, DateTime(2026, 12, 30, 18));
    expect(plan.first.index, 0);
    expect(plan.first.id, returnReminderId(0));
    for (var i = 0; i < plan.length; i++) {
      final expected = DateTime(2026, 12, 28 + 2 + i * 3, 18);
      expect(plan[i].at, expected, reason: 'slot $i');
      expect(plan[i].at.hour, 18);
      expect(plan[i].at.minute, 0);
      expect(plan[i].id, returnReminderId(i));
    }
    // Thirty occurrences: two days then 29 × three days later ≈ three months.
    expect(plan.last.at, DateTime(2027, 3, 27, 18));
  });

  test('cycles the three exact Arabic messages and resets on a new open', () {
    final firstOpen = planReturnReminders(now: DateTime(2026, 12, 28, 10));
    expect(firstOpen[0].title, 'وينك؟ من زمان ما شفناك');
    expect(firstOpen[0].body, 'افتح خطوة وكمل وردك من مطرح ما وقفت.');
    expect(firstOpen[1].title, 'لسا وردك ناطرك، وينك؟');
    expect(firstOpen[1].body, 'لا تخليه يتراكم عليك أكثر.');
    expect(firstOpen[2].title, 'طولت الغيبة علينا');
    expect(firstOpen[2].body, 'افتح خطوة وكمل وردك.');
    for (var i = 0; i < firstOpen.length; i++) {
      final copy = kReturnReminderCopies[i % 3];
      expect(firstOpen[i].title, copy.title, reason: 'slot $i title');
      expect(firstOpen[i].body, copy.body, reason: 'slot $i body');
    }
    expect(firstOpen[29].title, kReturnReminderCopies[2].title);

    final reopened = planReturnReminders(now: DateTime(2027, 2, 10, 21));
    expect(reopened.first.title, kReturnReminderCopies.first.title);
    expect(reopened.first.body, kReturnReminderCopies.first.body);
    expect(reopened.first.at, DateTime(2027, 2, 12, 18));
  });

  test('ids are reserved, stable, unique and outside every other reminder', () {
    final ids = <int>{
      for (var i = 0; i < kReturnReminderCount; i++) returnReminderId(i),
    };
    expect(ids, hasLength(kReturnReminderCount));
    for (final id in ids) {
      expect(id, inInclusiveRange(0, 0x7FFFFFFF));
      expect(id, isNot(0x7FFF0001));
    }
  });

  test(
    'service cancels, schedules all 30, and never prompts for permission',
    () {
      final source = File('lib/logic/services/return_reminder_service.dart')
          .readAsStringSync();
      expect(source, contains("channelId = 'return_reminders_v1'"));
      expect(source, contains("channelName = 'تذكير بالعودة'"));
      expect(source, contains('createNotificationChannel'));
      expect(source, contains('zonedSchedule'));
      expect(source, contains('planReturnReminders'));
      expect(
        source,
        contains('for (var index = 0; index < kReturnReminderCount'),
      );
      expect(source, contains('_plugin.cancel('));
      expect(source.contains('_plugin.cancelAll('), isFalse);
      expect(source.contains('requestNotificationsPermission'), isFalse);
      expect(source.contains('requestExactAlarmsPermission'), isFalse);

      final reset = source.substring(
        source.indexOf('Future<void> resetAndSchedule()'),
        source.indexOf('Future<void> cancelAll()'),
      );
      expect(
        reset.indexOf('_cancelScheduled()'),
        lessThan(reset.indexOf('_plugin.zonedSchedule(')),
      );
      expect(reset, contains('planReturnReminders(now: now)'));
    },
  );

  test('channel is absent from app settings and l10n', () {
    final settingsFiles = Directory('lib/ui/screens')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    for (final file in settingsFiles) {
      final source = file.readAsStringSync();
      expect(
        source.contains('return_reminders_v1'),
        isFalse,
        reason: file.path,
      );
      expect(source.contains('تذكير بالعودة'), isFalse, reason: file.path);
    }
    for (final path in const ['lib/l10n/app_ar.arb', 'lib/l10n/app_en.arb']) {
      final source = File(path).readAsStringSync();
      expect(source.contains('تذكير بالعودة'), isFalse, reason: path);
      expect(source.contains('return_reminders_v1'), isFalse, reason: path);
    }
  });

  testWidgets('gate resets on cold open and every resume', (tester) async {
    final fake = _FakeReturnReminderService();
    final account = (id: 'u1', name: 'Member', avatarUrl: null, email: null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          returnReminderServiceProvider.overrideWithValue(fake),
          accountUserProvider.overrideWithValue(account),
        ],
        child: const ReturnReminderGate(child: SizedBox.shrink()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(fake.initCalls, 1);
    expect(fake.resetCalls, 1);
    expect(fake.cancelCalls, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(fake.resetCalls, 2);
  });

  testWidgets('gate schedules nothing while signed out', (tester) async {
    final fake = _FakeReturnReminderService();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          returnReminderServiceProvider.overrideWithValue(fake),
          accountUserProvider.overrideWithValue(null),
        ],
        child: const ReturnReminderGate(child: SizedBox.shrink()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(fake.initCalls, 1);
    expect(fake.resetCalls, 0);
    expect(fake.cancelCalls, 0);
  });
}
