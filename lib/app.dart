import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/router/app_router.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/updates/presentation/update_gate.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/theme_mode_controller.dart';
import 'package:khatwa/ui/widgets/device_registrar.dart';
import 'package:khatwa/ui/widgets/push_notifications.dart';
import 'package:material_ui/material_ui.dart';

/// Root widget: theme, localization and routing only — no business logic.
class KhatwaApp extends ConsumerWidget {
  /// Creates the root widget.
  const KhatwaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Seed the design shell's shared theme notifier once from the
    // persisted preference; the Settings day/night switch then drives
    // the app theme through it. Persisting a new choice back to
    // SharedPreferences is a wiring-stage TODO.
    final savedMode = ref.watch(themeModeControllerProvider);
    if (!_themeSeeded) {
      khatwaThemeNotifier.value = savedMode == ThemeMode.system
          ? (MediaQuery.platformBrightnessOf(context) == Brightness.dark
                ? ThemeMode.dark
                : ThemeMode.light)
          : savedMode;
      _themeSeeded = true;
    }
    return ScreenUtilInit(
      // The mushaf pages were tuned on a ~392.73 x 800.73 phone; every screen
      // scales from that, so a page looks the same on any Android screen.
      designSize: const Size(392.73, 800.73),
      splitScreenMode: true,
      builder: (context, _) => ValueListenableBuilder<ThemeMode>(
        valueListenable: khatwaThemeNotifier,
        builder: (context, mode, _) => MaterialApp.router(
          onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          // The Profile's day/night switch; `system` until the user chooses.
          themeMode: mode,
          // Arabic is the launch language; the structure is ready for English
          // later (PRD §1). Do not hardcode user-facing strings in widgets.
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: appRouter,
          // Device registration and notifications sit above the router so they
          // work on every screen (PRD §12).
          builder: (context, child) => DeviceRegistrar(
            child: PushNotifications(
              child: UpdateGate(child: child ?? const SizedBox.shrink()),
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
