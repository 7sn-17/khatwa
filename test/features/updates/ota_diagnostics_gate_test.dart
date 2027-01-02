import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:khatwa/features/updates/presentation/ota_diagnostics_gate.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Profile never mounts the OTA diagnostics card', () {
    final profile = File('lib/ui/screens/profile/profile_screen.dart')
        .readAsStringSync();
    expect(profile.contains('OtaDiagnosticsCard'), isFalse);
    expect(profile.contains('otaDiagnostics'), isFalse);
    expect(profile.contains('ota_diagnostics'), isFalse);
  });

  test('About hosts the hidden gesture on the version footer', () {
    final about = File('lib/ui/screens/about/about_screen.dart')
        .readAsStringSync();
    expect(about.contains('OtaDiagnosticsGate'), isTrue);
    expect(about.contains('aboutVersion'), isTrue);
  });

  testWidgets('five long presses open diagnostics; four do not', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          installedVersionProvider.overrideWith(
            (ref) async => AppVersion.tryParse('1.3.5+41')!,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const Scaffold(
            body: Center(
              child: OtaDiagnosticsGate(
                child: Text('1.3.5+41', key: ValueKey<String>('version')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final target = find.byKey(const ValueKey<String>('version'));
    final card = find.byKey(const ValueKey<String>('ota-diagnostics-card'));
    for (var i = 0; i < 4; i++) {
      await tester.longPress(target);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(card, findsNothing);

    // The idle window resets the counter, so a fifth press much later starts
    // a fresh sequence instead of opening diagnostics.
    await tester.pump(const Duration(seconds: 7));
    await tester.longPress(target);
    await tester.pumpAndSettle();
    expect(card, findsNothing);

    for (var i = 0; i < 4; i++) {
      await tester.longPress(target);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    final l10n = AppLocalizations.of(tester.element(card));
    expect(find.text(l10n.otaDiagnosticsTitle), findsOneWidget);
  });
}
