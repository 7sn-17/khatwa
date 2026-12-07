import 'package:khatwa/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Last-resort screen shown when the widget tree itself fails to build.
///
/// It deliberately avoids localization and every service so it can render even
/// when initialization is broken; the text is bilingual on purpose.
class StartupCrashScreen extends StatelessWidget {
  /// Creates a [StartupCrashScreen] for [message].
  const StartupCrashScreen({required this.message, super.key});

  /// The exception text to display.
  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.error_outline, size: 40),
                const SizedBox(height: 16),
                const Text(
                  'تعذّر تشغيل التطبيق / Khatwa stopped unexpectedly',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                SelectableText(message),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
