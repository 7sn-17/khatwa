import 'package:flutter/services.dart';

/// Reads Android's battery-optimisation exemption for Khatwa.
///
/// The native side lives on the app's shared `khatwa/prayer_device` channel
/// (the same channel the prayer feature uses for its own permission checks).
/// Fail-soft on every other platform and in tests: an unavailable channel
/// answers `false`, which keeps the reminder screen's «توفير الطاقة» note
/// visible rather than hiding it on a guess.
abstract final class BatteryOptimization {
  const BatteryOptimization._();

  static const MethodChannel _channel = MethodChannel('khatwa/prayer_device');

  /// Whether Android currently exempts Khatwa from battery optimisation.
  static Future<bool> isIgnoring() async {
    try {
      return await _channel.invokeMethod<bool>(
            'isIgnoringBatteryOptimizations',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on Object {
      return false;
    }
  }
}
