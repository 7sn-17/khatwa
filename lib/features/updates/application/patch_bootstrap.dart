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

  /// Arms crash protection.
  ///
  /// `maxCrashCount: 1` turns a patch off after a single failed start, so a
  /// broken patch costs the user one bad launch at most; a Dart error thrown
  /// once the patch's code has run turns it off immediately whatever this
  /// value is. A successful start resets the counter.
  static Future<void> initialize() async {
    try {
      await FlutterPatcher.init(
        maxCrashCount: 1,
        verifyAfter: const Duration(seconds: 8),
      ).timeout(const Duration(seconds: 5));
    } on Object catch (error) {
      // OTA is optional; a failure here must never delay or block launch.
      debugPrint('flutter_patcher init skipped: $error');
    }
  }
}
