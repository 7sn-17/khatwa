import 'package:khatwa/core/models/push_message.dart';
import 'package:khatwa/logic/services/push_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'push_provider.g.dart';

/// The push (FCM) service.
@Riverpod(keepAlive: true)
PushService pushService(Ref ref) => PushService();

/// Messages that arrive while the app is open (shown as a snackbar). Kept alive
/// so the FCM stream is subscribed to exactly once.
@Riverpod(keepAlive: true)
Stream<PushMessage> foregroundMessages(Ref ref) =>
    ref.watch(pushServiceProvider).foregroundMessages;

/// Notifications the user tapped while the app was in the background, used to
/// open the right screen. Kept alive so it is subscribed to exactly once.
@Riverpod(keepAlive: true)
Stream<PushMessage> openedMessages(Ref ref) =>
    ref.watch(pushServiceProvider).openedMessages;
