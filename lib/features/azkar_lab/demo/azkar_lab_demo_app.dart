import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:khatwa/features/azkar_lab/azkar_lab.dart';
import 'package:material_ui/material_ui.dart';

/// The Azkar Lab's own application shell: a theme, Arabic direction and one
/// screen.
///
/// It is deliberately independent of `KhatwaApp`, the router, Supabase and
/// Firebase. The lab is developed from its own entry point
/// (`lib/features/azkar_lab/demo/main.dart`) and never borrows the production
/// app's startup, so nothing here can change the shipped app or be reached from
/// it.
class AzkarLabDemoApp extends StatelessWidget {
  /// Creates the demo shell.
  const AzkarLabDemoApp({super.key});

  /// The seed colour for the lab's own, throwaway Material theme.
  ///
  /// The lab does **not** use the product's design tokens on purpose: the
  /// production design is the owner's, and this UI is scaffolding that will be
  /// replaced once the feature's design is approved.
  static const Color _seedColor = Color(0xFF1F6F54);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مختبر الأذكار',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _seedColor),
      ),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const AzkarLabHomeScreen(),
    );
  }
}
