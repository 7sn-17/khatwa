import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/data/repositories/profile_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class _FakeProfileRepository extends ProfileRepository {
  _FakeProfileRepository(this.badges, {this.config});

  final Map<String, List<VerificationBadgeTier>> badges;
  final VerificationBadgeConfig? config;

  @override
  Future<Map<String, List<VerificationBadgeTier>>>
  fetchVerificationBadges() async => badges;

  @override
  Future<VerificationBadgeConfig?> fetchVerificationBadgeConfig() async =>
      config;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ownerId = 'owner-id';
  const grayId = 'gray-id';
  const blueId = 'blue-id';
  const otherId = 'other-id';

  Widget app(Widget child, {bool dark = false, double scale = 1}) =>
      ScreenUtilInit(
        designSize: const Size(392.73, 800.73),
        splitScreenMode: true,
        builder: (context, _) => MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
          home: Scaffold(body: Center(child: child)),
        ),
      );

  Future<void> pumpBadge(
    WidgetTester tester,
    Widget child, {
    bool dark = false,
    double scale = 1,
    Map<String, List<VerificationBadgeTier>>? badges,
    VerificationBadgeConfig? config,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(
            _FakeProfileRepository(
              badges ??
                  <String, List<VerificationBadgeTier>>{
                    ownerId: const <VerificationBadgeTier>[
                      VerificationBadgeTier.gold,
                    ],
                    grayId: const <VerificationBadgeTier>[
                      VerificationBadgeTier.gray,
                    ],
                    blueId: const <VerificationBadgeTier>[
                      VerificationBadgeTier.blue,
                    ],
                  },
              config: config,
            ),
          ),
        ],
        child: app(child, dark: dark, scale: scale),
      ),
    );
  }

  test('the three badge files are the approved SVGs, gold without path6', () {
    final gold = File(
      'assets/verification_badges/Twitter_Verified_Badge_Gold.svg',
    ).readAsStringSync();
    final gray = File(
      'assets/verification_badges/Twitter_Verified_Badge_Gray.svg',
    ).readAsStringSync();
    final blue = File('assets/verification_badges/Twitter_Verified_Badge.svg')
        .readAsStringSync();
    expect(gold, isNot(contains('path6')));
    expect(gold, isNot(contains('#D18800')));
    expect(gold, isNot(contains('linearGradient')));
    expect(gold, isNot(contains('url(')));
    expect(gold, contains('fill="#D9A514"'));
    expect(gold, contains('fill-rule="evenodd"'));
    expect(gray, contains('#829AAB'));
    expect(blue, contains('#1d9bf0'));
    expect(
      verificationBadgeAsset(VerificationBadgeTier.gold),
      'assets/verification_badges/Twitter_Verified_Badge_Gold.svg',
    );
    expect(
      verificationBadgeAsset(VerificationBadgeTier.gray),
      'assets/verification_badges/Twitter_Verified_Badge_Gray.svg',
    );
    expect(
      verificationBadgeAsset(VerificationBadgeTier.blue),
      'assets/verification_badges/Twitter_Verified_Badge.svg',
    );
  });

  testWidgets('each server tier renders its own badge and unknown hides', (
    tester,
  ) async {
    await pumpBadge(
      tester,
      const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('المالك'),
          VerificationBadge(userId: ownerId),
          Text('مشرف'),
          VerificationBadge(userId: grayId),
          Text('موثوق'),
          VerificationBadge(userId: blueId),
          Text('عضو'),
          VerificationBadge(userId: otherId),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(VerificationBadgeButton), findsNWidgets(3));
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is VerificationBadgeButton &&
            w.tier == VerificationBadgeTier.gold,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is VerificationBadgeButton &&
            w.tier == VerificationBadgeTier.gray,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is VerificationBadgeButton &&
            w.tier == VerificationBadgeTier.blue,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping each badge explains its meaning briefly', (
    tester,
  ) async {
    for (final tier in VerificationBadgeTier.values) {
      await pumpBadge(tester, VerificationBadgeButton(tier: tier));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(VerificationBadgeGlyph));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(VerificationBadgeButton)),
      );
      final title = switch (tier) {
        VerificationBadgeTier.gold => l10n.verifiedOwnerTitle,
        VerificationBadgeTier.gray => l10n.verifiedGrayTitle,
        VerificationBadgeTier.blue => l10n.verifiedBlueTitle,
      };
      final detail = switch (tier) {
        VerificationBadgeTier.gold => l10n.verifiedGoldDetail,
        VerificationBadgeTier.gray => l10n.verifiedGrayDetail,
        VerificationBadgeTier.blue => l10n.verifiedBlueDetail,
      };
      expect(find.text(title), findsOneWidget);
      expect(find.text(detail), findsOneWidget);
      expect(find.text(l10n.close), findsNothing);
      expect(find.byIcon(LucideIcons.x), findsOneWidget);
      await tester.tap(find.byIcon(LucideIcons.x));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('long names, RTL, light/dark and large fonts stay aligned', (
    tester,
  ) async {
    for (final dark in <bool>[false, true]) {
      await pumpBadge(
        tester,
        const SizedBox(
          width: 280,
          child: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  'عبد الرحمن محمد عبد الله الطويل جداً',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              VerificationBadge(userId: grayId, size: 17),
            ],
          ),
        ),
        dark: dark,
        scale: 2,
      );
      await tester.pumpAndSettle();
      expect(find.byType(VerificationBadgeButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('no provider scope hides the badge fail-soft', (tester) async {
    await tester.pumpWidget(app(const VerificationBadge(userId: ownerId)));
    await tester.pumpAndSettle();
    expect(find.byType(VerificationBadgeButton), findsNothing);
  });

  testWidgets('a member can show more than one badge side by side', (
    tester,
  ) async {
    await pumpBadge(
      tester,
      const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          VerificationBadge(userId: ownerId),
          VerificationBadge(userId: grayId),
        ],
      ),
      badges: <String, List<VerificationBadgeTier>>{
        ownerId: const <VerificationBadgeTier>[
          VerificationBadgeTier.gold,
          VerificationBadgeTier.blue,
        ],
        grayId: const <VerificationBadgeTier>[
          VerificationBadgeTier.gray,
          VerificationBadgeTier.blue,
        ],
      },
    );
    await tester.pumpAndSettle();
    expect(find.byType(VerificationBadgeButton), findsNWidgets(4));
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is VerificationBadgeButton &&
            w.tier == VerificationBadgeTier.gold,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is VerificationBadgeButton &&
            w.tier == VerificationBadgeTier.gray,
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is VerificationBadgeButton &&
            w.tier == VerificationBadgeTier.blue,
      ),
      findsNWidgets(2),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the explanation sheet shows the live server copy', (
    tester,
  ) async {
    const config = VerificationBadgeConfig(
      autoBlueEnabled: true,
      goldName: 'اسم ذهبي مخصص',
      goldDescription: 'وصف ذهبي مخصص',
      grayName: 'فريق الإدارة',
      grayDescription: 'وصف رمادي',
      blueName: 'شارة توثيق',
      blueDescription: 'وصف زرقاء',
    );
    await pumpBadge(
      tester,
      const VerificationBadgeButton(tier: VerificationBadgeTier.gold),
      config: config,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(VerificationBadgeGlyph));
    await tester.pumpAndSettle();
    expect(find.text('اسم ذهبي مخصص'), findsOneWidget);
    expect(find.text('وصف ذهبي مخصص'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty custom description hides the explanation', (tester) async {
    const config = VerificationBadgeConfig(
      autoBlueEnabled: true,
      goldName: 'اسم ذهبي مخصص',
      goldDescription: '',
      grayName: 'فريق الإدارة',
      grayDescription: 'وصف رمادي',
      blueName: 'شارة توثيق',
      blueDescription: 'وصف زرقاء',
    );
    await pumpBadge(
      tester,
      const VerificationBadgeButton(tier: VerificationBadgeTier.gold),
      config: config,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(VerificationBadgeGlyph));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    expect(find.text('اسم ذهبي مخصص'), findsOneWidget);
    expect(find.text(l10n.verifiedGoldDetail), findsNothing);
    expect(find.text('وصف ذهبي مخصص'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
