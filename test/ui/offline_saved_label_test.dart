import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/offline_saved_label.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('offline marker is the centred explanatory label', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<Object>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: OfflineSavedLabel()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offline-saved-label')), findsOneWidget);
    expect(
      find.text('وضع عدم اتصال بالإنترنت (آخر بيانات محفوظة تُعرض الآن)'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.wifi_off), findsNothing);
    final center = tester.widget<Center>(
      find.byKey(const ValueKey('offline-saved-label')),
    );
    expect(center.child, isA<Text>());
  });
}
