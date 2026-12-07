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
}
