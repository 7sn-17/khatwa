import 'package:khatwa/core/models/push_message.dart';
import 'package:khatwa/logic/services/push_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'push_provider.g.dart';

/// The push (FCM) service.
@Riverpod(keepAlive: true)
PushService pushService(Ref ref) => PushService();

/// This device's FCM registration id, or null when Firebase is unavailable.
/// Shown in the profile so a notification can be tested from the Firebase
/// console.
@riverpod
Future<String?> pushRegistrationId(Ref ref) =>
    ref.watch(pushServiceProvider).registrationId();

/// Messages that arrive while the app is open (shown as a snackbar). Kept alive
/// so the FCM stream is subscribed to exactly once.
@Riverpod(keepAlive: true)
Stream<PushMessage> foregroundMessages(Ref ref) =>
    ref.watch(pushServiceProvider).foregroundMessages;
