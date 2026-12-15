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
    // One `Directionality` above everything, and the reason is worth writing
    // down: `ThemeTransition` lays the app out inside a `Stack` whose default
    // `alignment` is `AlignmentDirectional.topStart`, and a `Stack` with a
    // directional alignment asserts unless a `Directionality` is above it — and
    // the theme transition sits **above** the `MaterialApp` that would
    // otherwise provide one. A debug build (which is what a preview APK is)
    // therefore throws without this. The production tree has no such wrapper,
    // so `flutter run` hits that assert; it is invisible in the signed release
    // APKs everyone installs, because asserts are off there. That defect is
    // reported with this change rather than patched here — production code is
    // untouched on this branch. Arabic is RTL, and the wrapper only affects
    // widgets above the `MaterialApp`.
    builder: (context, _) => Directionality(
      textDirection: TextDirection.rtl,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: khatwaThemeNotifier,
        builder: (context, mode, _) => ThemeTransition(
          mode: mode,
          builder: (repaintKey, mode) => RepaintBoundary(
            key: repaintKey,
            child: MaterialApp(
              onGenerateTitle: (context) =>
                  AppLocalizations.of(context).appTitle,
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
    ),
  );
}
