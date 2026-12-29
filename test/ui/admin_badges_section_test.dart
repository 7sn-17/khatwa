import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/data/repositories/app_admin_repository.dart';
import 'package:khatwa/data/repositories/profile_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/ui/screens/app_admin/admin_badges_section.dart';
import 'package:material_ui/material_ui.dart';

const _initial = VerificationBadgeConfig(
  autoBlueEnabled: true,
  goldName: 'الشارة الذهبية',
  goldDescription: 'وصف ذهبي',
  grayName: 'فريق الإدارة',
  grayDescription: 'وصف رمادي',
  blueName: 'شارة توثيق',
  blueDescription: 'وصف أزرق',
);

class _FakeAdminRepository extends AppAdminRepository {
  _FakeAdminRepository(this.current);

  VerificationBadgeConfig current;
  final List<Map<String, Object?>> updates = <Map<String, Object?>>[];

  @override
  Future<VerificationBadgeConfig?> updateVerificationBadgeConfig({
    String? badge,
    String? name,
    String? description,
    bool? autoBlueEnabled,
  }) async {
    updates.add(<String, Object?>{
      'badge': badge,
      'name': name,
      'description': description,
      'autoBlueEnabled': autoBlueEnabled,
    });
    final next = current.copyWith(
      autoBlueEnabled: autoBlueEnabled,
      goldName: badge == 'gold' ? name : null,
      goldDescription: badge == 'gold' ? description : null,
      grayName: badge == 'gray' ? name : null,
      grayDescription: badge == 'gray' ? description : null,
      blueName: badge == 'blue' ? name : null,
      blueDescription: badge == 'blue' ? description : null,
    );
    current = next;
    return next;
  }
}

class _FakeProfileRepository extends ProfileRepository {
  _FakeProfileRepository(this.admin);

  final _FakeAdminRepository admin;

  @override
  Future<Map<String, List<VerificationBadgeTier>>>
  fetchVerificationBadges() async =>
      const <String, List<VerificationBadgeTier>>{};

  @override
  Future<VerificationBadgeConfig?> fetchVerificationBadgeConfig() async =>
      admin.current;
}

void main() {
  Future<void> pumpSection(
    WidgetTester tester,
    _FakeAdminRepository admin,
  ) async {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appAdminRepositoryProvider.overrideWithValue(admin),
          profileRepositoryProvider.overrideWithValue(
            _FakeProfileRepository(admin),
          ),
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
            home: const Scaffold(body: AdminBadgesSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('badge section edits a tier name and description', (
    tester,
  ) async {
    final admin = _FakeAdminRepository(_initial);
    await pumpSection(tester, admin);
    expect(find.text('الشارة الذهبية'), findsOneWidget);
    expect(find.text('وصف ذهبي'), findsOneWidget);
    expect(find.byKey(const ValueKey('badge_edit_gold')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('badge_auto_blue_switch')),
      findsOneWidget,
    );

    final edit = find.byKey(const ValueKey('badge_edit_gold'));
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final nameField = find.byKey(const ValueKey('badge_name_field'));
    final descField = find.byKey(const ValueKey('badge_description_field'));
    expect(
      tester.widget<TextField>(nameField).controller!.text,
      'الشارة الذهبية',
    );
    expect(tester.widget<TextField>(descField).controller!.text, 'وصف ذهبي');
    await tester.enterText(nameField, 'المالك الجديد');
    await tester.enterText(descField, 'وصف جديد للمالك');
    await tester.tap(find.byKey(const ValueKey('badge_save_button')));
    await tester.pumpAndSettle();

    expect(admin.updates, hasLength(1));
    expect(admin.updates.single['badge'], 'gold');
    expect(admin.updates.single['name'], 'المالك الجديد');
    expect(admin.updates.single['description'], 'وصف جديد للمالك');
    expect(find.text('المالك الجديد'), findsOneWidget);
    expect(find.text('وصف جديد للمالك'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('badge section toggles automatic blue for the leader', (
    tester,
  ) async {
    final admin = _FakeAdminRepository(_initial);
    await pumpSection(tester, admin);
    final switchFinder = find.byKey(const ValueKey('badge_auto_blue_switch'));
    expect(tester.widget<Switch>(switchFinder).value, isTrue);
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(admin.updates, hasLength(1));
    expect(admin.updates.single['autoBlueEnabled'], isFalse);
    expect(tester.widget<Switch>(switchFinder).value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('badge copy keeps the sheet open on an empty name', (
    tester,
  ) async {
    final admin = _FakeAdminRepository(_initial);
    await pumpSection(tester, admin);
    final edit = find.byKey(const ValueKey('badge_edit_blue'));
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final nameField = find.byKey(const ValueKey('badge_name_field'));
    await tester.enterText(nameField, '   ');
    await tester.tap(find.byKey(const ValueKey('badge_save_button')));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminBadgesSection)),
    );
    expect(find.text(l10n.adminBadgesNameRequired), findsOneWidget);
    expect(admin.updates, isEmpty);
    expect(nameField, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('badge description can be cleared and shows no description', (
    tester,
  ) async {
    final admin = _FakeAdminRepository(_initial);
    await pumpSection(tester, admin);
    final edit = find.byKey(const ValueKey('badge_edit_gold'));
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final descField = find.byKey(const ValueKey('badge_description_field'));
    await tester.enterText(descField, '   ');
    await tester.tap(find.byKey(const ValueKey('badge_save_button')));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminBadgesSection)),
    );
    expect(admin.updates, hasLength(1));
    expect(admin.updates.single['description'], '');
    expect(find.text(l10n.adminBadgesNoDescription), findsOneWidget);
    expect(find.text(l10n.adminBadgesDescriptionRequired), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
