import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/models/push_message.dart';
import 'package:khatwa/logic/services/push_service.dart';

void main() {
  test('maps a notification payload', () {
    final message = PushService.fromParts(
      notification: const RemoteNotification(title: 'Title', body: 'Body'),
    );

    expect(message.title, 'Title');
    expect(message.body, 'Body');
    expect(message.text, 'Title — Body');
  });

  test('falls back to the data payload', () {
    final message = PushService.fromParts(
      data: const <String, dynamic>{'title': 'DT', 'body': 'DB'},
    );

    expect(message.title, 'DT');
    expect(message.body, 'DB');
  });

  test('text drops empty parts', () {
    expect(const PushMessage(body: 'only').text, 'only');
    expect(const PushMessage().text, '');
  });

  test('keeps the data payload for routing', () {
    final message = PushService.fromParts(
      notification: const RemoteNotification(title: 'T', body: 'B'),
      data: const <String, dynamic>{
        'type': 'friend_finished',
        'group_id': 'g1',
      },
    );

    expect(message.type, 'friend_finished');
    expect(message.groupId, 'g1');
    expect(message.data['group_id'], 'g1');
  });

  test('a missing group id and type are null', () {
    final message = PushService.fromParts(
      data: const <String, dynamic>{'type': ''},
    );

    expect(message.type, isNull);
    expect(message.groupId, isNull);
  });

  test('carries the suggestion a notice is about', () {
    final message = PushService.fromParts(
      data: const <String, dynamic>{
        'type': 'suggestion_admin_reply',
        'suggestion_id': 's1',
        'notification_id': '42',
      },
    );

    expect(message.suggestionId, 's1');
    expect(message.notificationId, 42);
  });

  test('a notice with no suggestion or id reports null for each', () {
    final message = PushService.fromParts(
      data: const <String, dynamic>{'notification_id': 'not-a-number'},
    );

    expect(message.suggestionId, isNull);
    expect(message.notificationId, isNull);
    expect(message.groupId, isNull);
  });
}
