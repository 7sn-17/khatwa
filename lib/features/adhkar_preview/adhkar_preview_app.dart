import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/adhkar_preview/adhkar_preview_home.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/theme_transition.dart';
import 'package:material_ui/material_ui.dart';

/// The preview's own root widget: the **real** theme, the real bundled fonts,
/// the real localizations and the real day/night cross-fade — and nothing else.
///
/// It deliberately builds no router, no `ProviderScope`, no Supabase/Firebase
/// bootstrap and no update gate: the Adhkar screen needs none of them, and the
/// preview must not be able to reach a backend by accident. Compare
/// `lib/app.dart`, which is the production root — this file is a strict subset
/// of it, with the routing and the cloud wiring removed.
class AdhkarPreviewApp extends StatefulWidget {
  /// Creates the preview's root widget.
  const AdhkarPreviewApp({this.initialMode = ThemeMode.dark, super.key});

  /// The theme the preview opens in. The approved reference is the dark one, so
  /// that is the default; the parameter exists so a test can pump the light
  /// theme directly, without going through the day/night cross-fade.
  final ThemeMode initialMode;

  @override
  State<AdhkarPreviewApp> createState() => _AdhkarPreviewAppState();
}

class _AdhkarPreviewAppState extends State<AdhkarPreviewApp> {
  @override
  void initState() {
    super.initState();
    // The header's control switches from here. This is the app's own shared
    // notifier; its `onChanged` is null here (production assigns it to persist
    // the choice), so nothing is written anywhere.
    khatwaThemeNotifier.value = widget.initialMode;
  }

  @override
  Widget build(BuildContext context) => ScreenUtilInit(
    // The same design size the app uses, so the screen scales exactly as it
    // does in production.
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => ValueListenableBuilder<ThemeMode>(
      valueListenable: khatwaThemeNotifier,
      builder: (context, mode, _) => ThemeTransition(
        mode: mode,
        builder: (repaintKey, mode) => RepaintBoundary(
          key: repaintKey,
          child: MaterialApp(
            onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: mode,
            // No `ThemeData` lerp, exactly as in production: the snapshot
            // cross-fade above owns the whole transition.
            themeAnimationDuration: Duration.zero,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const AdhkarPreviewHome(),
          ),
        ),
      ),
    ),
  );
}
