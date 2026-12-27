import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/repositories/app_admin_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/ui/screens/app_admin/admin_sections.dart';
import 'package:khatwa/ui/screens/app_admin/admin_widgets.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAdminRepository extends AppAdminRepository {
  _FakeAdminRepository(this.rows);

  final List<AdminUserRow> rows;
  final List<(String, String)> badgeWrites = <(String, String)>[];

  @override
  Future<void> setVerificationBadge(String userId, String badge) async {
    badgeWrites.add((userId, badge));
  }

  @override
  Future<List<AdminUserRow>> fetchUsers({
    String? search,
    int limit = 20,
    int offset = 0,
  }) async {
    final q = (search ?? '').trim().toLowerCase();
    final filtered = q.isEmpty
        ? rows
        : rows
              .where(
                (r) =>
                    r.displayName.toLowerCase().contains(q) ||
                    (r.email ?? '').toLowerCase().contains(q),
              )
              .toList();
    return filtered.skip(offset).take(limit).toList();
  }
}

AdminUserRow _user({
  required String id,
  required String name,
  required String email,
}) => AdminUserRow(
  id: id,
  displayName: name,
  email: email,
  isAppAdmin: false,
  isBanned: false,
  groupsCount: 2,
  pagesRead: 40,
  createdAt: DateTime.utc(2026, 12, 25),
);

void main() {
  testWidgets('user rows are compact, expand on tap, and only one stays open', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _FakeAdminRepository(<AdminUserRow>[
      _user(id: 'u1', name: 'سارة', email: 'sara@example.com'),
      _user(
        id: 'u2',
        name: 'Farah Mohammed Alabdullah',
        email: 'farah.long.address@example.com',
      ),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appAdminRepositoryProvider.overrideWithValue(repository),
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
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.4)),
              child: child!,
            ),
            home: const Scaffold(body: AdminUsersSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AdminUsersSection)),
    );

    expect(find.text('سارة'), findsOneWidget);
    expect(find.text('sara@example.com'), findsOneWidget);
    expect(find.text(l10n.adminDashGroupsCount(2)), findsWidgets);
    expect(find.text(l10n.adminDashPagesCount(40)), findsWidgets);
    expect(find.byType(AdminCardAction), findsNothing);
    expect(find.text(l10n.adminDashViewProfile), findsNothing);

    await tester.tap(find.text('سارة'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminCardAction), findsNWidgets(4));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('u1')),
        matching: find.text(l10n.adminDashViewProfile),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Farah Mohammed Alabdullah'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminCardAction), findsNWidgets(4));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('u1')),
        matching: find.text(l10n.adminDashViewProfile),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('u2')),
        matching: find.text(l10n.adminDashViewProfile),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Farah Mohammed Alabdullah'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminCardAction), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin can assign and clear gray and blue verification badges', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _FakeAdminRepository(<AdminUserRow>[
      _user(id: 'u1', name: 'سارة', email: 'sara@example.com'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appAdminRepositoryProvider.overrideWithValue(repository),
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
            home: const Scaffold(body: AdminUsersSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('سارة'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('badge_gray_u1')), findsOneWidget);
    expect(find.byKey(const ValueKey('badge_blue_u1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('badge_gray_u1')));
    await tester.pumpAndSettle();
    expect(repository.badgeWrites, <(String, String)>[('u1', 'gray')]);

    await tester.tap(find.byKey(const ValueKey('badge_gray_u1')));
    await tester.pumpAndSettle();
    expect(repository.badgeWrites.last, ('u1', 'none'));

    await tester.tap(find.byKey(const ValueKey('badge_blue_u1')));
    await tester.pumpAndSettle();
    expect(repository.badgeWrites.last, ('u1', 'blue'));
    expect(tester.takeException(), isNull);
  });
}
