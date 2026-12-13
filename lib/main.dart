import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/bootstrap/app_bootstrap.dart';
import 'package:khatwa/core/bootstrap/startup_crash_screen.dart';
import 'package:khatwa/core/storage/display_fix_marker.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/application/mushaf_storage.dart';
import 'package:khatwa/features/updates/application/patch_bootstrap.dart';
import 'package:material_ui/material_ui.dart';

/// Application entry point.
///
/// Startup work happens inside [AppBootstrap] so a failure shows an on-screen
/// error instead of hanging on the native splash screen — users install signed
/// APKs and have no `adb logcat` to read.
void main() {
  unawaited(
    runZonedGuarded(
      () async {
        WidgetsFlutterBinding.ensureInitialized();

        // Arm OTA crash protection before the first frame. Best-effort: a
        // failure here never delays or blocks launch (see PatchBootstrap).
        await PatchBootstrap.initialize();

        FlutterError.onError = (details) {
          FlutterError.presentError(details);
          debugPrint('FlutterError: ${details.exceptionAsString()}');
        };

        // A failed build must show the message, not a grey or frozen frame.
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
              // The page folder, for the same reason: the reader asks for a
              // cached page synchronously, so a page already on the phone is
              // on screen in the very first frame.
              mushafPagesDirectoryProvider.overrideWith((_) {
                final directory = holder.mushafPages;
                if (directory == null) {
                  throw StateError(
                    'Mushaf storage read before startup finished.',
                  );
                }
                return directory;
              }),
              // The «إصلاح التشوهات البصرية» marker, for the same reason: the
              // switch reads a file, and reading it at the first frame is what
              // keeps it from flickering from off to on.
              displayFixMarkerProvider.overrideWith((_) {
                final marker = holder.displayFix;
                if (marker == null) {
                  throw StateError(
                    'Display-fix marker read before startup finished.',
                  );
                }
                return marker;
              }),
            ],
            child: AppBootstrap(holder: holder),
          ),
        );
      },
      (error, stack) {
        debugPrint('Uncaught error: $error\n$stack');
      },
    ),
  );
}
