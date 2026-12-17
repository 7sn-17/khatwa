/// The reading screen's standalone preview entry point.
///
///     flutter run -t \
///       lib/features/azkar_lab/reading/adhkar_reading_preview_main.dart
///
/// It builds only the lab: the app's real theme, fonts and localizations, the
/// lab home, and the reading screen behind it. It registers no production
/// route, starts no bootstrap, and reaches no backend. The AppBar's moon
/// toggles day and night so both artwork variants and both identities can be
/// judged on the device.
library;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/azkar_lab/azkar_lab.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AzkarReadingPreviewApp());
}

/// The preview's root widget.
class AzkarReadingPreviewApp extends StatefulWidget {
  /// Creates the preview's root widget.
  const AzkarReadingPreviewApp({super.key});

  @override
  State<AzkarReadingPreviewApp> createState() => _AzkarReadingPreviewAppState();
}

class _AzkarReadingPreviewAppState extends State<AzkarReadingPreviewApp> {
  @override
  void initState() {
    super.initState();
    khatwaThemeNotifier.value = ThemeMode.dark;
  }

  void _toggle() {
    khatwaThemeNotifier.value = khatwaThemeNotifier.value == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
  }

  @override
  Widget build(BuildContext context) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => Directionality(
      textDirection: TextDirection.rtl,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: khatwaThemeNotifier,
        builder: (context, mode, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          themeAnimationDuration: Duration.zero,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: AzkarLabHome(onToggleTheme: _toggle),
        ),
      ),
    ),
  );
}
