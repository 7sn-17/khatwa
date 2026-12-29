import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/data/models/member_profile_summary.dart';

/// How one of the member's last seven days ended.
enum MemberDayState {
  /// They finished that day's wird.
  completed,

  /// The day was covered by a group freeze.
  frozen,

  /// The day's wird was handed out and is still open.
  pending,

  /// The day passed without a completed wird.
  missed,

  /// No wird existed that day (or it is still in the future).
  none;

  /// The wire value, mapped — anything unrecognised reads as [none] rather than
  /// inventing a day that may not have happened.
  static MemberDayState fromWire(String wire) => switch (wire) {
    'completed' => MemberDayState.completed,
    'frozen' => MemberDayState.frozen,
    'pending' => MemberDayState.pending,
    'missed' => MemberDayState.missed,
    _ => MemberDayState.none,
  };
}

/// One dot in the member's week strip.
class MemberWeekDot {
  /// Creates a dot.
  const MemberWeekDot({
    required this.dayNumber,
    required this.state,
    this.dayKey = '',
  });

  /// The Damascus day of the month, `1`–`31`.
  final int dayNumber;

  /// The Damascus day as `yyyy-MM-dd`.
  final String dayKey;

  /// How that day ended.
  final MemberDayState state;
}

/// One group the caller and the member share.
class MemberSharedGroup {
  /// Creates a brief.
  const MemberSharedGroup({
    required this.id,
    required this.name,
    required this.memberCount,
    this.cover,
    this.iconName,
    this.pictureUrl,
  });

  /// The group's id — what picking the chip selects.
  final String id;

  /// Its name.
  final String name;

  /// The colour family it chose (an index into `GroupLook.covers`), if any.
  final int? cover;

  /// The glyph it chose, if any.
  final String? iconName;

  /// Its uploaded picture, if any.
  final String? pictureUrl;

  /// How many members it has.
  final int memberCount;
}

/// One member's profile, shaped for the one sheet every screen draws.
///
/// The point of this type is the **honesty rule**: the sheet must never print a
/// number the server did not send. Anything the server left null — a streak
/// with no group named, the role, the join date — reads «—» here, once, so no
/// screen can quietly turn an absence into a zero.
class MemberProfileView {
  /// Creates a view.
  const MemberProfileView({
    required this.userId,
    required this.name,
    required this.isSelf,
    required this.points,
    required this.pages,
    required this.khatmahs,
    required this.canNudge,
    required this.canReport,
    required this.week,
    required this.sharedGroups,
    this.readingPage = 0,
    this.rank = 1,
    this.badges = const <EarnedBadgeData>[],
    this.canViewPenalties = false,
    this.sanctions = const <MemberSanction>[],
    this.serverNow,
    this.avatarUrl,
    this.role,
    this.streak,
    this.joinedDay,
    this.currentGroup,
    this.streakFrozen = false,
  });

  /// The member's id.
  final String userId;

  /// Their display name.
  final String name;

  /// Their photo, if any.
  final String? avatarUrl;

  /// Whether this is the caller.
  final bool isSelf;

  /// Their role in the named group, or null when no group was named.
  final String? role;

  /// Their streak in the named group, or null.
  final int? streak;

  /// Whether the member's latest settled day was protected by a freeze.
  final bool streakFrozen;

  /// The Damascus day they joined, `yyyy-MM-dd`, or null.
  final String? joinedDay;

  /// The active group this member belongs to, when the app-admin server read
  /// exposes it.
  final MemberSharedGroup? currentGroup;

  /// All-time points — a real number the server always sends.
  final int points;

  /// All-time pages read.
  final int pages;

  /// The member's current personal reading page pointer.
  final int readingPage;

  /// All-time completed khatmahs.
  final int khatmahs;

  /// All-time points place.
  final int rank;

  /// Earned badges only.
  final List<EarnedBadgeData> badges;

  /// Whether the caller may encourage this member.
  final bool canNudge;

  /// Whether the caller may report this member.
  final bool canReport;

  /// Whether the caller may see the member's sanctions history.
  final bool canViewPenalties;

  /// The sanctions history, newest first — empty unless [canViewPenalties].
  final List<MemberSanction> sanctions;

  /// The server's clock at the read, for the sanctions countdown.
  final DateTime? serverNow;

  /// The last seven days, oldest first.
  final List<MemberWeekDot> week;

  /// The groups the two share, at most five.
  final List<MemberSharedGroup> sharedGroups;

  /// The streak as one line, or «—» when no group was named.
  String get streakText => streak == null ? '—' : '$streak';

  /// The join date in numeric form `12 / 3 / 2026`, or «—» when not known.
  String get joinedText {
    final raw = joinedDay;
    if (raw == null) return '—';
    final parts = raw.split('-');
    if (parts.length != 3) return raw;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return raw;
    return '$day / $month / $year';
  }

