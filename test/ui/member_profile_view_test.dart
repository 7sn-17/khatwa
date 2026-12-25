import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/ui/models/member_profile_view.dart';

/// The sheet's honesty rule, asserted rather than eyeballed: a value the server
/// did not send reads «—», and a value it did send is passed through untouched.
void main() {
  MemberProfileSummary summary({
    bool isSelf = false,
    bool inGroup = true,
    String? role = 'member',
    DateTime? joinedAt,
    int? personalStreak = 4,
    int points = 321,
    int pages = 410,
    int khatmahs = 3,
    bool canNudge = true,
    bool canReport = true,
    bool canViewPenalties = false,
    List<Map<String, Object?>> penalties = const <Map<String, Object?>>[],
    List<Map<String, Object?>> week = const <Map<String, Object?>>[],
    List<Map<String, Object?>> shared = const <Map<String, Object?>>[],
  }) => MemberProfileSummary.fromJson(<String, Object?>{
    'user_id': 'u1',
    'display_name': 'هو',
    'avatar_url': null,
    'is_self': isSelf,
    'group_id': inGroup ? 'g1' : null,
    'in_group': inGroup,
    'role': role,
    'joined_at': joinedAt?.toIso8601String(),
    'personal_streak': personalStreak,
    'group_streak': 7,
    'points_total': points,
    'pages_total': pages,
    'khatmahs_done': khatmahs,
    'week': week,
    'capabilities': <String, Object?>{
      'is_self': isSelf,
      'can_nudge': canNudge,
      'can_report': canReport,
      'can_view_penalties': canViewPenalties,
    },
    'penalties': penalties,
    'shared_groups': shared,
  });

  test("the server's own numbers are passed through untouched", () {
    final view = memberProfileView(summary());

    expect(view.points, 321);
    expect(view.pages, 410);
    expect(view.khatmahs, 3);
  });

  test('a streak the server did not send reads «—»', () {
    final view = memberProfileView(summary(personalStreak: null));

    expect(view.streakText, '—');
  });

  test('a streak the server did send is shown as itself', () {
    expect(memberProfileView(summary(personalStreak: 12)).streakText, '12');
    // …and a real zero is a zero, not a dash: the server sent it.
    expect(memberProfileView(summary(personalStreak: 0)).streakText, '0');
  });

  test('the general board keeps the streak but never a role', () {
    final view = memberProfileView(
      summary(inGroup: false, role: 'member', personalStreak: 12),
    );

    expect(view.role, isNull);
    expect(view.streak, 12);
    expect(view.streakText, '12');
  });

  test('a streak the server did not send still reads «—»', () {
    final view = memberProfileView(
      summary(inGroup: false, personalStreak: null),
    );
    expect(view.streakText, '—');
  });

  test('the join date reads numerically, or «—»', () {
    expect(memberProfileView(summary()).joinedText, '—');
    expect(
      memberProfileView(summary(joinedAt: DateTime(2026, 3, 7))).joinedText,
      '7 / 3 / 2026',
    );
    expect(
      memberProfileView(summary(joinedAt: DateTime(2026, 12, 25))).joinedText,
      '25 / 12 / 2026',
    );
  });

  test('earned badges are passed through with their counters', () {
    final summaryWithBadges = MemberProfileSummary.fromJson(<String, Object?>{
      'user_id': 'u1',
      'display_name': 'هو',
      'is_self': false,
      'points_total': 10,
      'pages_total': 20,
      'khatmahs_done': 1,
      'rank': 4,
      'badges': <Map<String, Object?>>[
        {'badge_id': 'champion_week', 'count': 3, 'current': false},
        {'badge_id': 'khatwa_leader', 'count': 1, 'current': true},
      ],
      'capabilities': <String, Object?>{'is_self': false},
      'week': const <Map<String, Object?>>[],
      'shared_groups': const <Map<String, Object?>>[],
    });
    final view = memberProfileView(summaryWithBadges);
    expect(view.rank, 4);
    expect(view.badges, hasLength(2));
    expect(view.badges.first.count, 3);
    expect(view.badges.last.current, isTrue);
  });

  test('the week keeps its order and reads the day of the month', () {
    final view = memberProfileView(
      summary(
        week: const <Map<String, Object?>>[
          {'day': '2026-03-09', 'status': 'none'},
          {'day': '2026-03-10', 'status': 'pending'},
          {'day': '2026-03-11', 'status': 'completed'},
          {'day': '2026-03-12', 'status': 'frozen'},
        ],
      ),
    );

    expect(view.week.map((d) => d.dayNumber), <int>[9, 10, 11, 12]);
    expect(view.week.map((d) => d.state), <MemberDayState>[
      MemberDayState.none,
      MemberDayState.pending,
      MemberDayState.completed,
      MemberDayState.frozen,
    ]);
  });

  test('an unrecognised status is "no day", never an invented one', () {
    final view = memberProfileView(
      summary(
        week: const <Map<String, Object?>>[
          {'day': '2026-03-11', 'status': 'something_new'},
          {'day': 'broken', 'status': 'completed'},
        ],
      ),
    );

    expect(view.week.first.state, MemberDayState.none);
    // A malformed day draws as no day rather than a fake one.
    expect(view.week.last.dayNumber, 0);
  });

  test('shared groups hide about oneself', () {
    final view = memberProfileView(
      summary(
        isSelf: true,
        shared: const <Map<String, Object?>>[
          {'id': 'g2', 'name': 'مجموعة', 'member_count': 4},
        ],
      ),
    );

    expect(view.sharedGroups, hasLength(1));
    expect(view.showsSharedGroups, isFalse);
  });

  test('shared groups hide when there are none', () {
    final view = memberProfileView(summary());

    expect(view.sharedGroups, isEmpty);
    expect(view.showsSharedGroups, isFalse);
  });

  test('a shared group keeps the three things its tile draws', () {
    final view = memberProfileView(
      summary(
        shared: const <Map<String, Object?>>[
          {
            'id': 'g2',
            'name': 'مجموعة',
            'cover': 3,
            'icon_name': 'moon',
            'picture_url': null,
            'member_count': 4,
          },
        ],
      ),
    );

    final group = view.sharedGroups.single;
    expect(group.cover, 3); // the palette index, not a colour name
    expect(group.iconName, 'moon');
    expect(group.memberCount, 4);
    expect(view.showsSharedGroups, isTrue);
  });

  test("context actions follow the server's capabilities", () {
    expect(memberProfileView(summary()).hasContextActions, isTrue);
    expect(
      memberProfileView(summary(canNudge: false, canReport: false))
          .hasContextActions,
      isFalse,
    );
  });

  // --- The sanctions history ------------------------------------------------
  //
  // The gating itself is the server's (`member_profile_summary` withholds the
  // rows entirely from anyone but the member, an app admin, or the group's
  // admin — batch_11 proves it). This asserts the sheet respects the flag the
  // server sends, so a withheld history can never be drawn from stale state.

  test('a withheld history is never drawn', () {
    final view = memberProfileView(summary());

    expect(view.canViewPenalties, isFalse);
    expect(view.sanctions, isEmpty);
  });

  test('an allowed history is passed through, newest first', () {
    final view = memberProfileView(
      summary(
        canViewPenalties: true,
        penalties: const <Map<String, Object?>>[
          {
            'id': 'p2',
            'type': 'mute',
            'scope': 'group',
            'reason': 'كفى إزعاجاً',
            'active': true,
            'expired': false,
            'created_at': '2026-12-15T09:00:00+00:00',
            'ends_at': '2026-12-20T09:00:00+00:00',
            'group_name': 'مجموعة',
          },
          {
            'id': 'p1',
            'type': 'warning',
            'scope': 'app',
            'reason': 'تنبيه أول',
            'active': false,
            'expired': false,
            'created_at': '2026-12-01T09:00:00+00:00',
            'lifted_at': '2026-12-02T09:00:00+00:00',
          },
        ],
      ),
    );

    expect(view.sanctions, hasLength(2));
    expect(view.sanctions.first.type, 'mute');
    expect(view.sanctions.first.state, 'active');
    expect(view.sanctions.last.state, 'lifted');
  });

  test('an elapsed sanction reads expired, not active', () {
    final view = memberProfileView(
      summary(
        canViewPenalties: true,
        penalties: const <Map<String, Object?>>[
          {
            'id': 'p3',
            'type': 'streak_reset',
            'scope': 'group',
            'reason': 'قرار',
            'active': true,
            'expired': true,
            'created_at': '2026-12-01T09:00:00+00:00',
            'ends_at': '2026-12-02T09:00:00+00:00',
          },
        ],
      ),
    );

    // The server's own verdict: the row is still `active`, but its window has
    // passed, so the sheet says «منتهية», never «سارية».
    expect(view.sanctions.single.expired, isTrue);
    expect(view.sanctions.single.state, 'expired');
  });
}
