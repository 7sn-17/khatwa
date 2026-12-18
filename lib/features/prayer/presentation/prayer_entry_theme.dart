import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The prayer feature inside the app's theme.
///
/// The package's approved palette is applied on top of the **app's** theme (not
/// a fresh one), so the bundled IBM Plex Sans Arabic and the design-token theme
/// extension stay available to the shared Khatwa widgets this feature uses
/// (dialogs, buttons) while the prayer screen keeps its cream/emerald design.
class PrayerTheme extends StatelessWidget {
  const PrayerTheme({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = Theme.of(context);
    final palette = app.brightness == Brightness.dark
        ? prayerDarkTheme()
        : prayerLightTheme();
    final data = app.copyWith(
      colorScheme: palette.colorScheme,
      scaffoldBackgroundColor: palette.scaffoldBackgroundColor,
      cardColor: palette.cardColor,
      canvasColor: palette.scaffoldBackgroundColor,
      appBarTheme: app.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: palette.appBarTheme.foregroundColor,
      ),
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Theme(data: data, child: child),
    );
  }
}

/// A quiet, themed wait screen for the feature's own loads.
class PrayerLoadingScreen extends StatelessWidget {
  const PrayerLoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PrayerTheme(
      child: Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}
