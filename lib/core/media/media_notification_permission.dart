import 'package:flutter/services.dart';

/// Asks Android 13+ for the notification permission before media playback,
/// so the system playback notification is allowed to appear. Fail-soft on
/// every other platform and in tests.
abstract final class MediaNotificationPermission {
  const MediaNotificationPermission._();

  static const MethodChannel _channel = MethodChannel('khatwa/prayer_device');

  static Future<void> ensure() async {
    try {
      await _channel.invokeMethod<void>('ensureNotificationPermission');
    } on MissingPluginException {
      // Tests / non-Android: nothing to ask.
    } on PlatformException {
      // A refusal leaves playback working; the prompt was already shown.
    }
  }
}
