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
    },
    'shared_groups': shared,
  });

  test('the server\'s own numbers are passed through untouched', () {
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

  test('with no group named, the group-scoped facts are withheld', () {
    final view = memberProfileView(
      summary(inGroup: false, role: null, personalStreak: null),
    );

    expect(view.role, isNull);
    expect(view.streak, isNull);
    expect(view.streakText, '—');
    expect(view.canNudge, isTrue); // whatever the server said
  });

  test('the join date reads as its own day, or «—»', () {
    expect(memberProfileView(summary()).joinedText, '—');
    expect(
      memberProfileView(summary(joinedAt: DateTime(2026, 3, 7))).joinedText,
      '2026-03-07',
    );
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

  test('context actions follow the server\'s capabilities', () {
    expect(memberProfileView(summary()).hasContextActions, isTrue);
    expect(
      memberProfileView(summary(canNudge: false, canReport: false))
          .hasContextActions,
      isFalse,
    );
  });
}
