import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:khatwa/core/bootstrap/app_bootstrap.dart';
import 'package:khatwa/core/bootstrap/startup_crash_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Application entry point.
///
/// Startup work happens inside [AppBootstrap] so a failure shows an on-screen
/// error instead of hanging on the native splash screen — users install signed
/// APKs and have no `adb logcat` to read.
void main() {
  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        debugPrint('FlutterError: ${details.exceptionAsString()}');
      };

      // A failed build must show the message, not a grey box or a frozen frame.
      ErrorWidget.builder = (details) =>
          StartupCrashScreen(message: details.exceptionAsString());

      runApp(const AppBootstrap());
    },
    (error, stack) {
      debugPrint('Uncaught error: $error\n$stack');
    },
  );
}