  /// Whether the sheet offers «شجّعه» or «إبلاغ» at all.
  ///
  /// Both come from the server's own capabilities, which are true only inside a
  /// group the two share — so the row is absent rather than merely disabled.
  bool get hasContextActions => canNudge || canReport;

  /// Whether the shared-groups strip is drawn.
  ///
  /// Never about oneself — one's own groups are not "shared with" anyone — and
  /// never when there are none.
  bool get showsSharedGroups => !isSelf && sharedGroups.isNotEmpty;
}

/// Shapes one server summary for the sheet.
///
/// Pure: no context, no l10n, no clock. Every string it resolves is either the
/// server's own value, a plain number, or the «—» that stands for "not sent" —
/// so the honesty rule can be asserted in a test rather than eyeballed.
MemberProfileView memberProfileView(MemberProfileSummary summary) {
  final joined = summary.joinedAt;
  return MemberProfileView(
    userId: summary.userId,
    name: summary.displayName,
    avatarUrl: summary.avatarUrl,
    isSelf: summary.isSelf,
    role: summary.inGroup ? summary.role : null,
    // The server now sends the real streak on both reaches; a missing value
    // still reads «—» rather than a fabricated zero.
    streak: summary.personalStreak,
    streakFrozen: summary.streakFrozen,
    joinedDay: joined == null
        ? null
        : '${joined.year.toString().padLeft(4, '0')}-'
              '${joined.month.toString().padLeft(2, '0')}-'
              '${joined.day.toString().padLeft(2, '0')}',
    points: summary.pointsTotal,
    pages: summary.pagesTotal,
    readingPage: summary.readingPage,
    khatmahs: summary.khatmahsDone,
    rank: summary.rank,
    badges: summary.badges,
    canNudge: summary.canNudge,
    canReport: summary.canReport,
    canViewPenalties: summary.canViewPenalties,
    serverNow: summary.serverNow,
    currentGroup: summary.currentGroup == null
        ? null
        : MemberSharedGroup(
            id: summary.currentGroup!.id,
            name: summary.currentGroup!.name,
            cover: summary.currentGroup!.cover,
            iconName: summary.currentGroup!.iconName,
            pictureUrl: summary.currentGroup!.pictureUrl,
            memberCount: summary.currentGroup!.memberCount,
          ),
    sanctions: <MemberSanction>[
      for (final p in summary.penalties)
        MemberSanction(
          type: p.type,
          scope: p.scope,
          reason: p.reason,
          active: p.active,
          expired: p.expired,
          lifted: p.liftedAt != null,
          createdAt: p.createdAt,
          endsAt: p.endsAt,
          groupName: p.groupName,
        ),
    ],
    week: <MemberWeekDot>[
      for (final day in summary.week)
        MemberWeekDot(
          dayNumber: _dayOfMonth(day.day),
          dayKey: day.day,
          state: MemberDayState.fromWire(day.status),
        ),
    ],
    sharedGroups: <MemberSharedGroup>[
      for (final group in summary.sharedGroups)
        MemberSharedGroup(
          id: group.id,
          name: group.name,
          cover: group.cover,
          iconName: group.iconName,
          pictureUrl: group.pictureUrl,
          memberCount: group.memberCount,
        ),
    ],
  );
}

/// The day-of-month part of a `yyyy-MM-dd` string; 0 when it cannot be read, so
/// a malformed day draws as "no day" instead of a fake one.
int _dayOfMonth(String day) {
  final parts = day.split('-');
  if (parts.length != 3) return 0;
  return int.tryParse(parts[2]) ?? 0;
}

/// One row of the sanctions history, shaped for the sheet.
///
/// [state] is the one word the row reads as: a lifted decision is `lifted` even
/// if its window has not elapsed, and an elapsed one is `expired` even though
/// the server's `active` flag is still true (an expiry is not a lift).
class MemberSanction {
  /// Creates a sanction row.
  const MemberSanction({
    required this.type,
    required this.scope,
    required this.reason,
    required this.active,
    required this.expired,
    required this.lifted,
    required this.createdAt,
    this.endsAt,
    this.groupName,
  });

  /// The sanction type (`warning`, `mute`, …).
  final String type;

  /// `group` or `app`.
  final String scope;

  /// The reason the admin recorded.
  final String reason;

  /// Whether the decision is still in force.
  final bool active;

  /// Whether it has elapsed by itself.
  final bool expired;

  /// Whether it was lifted by an admin.
  final bool lifted;

  /// When it started.
  final DateTime createdAt;

  /// When it lapses by itself, if it does.
  final DateTime? endsAt;

  /// The group it applies to, or null for an app-wide one.
  final String? groupName;

  /// `active` / `expired` / `lifted`.
  String get state => !active ? 'lifted' : (expired ? 'expired' : 'active');
}
