import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every local/push alert must land on a fresh max-importance channel with
/// sound and vibration: Android freezes a channel's importance on existing
/// installs, so keeping the old IDs would leave low/silent channels in place.
void main() {
  test('the push sender and the app name the same fresh heads-up channel', () {
    final app = File('lib/logic/services/push_channel.dart').readAsStringSync();
    final sender = File('supabase/functions/send-notifications/index.ts')
        .readAsStringSync();

    expect(app, contains("'khatwa_activity_v2'"));
    expect(sender, contains('channel_id: "khatwa_activity_v2"'));
    expect(sender, isNot(contains('channel_id: "khatwa_activity"')));
    final manifestPatcher = File('tool/patch_android_release.py')
        .readAsStringSync();
    expect(
      manifestPatcher,
      contains('com.google.firebase.messaging.default_notification_channel_id'),
    );
    expect(manifestPatcher, contains('khatwa_activity_v2'));
  });

  test('wird, prayer and adhkar notifications each use a fresh channel', () {
    final wird = File('lib/logic/services/reminder_service.dart')
        .readAsStringSync();
    final prayer = File('lib/features/prayer/data/adhan_scheduler.dart')
        .readAsStringSync();
    final adhkar = File('lib/logic/services/adhkar_reminder_service.dart')
        .readAsStringSync();

    expect(wird, contains("'wird_reminders_v2'"));
    expect(prayer, contains("'prayer_notifications_v2'"));
    expect(adhkar, contains("'adhkar_reminders_v1'"));
    for (final source in <String>[wird, prayer, adhkar]) {
      expect(source, contains('Importance.max'));
    }
  });
}
