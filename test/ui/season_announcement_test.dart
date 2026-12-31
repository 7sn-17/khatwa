import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/ui/widgets/announcement_popup.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('season popup shows month first, week below and view ranking', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(392.73, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? result;
    const announcement = PopupAnnouncement(
      id: 1,
      type: 'season_announcement',
      title: 'أوائل الشهر والأسبوع',
      body: '',
      data: <String, Object?>{
        'periods': <Object?>[
          <String, Object?>{
            'kind': 'month',
            'period': 'monthly',
            'start_day': '2026-12-01',
            'end_day': '2026-12-31',
            'top': <Object?>[
              <String, Object?>{
                'user_id': 'u1',
                'display_name': 'قارئ أول',
                'points': 320,
                'place': 1,
              },
              <String, Object?>{
                'user_id': 'me',
                'display_name': 'أنا',
                'points': 200,
                'place': 2,
              },
            ],
          },
          <String, Object?>{
            'kind': 'week',
            'period': 'weekly',
            'start_day': '2026-12-26',
            'end_day': '2027-01-01',
            'top': <Object?>[
              <String, Object?>{
                'user_id': 'u1',
                'display_name': 'قارئ أول',
                'points': 80,
                'place': 1,
              },
            ],
          },
        ],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountUserProvider.overrideWithValue((
            id: 'me',
            name: 'أنا',
            avatarUrl: null,
            email: null,
          )),
        ],
        child: ScreenUtilInit(
          designSize: const Size(392.73, 800.73),
          splitScreenMode: true,
          builder: (context, _) => MaterialApp(
            theme: AppTheme.light,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<Object>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      result = await showSeasonAnnouncementPopup(
                        context,
                        announcement: announcement,
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).first),
    );
    expect(
      find.text(l10n.seasonAnnouncementTitleBoth('ديسمبر 2026')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.seasonAnnouncementMonthChampion('ديسمبر 2026')),
      findsOneWidget,
    );
    expect(find.text(l10n.seasonAnnouncementWeek), findsOneWidget);
    expect(find.text('26 ديسمبر 2026 – 1 يناير 2027'), findsOneWidget);
    expect(find.text(l10n.seasonAnnouncementPodiumLine), findsNWidgets(2));
    expect(find.textContaining('المنتهي'), findsNothing);
    expect(find.text(l10n.seasonAnnouncementYouTop(2)), findsOneWidget);
    expect(find.text('320'), findsOneWidget);
    expect(find.text(l10n.seasonAnnouncementViewRanking), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(l10n.seasonAnnouncementViewRanking));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
