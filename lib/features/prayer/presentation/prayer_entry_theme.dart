import 'package:material_ui/material_ui.dart';

/// The prayer feature inside the app's own theme.
///
/// It no longer installs a cream/emerald `ThemeData`: every surface is the
/// production `KhatwaTokens` theme, so prayer and the rest of Khatwa read as
/// one app. Only RTL is fixed here, because the feature's screens are Arabic
/// even when opened from a context that is not.
class PrayerTheme extends StatelessWidget {
  const PrayerTheme({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Directionality(textDirection: TextDirection.rtl, child: child);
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
