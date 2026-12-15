import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:khatwa/ui/widgets/member_profile_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// The sheet's shared-group chips: they name groups the two members have in
/// common, and a tap hands the caller the id to re-scope to. Nothing about
/// which groups are shared is decided here — that is the server's answer.
void main() {
  MemberProfileSummary summary({
    bool isSelf = false,
    List<Map<String, Object?>> shared = const <Map<String, Object?>>[],
  }) => MemberProfileSummary.fromJson(<String, Object?>{
    'user_id': 'u1',
    'display_name': 'هو',
    'avatar_url': null,
    'is_self': isSelf,
    'group_id': 'g1',
    'in_group': true,
    'role': 'member',
    'joined_at': null,
    'personal_streak': 3,
    'group_streak': 5,
    'points_total': 12,
    'pages_total': 30,
    'khatmahs_done': 0,
    'week': const <Map<String, Object?>>[],
    'capabilities': <String, Object?>{
      'is_self': isSelf,
      'can_nudge': false,
      'can_report': false,
    },
    'shared_groups': shared,
  });

  Widget app(Widget child, {required List<Override> overrides}) =>
      ProviderScope(
        overrides: overrides,
        child: ScreenUtilInit(
          designSize: const Size(392.73, 800.73),
          splitScreenMode: true,
          builder: (context, _) => MaterialApp(
            theme: AppTheme.light,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(body: child),
          ),
        ),
      );

  const key = (userId: 'u1', groupId: 'g1');

  testWidgets('a shared group chip hands back its own id', (tester) async {
    String? picked;
    final data = summary(
      shared: const <Map<String, Object?>>[
        {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
        {'id': 'g3', 'name': 'مجموعة ثالثة', 'member_count': 7},
      ],
    );

    await tester.pumpWidget(
      app(
        MemberProfileSheet(
          userId: 'u1',
          groupId: 'g1',
          onSelectGroup: (id) => picked = id,
        ),
        overrides: <Override>[
          memberProfileProvider(key).overrideWith((ref) async => data),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مجموعة ثانية'), findsOneWidget);

    await tester.tap(find.text('مجموعة ثالثة'));
    await tester.pumpAndSettle();

    expect(picked, 'g3');
  });

  testWidgets('no chips are drawn about oneself', (tester) async {
    final data = summary(
      isSelf: true,
      shared: const <Map<String, Object?>>[
        {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
      ],
    );

    await tester.pumpWidget(
      app(
        const MemberProfileSheet(userId: 'u1', groupId: 'g1'),
        overrides: <Override>[
          memberProfileProvider(key).overrideWith((ref) async => data),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // One's own groups are not "shared with" anyone.
    expect(find.text('مجموعة ثانية'), findsNothing);
  });

  testWidgets('picking another shared group re-reads the sheet for it', (
    tester,
  ) async {
    final reads = <String>[];
    final fromG1 = summary(
      shared: const <Map<String, Object?>>[
        {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
      ],
    );
    final fromG2 = summary();

    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showMemberProfileSheet(context, userId: 'u1', groupId: 'g1'),
            child: const Text('افتح'),
          ),
        ),
        overrides: <Override>[
          memberProfileProvider(key).overrideWith((ref) async {
            reads.add('g1');
            return fromG1;
          }),
          memberProfileProvider((userId: 'u1', groupId: 'g2'))
              .overrideWith((ref) async {
                reads.add('g2');
                return fromG2;
              }),
        ],
      ),
    );

    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
    expect(reads, <String>['g1']);

    await tester.tap(find.text('مجموعة ثانية'));
    await tester.pumpAndSettle();

    // The sheet closed and re-opened on the picked group, and asked the server
    // for **that** group's answer: one group's facts never answer another's.
    expect(reads, <String>['g1', 'g2']);
    expect(find.byType(MemberProfileSheet), findsOneWidget);
  });

  testWidgets('a member of only one group sees no selector', (tester) async {
    await tester.pumpWidget(
      app(
        const MemberProfileSheet(userId: 'u1', groupId: 'g1'),
        overrides: <Override>[
          memberProfileProvider(key).overrideWith((ref) async => summary()),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // No chips: there is no other group to offer, and an empty row is not
    // drawn at all.
    expect(find.byType(KhatwaGroupAvatar), findsNothing);
  });

  testWidgets('the sheet lays out at a 1.3× font without overflowing', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: const MemberProfileSheet(userId: 'u1', groupId: 'g1'),
        ),
        overrides: <Override>[
          memberProfileProvider(key).overrideWith(
            (ref) async => summary(
              shared: const <Map<String, Object?>>[
                {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
              ],
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // A yellow striped overflow is an exception, not a visual detail.
    expect(tester.takeException(), isNull);
  });
}
