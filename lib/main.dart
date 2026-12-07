import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/bootstrap/app_bootstrap.dart';
import 'package:khatwa/core/bootstrap/startup_crash_screen.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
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

      // The root scope is created up front (Riverpod requires one at the
      // root); the preferences override reads the holder lazily once startup
      // fills it.
      final holder = BootstrapHolder();
      runApp(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWith((_) {
              final preferences = holder.preferences;
              if (preferences == null) {
                throw StateError('Preferences read before startup finished.');
              }
              return preferences;
            }),
          ],
          child: AppBootstrap(holder: holder),
        ),
      );
    },
    (error, stack) {
      debugPrint('Uncaught error: $error\n$stack');
    },
  );
}
