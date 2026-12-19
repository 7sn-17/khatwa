import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:khatwa/core/media/media_notification_permission.dart';

/// The thin Dart side of the app's own Android device channel
/// (`khatwa/prayer_device`).
///
/// Every method is fail-soft: on a platform/test where the channel is not
/// registered the call simply returns its neutral value, so the prayer
/// feature stays usable.
class PrayerDevice {
  PrayerDevice._();

  static const MethodChannel _channel = MethodChannel('khatwa/prayer_device');

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Whether Android currently exempts Khatwa from battery optimisation.
  static Future<bool> isIgnoringBatteryOptimizations() async =>
      await _call<bool>('isIgnoringBatteryOptimizations') ?? false;

  /// Opens Android's "allow unrestricted background use" dialog.
  static Future<void> requestIgnoreBatteryOptimizations() async {
    await _call<void>('requestIgnoreBatteryOptimizations');
  }

  /// Holds a partial wake lock while the adhan plays.
  static Future<void> acquireWakeLock() async {
    await _call<void>('acquireWakeLock');
  }

  static Future<void> releaseWakeLock() async {
    await _call<void>('releaseWakeLock');
  }

  /// Starts/stops the repeating adhan vibration pattern (honours the
  /// «الاهتزاز» switch).
  static Future<void> startAdhanVibration() async {
    await _call<void>('startAdhanVibration');
  }

  static Future<void> stopAdhanVibration() async {
    await _call<void>('stopAdhanVibration');
  }

  /// Switches the ringer to silent/vibrate for [minutes] and schedules the
  /// native restore broadcast, remembering the previous mode. A refusal is
  /// harmless: the adhan itself is unaffected.
  static Future<void> silenceFor(int minutes, {required bool vibrate}) async {
    await _call<void>('silenceFor', <String, Object>{
      'minutes': minutes,
      'vibrate': vibrate,
    });
  }

  /// Restores the ringer mode saved by [silenceFor] (if still ours).
  static Future<void> restoreRinger() async {
    await _call<void>('restoreRinger');
  }

  /// Plays Android's own default alarm ringtone, looping, as the fallback
  /// until the chosen adhan voice has been downloaded.
  static Future<void> playFallbackAlarm() async {
    await _call<void>('playFallbackAlarm');
  }

  static Future<void> stopFallbackAlarm() async {
    await _call<void>('stopFallbackAlarm');
  }

  /// Whether Android allows the full-screen adhan intent (Android 14+).
  static Future<bool?> fullScreenIntentPermittedOrNull() =>
      _call<bool>('fullScreenIntentPermitted');

  static Future<bool> fullScreenIntentPermitted() async =>
      await fullScreenIntentPermittedOrNull() ?? false;

  /// Opens the system page where the member allows full-screen alerts.
  static Future<void> requestFullScreenIntentPermission() async {
    await _call<void>('requestFullScreenIntentPermission');
  }

  /// Prepares the activity to appear over the lock screen and turn the screen
  /// on while an adhan is showing.
  static Future<void> enterAdhanWindow() async {
    await _call<void>('enterAdhanWindow');
  }

  static Future<void> leaveAdhanWindow() async {
    await _call<void>('leaveAdhanWindow');
  }

  /// Whether a home-screen widget tap asked to open the prayer section.
  static Future<bool> consumeOpenPrayerRequest() async =>
      await _call<bool>('consumeOpenPrayerRequest') ?? false;

  /// Asks the launcher to pin one of Khatwa's widgets (family/size are the
  /// gallery's own keys, e.g. circular/medium). The appearance config travels
  /// with the request so the new instance consumes it only for itself.
  static Future<bool> requestPinWidget(
    String family,
    String size, {
    String? configJson,
  }) async =>
      await _call<bool>('requestPinWidget', <String, Object>{
        'family': family,
        'size': size,
        'config': configJson ?? '',
      }) ??
      false;

  /// Every placed Khatwa widget with its family, size and per-instance config
  /// JSON (or null when it still uses the gallery default).
  static Future<List<Map<String, Object?>>> widgetInstances() async {
    final raw = await _call<List<dynamic>>('widgetInstances');
    if (raw == null) return const <Map<String, Object?>>[];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, Object?>.from)
        .toList(growable: false);
  }

  /// Persists appearance for one placed widget id and redraws only it.
  static Future<bool> setWidgetConfig(int widgetId, String configJson) async =>
      await _call<bool>('setWidgetConfig', <String, Object>{
        'widgetId': widgetId,
        'config': configJson,
      }) ??
      false;

  static Future<bool> isPinWidgetSupported() async =>
      await _call<bool>('isPinWidgetSupported') ?? false;

  /// Redraws every placed Khatwa widget from the snapshot Dart just wrote to
  /// SharedPreferences.
  static Future<void> updateWidgets() async {
    await _call<void>('updateWidgets');
  }

  /// Makes sure the media playback notification can be posted on Android 13+
  /// (the first-run prompt usually did; this is the fail-soft second chance).
  static Future<void> ensureNotificationPermission() async {
    await MediaNotificationPermission.ensure();
  }

  /// Emits whenever Android reports a timezone or clock change. The receiver
  /// also enqueues the background refresh, so this stream is only the fast
  /// path while the app is alive.
  static Stream<void> get timeZoneChanges {
    // A plain unit test has no Flutter binding; an EventChannel would throw
    // exactly there. The background WorkManager task still covers a real app.
    if (BindingBase.debugBindingType() == null) {
      return const Stream<void>.empty();
    }
    try {
      return _timeZoneChannel
          .receiveBroadcastStream()
          .map<void>((_) {})
          .handleError((Object _) {});
    } on Object {
      return const Stream<void>.empty();
    }
  }

  static const EventChannel _timeZoneChannel = EventChannel(
    'khatwa/prayer_timezone',
  );
}
