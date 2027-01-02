import 'package:flutter/foundation.dart';
import 'package:flutter_patcher/flutter_patcher.dart';

/// One-time OTA setup, called from `main()` before `runApp`.
///
/// `flutter_patcher init` installs the crash-protection hooks that decide
/// whether a patch that fails to start is turned off, so it must run before the
/// first frame. Everything here is best-effort: on a plain (non-host) build,
/// another platform, or any plugin error, the app simply has no OTA and starts
/// normally — patching is an enhancement, never a startup dependency.
class PatchBootstrap {
  PatchBootstrap._();

  /// Consecutive failed starts tolerated before the native engine turns a
  /// patch off and blacklists it.
  ///
  /// `flutter_patcher` defaults to 1 (fail-fast), so one transient failed start
  /// — Android reclaiming/killing the process before the first frame on older
  /// Android versions, a single startup error, or a missing patch file — used
  /// to permanently blacklist a healthy patch. Three lets a healthy patch retry
  /// and lets the recovery path repair the same sequence, while a genuinely
  /// broken patch still trips the breaker quickly.
  static const int maxCrashCount = 3;

  /// How long after the first frame an uncaught Dart error still counts as a
  /// failed start. Kept short so a later, unrelated runtime error never rolls
  /// back a working patch.
  static const Duration verifyAfter = Duration(seconds: 5);

  /// Arms crash protection.
  static Future<void> initialize() async {
    try {
      // flutter_patcher's default verifyAfter is already 5 seconds; keep
      // [verifyAfter] documented above and pass only the raised crash limit.
      await FlutterPatcher.init(maxCrashCount: maxCrashCount)
          .timeout(const Duration(seconds: 5));
    } on Object catch (error) {
      // OTA is optional; a failure here must never delay or block launch.
      debugPrint('flutter_patcher init skipped: $error');
    }
  }
}
