import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/offline_today_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('offline Today card shows the saved wird and three shortcuts', (
    tester,
  ) async {
    var mushaf = 0;
    var adhkar = 0;
    var prayer = 0;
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
        home: Scaffold(
          body: OfflineTodayCard(
            fromPage: 20,
            toPage: 24,
            groupName: 'مجموعة الأمل',
            pendingCount: 2,
            onMushaf: () => mushaf++,
            onAdhkar: () => adhkar++,
            onPrayer: () => prayer++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offline-today-card')), findsOneWidget);
    expect(find.text('لا يوجد اتصال بالإنترنت'), findsOneWidget);
    expect(find.text('وردك اليوم: من الصفحة 20 إلى الصفحة 24'), findsOneWidget);
    expect(
      find.text(
        'توجد تغييرات محفوظة على جهازك، وستُزامن تلقائياً عند عودة الاتصال.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('offline-open-mushaf')));
    await tester.tap(find.byKey(const ValueKey('offline-open-adhkar')));
    await tester.tap(find.byKey(const ValueKey('offline-open-prayer')));
    expect(mushaf, 1);
    expect(adhkar, 1);
    expect(prayer, 1);
  });
}
