import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/badge_info_dialog.dart';
import 'package:khatwa/ui/widgets/design/badge_stats_grid.dart';
import 'package:khatwa/ui/widgets/design/badges.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget child) => ScreenUtilInit(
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
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  testWidgets('badge dialog explains meaning, how to get it and progress', (
    tester,
  ) async {
    final badge = KhatwaBadges.byId('first_khatmah');
    const progress = BadgeProgressData(
      badgeId: 'first_khatmah',
      earned: false,
      count: 0,
      current: false,
      progress: 0,
      target: 1,
    );
    await tester.pumpWidget(
      app(BadgeInfoDialog(badge: badge, progress: progress)),
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(BadgeInfoDialog)),
    );
    expect(
      find.byKey(const ValueKey('badge_info_first_khatmah')),
      findsOneWidget,
    );
    expect(find.text(badge.name), findsWidgets);
    expect(find.text(badge.description), findsWidgets);
    expect(find.text(badge.howTo), findsOneWidget);
    expect(find.text(l10n.badgeInfoMeaning), findsOneWidget);
    expect(find.text(l10n.badgeInfoHowTo), findsOneWidget);
    expect(find.text(l10n.badgeInfoRemaining(1)), findsOneWidget);
    expect(find.byIcon(LucideIcons.award), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping any badge card in the statistics grid opens its info', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(392.73, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stats = <BadgeProgressData>[
      for (final badge in KhatwaBadges.all)
        BadgeProgressData(
          badgeId: badge.id,
          earned: badge.id == 'first_khatmah',
          count: badge.id == 'first_khatmah' ? 1 : 0,
          current: false,
          progress: badge.id == 'first_khatmah' ? 1 : 0,
          target: badge.id == 'first_khatmah' ? 1 : null,
        ),
    ];
    await tester.pumpWidget(app(BadgeStatsGroups(stats: stats)));
    await tester.tap(find.text('الختمة الأولى'));
    await tester.pumpAndSettle();
    expect(find.byType(BadgeInfoDialog), findsOneWidget);
    expect(find.text(KhatwaBadges.byId('first_khatmah').howTo), findsOneWidget);
  });
}
