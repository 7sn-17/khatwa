import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/data/repositories/app_admin_repository.dart';
import 'package:khatwa/data/repositories/member_profile_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/ui/screens/app_admin/admin_sections.dart';
import 'package:khatwa/ui/screens/member/member_profile_screen.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAdminRepository extends AppAdminRepository {
  _FakeAdminRepository(this.members);

  final List<AdminGroupMemberRow> members;

  @override
  Future<List<AdminGroupMemberRow>> fetchGroupMembers(String groupId) async =>
      members;
}

class _FakeProfileRepository extends MemberProfileRepository {
  String? lastGroupId;
  String? lastUserId;

  @override
  Future<MemberProfileSummary> fetch({
    required String userId,
    String? groupId,
  }) async {
    lastUserId = userId;
    lastGroupId = groupId;
    return MemberProfileSummary.fromJson(<String, Object?>{
      'user_id': userId,
      'display_name': 'عضو المجموعة',
      'is_self': false,
      'group_id': groupId,
      'in_group': true,
      'role': 'member',
      'points_total': 10,
      'pages_total': 5,
      'khatmahs_done': 0,
      'rank': 2,
      'personal_streak': 1,
      'group_streak': 1,
      'joined_at': '2026-12-20T00:00:00Z',
      'week': <Object?>[],
      'badges': <Object?>[],
      'shared_groups': <Object?>[],
      'penalties': <Object?>[],
      'capabilities': <String, Object?>{
        'can_nudge': false,
        'can_report': false,
        'can_view_penalties': true,
      },
      'server_now': '2026-12-29T00:00:00Z',
    });
  }
}

void main() {
  testWidgets('tapping a group roster member opens the scoped profile', (
    tester,
  ) async {
    final profileRepo = _FakeProfileRepository();
    final member = AdminGroupMemberRow(
      userId: 'u1',
      displayName: 'عضو المجموعة',
      role: 'member',
      personalStreak: 1,
      isBanned: false,
      joinedAt: DateTime.utc(2026, 12, 20),
    );
    final adminRepo = _FakeAdminRepository(<AdminGroupMemberRow>[member]);
    final row = AdminGroupRow(
      id: 'g1',
      name: 'مجموعة',
      adminName: 'المالك',
      memberCount: 1,
      maxMembers: 10,
      pagesPerDay: 5,
      isPublic: false,
      joinPolicy: 'code',
      currentGroupPage: 10,
      khatmahNumber: 1,
      createdAt: DateTime.utc(2026, 12, 20),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appAdminRepositoryProvider.overrideWithValue(adminRepo),
          memberProfileRepositoryProvider.overrideWithValue(profileRepo),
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
            home: AdminGroupViewScreen(row: row),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('عضو المجموعة'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberProfileScreen), findsOneWidget);
    expect(profileRepo.lastUserId, 'u1');
    expect(profileRepo.lastGroupId, 'g1');
  });
}
