import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/adhkar_preview/adhkar_content.dart';
import 'package:khatwa/adhkar_preview/adhkar_preview_host.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/theme_transition.dart';
import 'package:material_ui/material_ui.dart';

/// The standalone preview app: the real app theme, fonts and localizations —
/// and nothing else. No router, no Supabase/Firebase, no update gate.
class AdhkarPreviewApp extends StatefulWidget {
  /// Creates the preview app.
  const AdhkarPreviewApp({this.initialMode = ThemeMode.light, super.key});

  /// The theme the preview opens in.
  final ThemeMode initialMode;

  @override
  State<AdhkarPreviewApp> createState() => _AdhkarPreviewAppState();
}

class _AdhkarPreviewAppState extends State<AdhkarPreviewApp> {
  late final Future<AdhkarContent> _content = AdhkarContent.load();

  @override
  void initState() {
    super.initState();
    khatwaThemeNotifier.value = widget.initialMode;
  }

  @override
  Widget build(BuildContext context) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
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
              themeAnimationDuration: Duration.zero,
              locale: const Locale('ar'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: _ContentGate(content: _content),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Waits for the bundled content, then shows the host; an error is a sentence,
/// not an empty screen.
class _ContentGate extends StatelessWidget {
  const _ContentGate({required this.content});

  final Future<AdhkarContent> content;

  @override
  Widget build(BuildContext context) => FutureBuilder<AdhkarContent>(
    future: content,
    builder: (context, snap) {
      final data = snap.data;
      if (data != null) return AdhkarPreviewHost(content: data);
      if (snap.hasError) {
        return Center(
          child: Text(
            'تعذّر تحميل محتوى الأذكار',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    },
  );
}
