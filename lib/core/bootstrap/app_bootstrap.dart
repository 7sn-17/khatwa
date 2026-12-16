import 'dart:async';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:khatwa/app.dart';
import 'package:khatwa/core/bootstrap/retired_page_images.dart';
import 'package:khatwa/core/bootstrap/startup_error_screen.dart';
import 'package:khatwa/core/bootstrap/startup_failure.dart';
import 'package:khatwa/core/config/app_config.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:khatwa/logic/services/firebase_bootstrap.dart';
import 'package:khatwa/ui/screens/splash/launch_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cross-cutting startup state that the root `ProviderScope` reads.
///
/// The `sharedPreferencesProvider` override is installed before startup runs,
/// so it reads [preferences] lazily once this holder has been filled in.
class BootstrapHolder {
  /// The loaded preferences, or null until startup finishes.
  SharedPreferences? preferences;
}

/// Runs the app's startup sequence and never leaves the user on the native
/// splash screen.
///
/// Every step runs with a timeout and its own error handling. A critical
/// failure (`.env`, local storage, Supabase) shows a copyable error screen; a
/// non-critical failure (Firebase, FCM — Phase 1.5) can be skipped so the app
/// still opens.
class AppBootstrap extends StatefulWidget {
  /// Creates an [AppBootstrap] that fills [holder] as it starts up.
  const AppBootstrap({required this.holder, super.key});

  /// Filled with the loaded preferences on a successful start.
  final BootstrapHolder holder;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  static const _prefsTimeout = Duration(seconds: 10);
  static const _serviceTimeout = Duration(seconds: 30);

  /// The shortest time the branded launch screen stays on screen.
  ///
  /// Startup (`.env`, storage, Supabase, Firebase) usually finishes in a
  /// fraction of a second, and [LaunchScreen]'s sequence is 2.5s long, so
  /// handing over as soon as the work finished made it flash past. The
  /// sequence is part of the product, so it gets its time: the startup work
  /// and this floor run together, and the app (or the error screen) swaps in
  /// only once **both** are done.
  static const _minimumLaunch = Duration(milliseconds: 2600);

  List<StartupFailure> _failures = const [];
  bool _running = true;
  bool _proceeded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _failures = const [];
      _proceeded = false;
    });

    // The startup work and the launch screen's own time run together, so a
    // fast start still shows the sequence and a slow one is never delayed
    // beyond it (PRD: the launch screen plays, then the app takes over).
    final (failures, _) = await (
      _startup(),
      Future<void>.delayed(_minimumLaunch),
    ).wait;

    if (!mounted) return;
    setState(() {
      _running = false;
      _failures = failures;
    });
  }

  /// The real startup sequence, reporting what failed.
  ///
  /// Every step runs with a timeout and its own error handling: a critical
  /// failure (`.env`, local storage, Supabase) is reported, a non-critical one
  /// (Firebase, FCM — Phase 1.5) can be skipped so the app still opens.
  Future<List<StartupFailure>> _startup() async {
    final failures = <StartupFailure>[];

    // 1. `.env` (critical): every service below reads its config from it.
    try {
      await dotenv.load();
      AppConfig.initialize();
    } on Object catch (error) {
      failures.add(
        StartupFailure(step: 'env', critical: true, message: '$error'),
      );
    }

    if (failures.isEmpty) {
      // 2. Local storage (critical): the provider scope needs the instance.
      try {
        widget.holder.preferences = await SharedPreferences.getInstance()
            .timeout(_prefsTimeout);
      } on Object catch (error) {
        failures.add(
          StartupFailure(step: 'storage', critical: true, message: '$error'),
        );
      }

      // 3. The retired page images (never critical, never throws): the reader
      // draws the mushaf from the bundled QCF pack now, so the ~120 MB of
      // downloaded PNGs an older build left behind are reclaimed once, here.
      final preferences = widget.holder.preferences;
      if (preferences != null) {
        await discardRetiredPageImages(preferences);
      }

      // 4. Supabase (critical): the only source of truth.
      try {
        await SupabaseService.initialize().timeout(_serviceTimeout);
      } on Object catch (error) {
        failures.add(
          StartupFailure(step: 'supabase', critical: true, message: '$error'),
        );
      }

      // 5. Firebase / FCM (non-critical until Phase 1.5): never block the app
      // on it. Failing here is exactly what used to hang the splash. The
      // notification permission is requested inside, fire-and-forget.
      try {
        await FirebaseBootstrap.initialize().timeout(_serviceTimeout);
      } on Object catch (error) {
        failures.add(
          StartupFailure(step: 'firebase', critical: false, message: '$error'),
        );
      }
    }

    return failures;
  }

  @override
  Widget build(BuildContext context) {
    // Cross-fade between the launch screen and the app (or the error screen)
    // instead of a hard cut, so the handoff never flashes.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: _branch(),
    );
  }

  /// The screen for the current startup state, keyed so the switcher sees a
  /// new child and cross-fades rather than rebuilding in place.
  Widget _branch() {
    // The branded launch screen, matching the app's design, while startup runs.
    if (_running) {
      return const KeyedSubtree(
        key: ValueKey<String>('launch'),
        child: LaunchApp(),
      );
    }

    final preferences = widget.holder.preferences;
    final hasCritical = _failures.any((failure) => failure.critical);

    if (preferences != null &&
        !hasCritical &&
        (_failures.isEmpty || _proceeded)) {
      return const KeyedSubtree(
        key: ValueKey<String>('app'),
        child: KhatwaApp(),
      );
    }

    final canContinue = preferences != null && !hasCritical;
    return KeyedSubtree(
      key: const ValueKey<String>('error'),
      child: StartupErrorScreen(
        failures: _failures,
        onRetry: () => unawaited(_run()),
        onContinue: canContinue
            ? () => setState(() => _proceeded = true)
            : null,
      ),
    );
  }
}
