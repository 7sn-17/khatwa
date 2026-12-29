import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/router/app_router.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/application/prayer_gate.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/updates/presentation/update_gate.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/adhkar_reminder_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/logic/providers/theme_mode_controller.dart';
import 'package:khatwa/ui/widgets/device_registrar.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/push_notifications.dart';
import 'package:khatwa/ui/widgets/return_reminder_gate.dart';
import 'package:khatwa/ui/widgets/theme_transition.dart';
import 'package:material_ui/material_ui.dart';

/// Root widget: theme, localization and routing only — no business logic.
class KhatwaApp extends ConsumerWidget {
  /// Creates the root widget.
  const KhatwaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Seed the design shell's shared theme notifier once from the persisted
    // preference (a `system` preference resolves to the phone's own
    // brightness, so the first frame is already right).
    final savedMode = ref.watch(themeModeControllerProvider);
    if (!_themeSeeded) {
      khatwaThemeNotifier.value = savedMode == ThemeMode.system
          ? (MediaQuery.platformBrightnessOf(context) == Brightness.dark
                ? ThemeMode.dark
                : ThemeMode.light)
          : savedMode;
      _themeSeeded = true;
    }
    // Every writer (the Profile switch, the reader's ⋮ menu) goes through the
    // one notifier the theme is built from; this is what makes the choice
    // survive a restart. Without it the reader changed a preference nobody
    // painted, and the Profile choice was forgotten on the next launch.
    khatwaThemeNotifier.onChanged = (mode) {
      final controller = ref.read(themeModeControllerProvider.notifier);
      if (ref.read(themeModeControllerProvider) != mode) {
        unawaited(controller.set(mode));
      }
    };
    // The device's own wird reminders, rescheduled once per launch as soon as a
    // signed-in account is known (Stage C, 4.6). Watching it here keeps it
    // running for the app's whole life, and it never touches the network: the
    // groups come from the device's own store.
    ref
      ..watch(reminderBootstrapProvider)
      ..watch(adhkarReminderBootstrapProvider)
      // The prayer feature's notification plugin and travel task are prepared
      // once per launch; this schedules nothing until the member opens it.
      ..watch(prayerNotificationsBootstrapProvider);
    return ScreenUtilInit(
      // The mushaf pages were tuned on a ~392.73 x 800.73 phone; every screen
      // scales from that, so a page looks the same on any Android screen.
      designSize: const Size(392.73, 800.73),
      splitScreenMode: true,
      builder: (context, _) => ValueListenableBuilder<ThemeMode>(
        valueListenable: khatwaThemeNotifier,
        builder: (context, mode, _) => ThemeTransition(
          mode: mode,
          // Freeze the outgoing theme to an image, swap the app to the new
          // theme in the very same frame, then fade the frozen image away.
          // That whole-app cross-fade replaces Flutter's `ThemeData` lerp,
          // under which hardcoded colours snapped at the halfway point.
          builder: (repaintKey, mode) => RepaintBoundary(
            key: repaintKey,
            child: MaterialApp.router(
              onGenerateTitle: (context) =>
                  AppLocalizations.of(context).appTitle,
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              // The Profile's day/night switch; `system` until the user picks.
              themeMode: mode,
              // No `ThemeData` lerp: the snapshot cross-fade above owns the
              // whole transition, so nothing can snap mid-fade.
              themeAnimationDuration: Duration.zero,
              // Arabic is the launch language; the structure is ready for
              // English later (PRD §1). Do not hardcode user-facing strings in
              // widgets.
              locale: const Locale('ar'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              routerConfig: ref.watch(appRouterProvider),
              // Device registration and notifications sit above the router so
              // they work on every screen (PRD §12).
              // The system bars read the same colours as the app: a
              // transparent status bar over the background, and a navigation
              // bar that matches the bottom bar's surface (with matching icon
              // contrast) so the gesture strip looks integrated on every
              // Android version — not just where the app draws behind it
              // under edge-to-edge.
              builder: (context, child) {
                final dark =
                    mode == ThemeMode.dark ||
                    (mode == ThemeMode.system &&
                        MediaQuery.platformBrightnessOf(context) ==
                            Brightness.dark);
                final barSurface = dark
                    ? KhatwaBottomNav.darkSurface
                    : KhatwaBottomNav.lightSurface;
                return AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness: dark
                        ? Brightness.light
                        : Brightness.dark,
                    systemNavigationBarColor: barSurface,
                    // No line between the app's bottom bar and the phone's
                    // navigation/gesture strip: Android's divider is made
                    // fully transparent and its automatic contrast scrim is
                    // switched off, so the system strip is exactly the bar's
                    // own colour and the two read as one surface.
                    systemNavigationBarDividerColor: Colors.transparent,
                    systemNavigationBarContrastEnforced: false,
                    systemNavigationBarIconBrightness: dark
                        ? Brightness.light
                        : Brightness.dark,
                  ),
                  child: PrayerAdhanGate(
                    navigatorKey: rootNavigatorKey,
                    child: DeviceRegistrar(
                      child: PushNotifications(
                        child: ReturnReminderGate(
                          child: UpdateGate(
                            child: child ?? const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether [khatwaThemeNotifier] has been seeded from the persisted
/// theme preference yet (once per app launch).
bool _themeSeeded = false;
