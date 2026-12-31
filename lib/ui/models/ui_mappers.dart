/// Pure mappers from the logic/data entities to the design's presentation
/// models (`UiGroup`, `UiMember`, `TodayWirdView`).
///
/// A screen watches the Riverpod providers and hands their values here, so the
/// approved design never depends on the data shape: a screen can move from
/// demo data to real data without its layout or styling changing. Nothing in
/// this file reads a provider or performs I/O.
library;

import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/core/models/group_role.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/admin_member.dart';
import 'package:khatwa/data/models/app_notification.dart';
import 'package:khatwa/data/models/daily_assignment.dart';
import 'package:khatwa/data/models/day_stat.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_bid.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/data/models/leaderboard_row.dart';
import 'package:khatwa/data/models/my_freeze.dart';
import 'package:khatwa/data/models/public_group.dart';
import 'package:khatwa/data/models/week_day_summary.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The number of dots the week strip shows: six past days and today.
const int _weekLength = 7;

/// The labels for the week strip, in the same oldest-first order as the
/// states. The last dot is always «اليوم»; the other six are each date's own
/// weekday, never a fixed Sunday..Friday list.
List<String> weekStripLabels(AppLocalizations l10n, List<DateTime> dates) {
  String day(int weekday) => switch (weekday) {
    DateTime.monday => l10n.monday,
    DateTime.tuesday => l10n.tuesday,
    DateTime.wednesday => l10n.wednesday,
    DateTime.thursday => l10n.thursday,
    DateTime.friday => l10n.friday,
    DateTime.saturday => l10n.saturday,
    _ => l10n.sunday,
  };
  return <String>[
    for (var i = 0; i < dates.length; i++)
      if (i == dates.length - 1) l10n.today else day(dates[i].weekday),
  ];
}

/// The pages in the Madani mushaf, used for the khatmah percentage.
const int _mushafPages = 604;

/// The group cover palette — the design prototype's `COVERS`, in its order.
///
/// One list for the whole app: the Create Group and Admin Settings pickers
/// render exactly these, and a stored `cover` is an index into it, so every
/// index a picker offers renders as itself (a shorter list here would make the
/// picker lie). It is also the source of the id-derived fallback, so a group
/// created before the identity columns existed still looks stable across
/// launches.
/// The gradient pair for [seed] — a member id — from the one look module.
///
/// Seeded through [GroupLook.stableHash] rather than `String.hashCode`: Dart
/// seeds that per process, so the same member wore a different colour on every
/// launch.
(Color, Color) _gradient(String seed) =>
    GroupLook.covers[GroupLook.stableHash(seed) % GroupLook.covers.length];

/// The tile gradient for [group], from the one look module.
(Color, Color) _groupGradient(Group group) =>
    GroupLook.colorsFor(group.cover, group.id);

/// The group's type and join policy joined back into the design's three chips.
GroupPrivacy _privacy(Group group) {
  if (group.type == GroupType.public) return GroupPrivacy.public;
  return switch (group.joinPolicy) {
    JoinPolicy.approval => GroupPrivacy.privateByApproval,
    JoinPolicy.code || JoinPolicy.open => GroupPrivacy.privateByCode,
  };
}

/// The data-layer split behind the design's three privacy chips, so a screen
/// that collects a [GroupPrivacy] can ask the server for exactly it.
///
/// Public groups join without a code or approval (`open`); the two private
/// choices differ only in who lets you in. The database enforces the same
/// pairing: `open` ⇔ public.
(GroupType type, JoinPolicy policy) groupTypeAndPolicy(GroupPrivacy privacy) {
  switch (privacy) {
    case GroupPrivacy.public:
      return (GroupType.public, JoinPolicy.open);
    case GroupPrivacy.privateByCode:
      return (GroupType.private, JoinPolicy.code);
    case GroupPrivacy.privateByApproval:
      return (GroupType.private, JoinPolicy.approval);
  }
}

/// Maps one discovery row to the Groups tab's card.
///
/// The look comes from the group's own columns exactly as [uiGroup] does it —
/// the mapper clamps a stored cover into the palette and falls back to the id
/// only when the group never chose — so the same group looks identical in the
/// discovery list, the Today chooser and My Groups.
UiPublicGroup uiPublicGroup(PublicGroup group) {
  final (color, colorEnd) = GroupLook.colorsFor(group.cover, group.id);
  return UiPublicGroup(
    id: group.id,
    name: group.name,
    memberCount: group.memberCount,
    pagesPerDay: group.pagesPerDay,
    iconName: GroupLook.iconNameFor(group.iconName, group.id),
    color: color,
    colorEnd: colorEnd,
    isMember: group.isMember,
    isFull: group.isFull,
    pictureUrl: group.pictureUrl,
  );
}

/// One member's day status, as the pending list and avatar badges read it.
MemberStatus _memberStatus(DayStatus status) => switch (status) {
  DayStatus.finished => MemberStatus.finished,
  DayStatus.frozen => MemberStatus.frozen,
  _ => MemberStatus.notFinished,
};

/// One week-strip dot. A still-pending day that is not today is a day that
/// was not finished, so it reads as missed rather than as invented progress.
WeekDayState _weekState(DayStatus status) => switch (status) {
  DayStatus.finished => WeekDayState.done,
  DayStatus.frozen => WeekDayState.frozen,
  DayStatus.pending => WeekDayState.missed,
  DayStatus.missed => WeekDayState.missed,
  DayStatus.none => WeekDayState.none,
};

/// The surah name that starts [page], from the app's own strings.
String _surahName(List<String> surahNames, int page) {
  if (surahNames.isEmpty) return '';
  return surahNames[mushafSurahOfPage(page) - 1];
}

/// Maps a real group to the design's group tile.
///
/// [memberCount] and [doneCount] come from `groupsTodayProvider` (one call for
/// the whole card). The streak is the group's own — it rides along with the
/// `groups` row the app already fetches, so it costs no extra read — and null
/// when the server did not return it, which the card draws as nothing.
/// The icon and gradient come from the group's own columns when it has them
/// (the mapper clamps a stored cover into the palette), and from the id
/// otherwise — so a group created before identity existed looks unchanged.
/// The stored `picture_url` wins; [pictureUrl] is only a caller-supplied
/// fallback for a picture the group row itself does not carry.
UiGroup uiGroup({
  required Group group,
  required int memberCount,
  required int doneCount,
  String? pictureUrl,
}) {
  final (color, colorEnd) = _groupGradient(group);
  return UiGroup(
    id: group.id,
    name: group.name,
    memberCount: memberCount,
    pagesPerDay: group.pagesPerDay,
    privacy: _privacy(group),
    iconName: GroupLook.iconNameFor(group.iconName, group.id),
    color: color,
    colorEnd: colorEnd,
    doneCount: doneCount,
    streak: group.groupStreak,
    pictureUrl: group.pictureUrl ?? pictureUrl,
    inviteCode: group.inviteCode,
    currentPage: group.currentGroupPage,
    khatmahPercent: (group.currentGroupPage / _mushafPages).clamp(0.0, 1.0),
    khatmahNumber: group.khatmahNumber,
    encourageOn: group.encourageOn,
    biddingOn: group.biddingOn,
    freezeOn: group.freezeOn,
    rankingOn: group.rankingOn,
  );
}

/// Maps one member's day row to the design's member.
///
/// Today's points, the lifetime total and bids are Stage B.2 (ranking): they
/// stay neutral here so a screen never shows an invented number. Only the day
/// status, the personal streak, the identity, the role and the server's finish
/// time (if any) are real.
UiMember uiMember(GroupMemberDay day, {required String? currentUserId}) {
  final (color, _) = _gradient(day.userId);
  return UiMember(
    id: day.userId,
    name: day.displayName,
    avatarUrl: day.avatarUrl,
    status: _memberStatus(day.status),
    points: 0,
    totalPoints: null,
    streak: day.personalStreak,
    streakFrozen: day.streakFrozen,
    color: color,
    speed: 1,
    isCurrentUser: currentUserId != null && day.userId == currentUserId,
    role: day.role,
    finishedAt: day.finishedAt,
    nudgesToday: day.nudgesToday,
    canNudge: day.canNudge,
  );
}

/// Builds the whole Today view from the real providers' values.
///
/// The pages come from today's assignment when it exists and fall back to the
/// group's pointer otherwise; the surah name comes from the local mushaf; the
/// streaks come from the caller's own member row. The week strip's last row is
/// today, so it is overridden to `done`/`today` to match the real finish state.
///
/// Bids and the freeze counter come from their own real reads (`group_bids`
/// and `my_freeze`), so both are passed in; without them the fields stay at
/// zero rather than at a prototype number. `countdown` is empty because the
/// live `_CountdownLine` widget computes it in the UI.
TodayWirdView uiTodayWird({
  required Group group,
  required WirdView? wird,
  required List<GroupMemberDay> members,
  required List<WeekDaySummary> week,
  required List<String> surahNames,
  required String? currentUserId,
  int memberCount = 0,
  int doneCount = 0,
  String? pictureUrl,
  MyFreeze? freeze,
  List<GroupBid> bids = const <GroupBid>[],
}) {
  final ui = uiGroup(
    group: group,
    memberCount: memberCount,
    doneCount: doneCount,
    pictureUrl: pictureUrl,
  );
  // No assignment yet — before the 06:00 pass, or an offline first load with
  // nothing cached: show the portion the group is about to hand out, never a
  // zero-width «15 ← 15» that reads like a one-page wird (owner's report,
  // 2026-12-15; the old fallback used the group's current page for *both*
  // ends, so a 5-page group looked like a 1-page group).
  final fallbackStart = group.currentGroupPage + 1;
  final fallbackEnd = group.currentGroupPage + group.pagesPerDay;
  final rawFrom =
      wird?.startPage ?? (fallbackStart > 604 ? 604 : fallbackStart);
  final toPage = wird?.endPage ?? (fallbackEnd > 604 ? 604 : fallbackEnd);
  // The server's live current page follows the reader both ways; before any
  // live page the range starts at start_page (first unread), never start_page
  // minus one (the 20 -> 19 regression).
  final serverCurrent = wird?.assignment?.currentPage;
  final fromPage = serverCurrent ?? rawFrom;
  final backlogLeading = wird != null && serverCurrent != null;
  final finished = wird?.isCompleted ?? false;

  var personalStreak = 0;
  var groupStreak = 0;
  var personalStreakFrozen = false;
  for (final member in members) {
    if (currentUserId != null && member.userId == currentUserId) {
      personalStreak = member.personalStreak;
      groupStreak = member.groupStreak;
      personalStreakFrozen = member.streakFrozen;
      break;
    }
  }

  final rows = week.length > _weekLength
      ? week.sublist(week.length - _weekLength)
      : week;
  final weekStates = <WeekDayState>[
    for (final row in rows) _weekState(row.status),
  ];
  // Pad with "none" so the strip is always seven dots: its height never
  // changes while the week is loading, and nothing is invented. The dates are
  // padded with it, so every dot's label is its own real day.
  final endDay = rows.isEmpty
      ? DateTime.now()
      : DateTime(rows.last.day.year, rows.last.day.month, rows.last.day.day);
  final weekDates = <DateTime>[
    for (var i = 0; i < rows.length; i++)
      DateTime(rows[i].day.year, rows[i].day.month, rows[i].day.day),
  ];
  while (weekStates.length < _weekLength) {
    weekStates.insert(0, WeekDayState.none);
    weekDates.insert(
      0,
      DateTime(endDay.year, endDay.month, endDay.day - (weekStates.length - 1)),
    );
  }
  if (weekDates.length > _weekLength) {
    weekDates.removeRange(0, weekDates.length - _weekLength);
  }
  if (weekStates.isNotEmpty) {
    weekStates[weekStates.length - 1] = finished
        ? WeekDayState.done
        : WeekDayState.today;
  }

  final byUser = <String, GroupBid>{for (final bid in bids) bid.userId: bid};
  final mapped = <UiMember>[
    for (final member in members)
      _withBid(
        uiMember(member, currentUserId: currentUserId),
        byUser[member.userId],
      ),
  ];
  final notFinished = <UiMember>[
    for (final member in mapped)
      if (member.status == MemberStatus.notFinished) member,
  ];
  // The bidders row: the server's order (finished first), mapped over the rows
  // we already have so a bidder's avatar and streak are the day view's.
  final byId = <String, UiMember>{
    for (final member in mapped) member.id: member,
  };
  final bidders = <UiBidder>[
    for (final bid in bids)
      UiBidder(
        member: byId[bid.userId] ?? _bidderRow(bid),
        extraPages: bid.extraPages,
        status: bid.counts ? BidStatus.finished : BidStatus.pending,
      ),
  ];
  final myBid = uiMyBid(bids);

  return TodayWirdView(
    group: ui,
    fromPage: fromPage,
    toPage: toPage,
    surahName: _surahName(surahNames, fromPage),
    personalStreak: personalStreak,
    personalStreakFrozen: personalStreakFrozen,
    groupStreak: groupStreak,
    finished: finished,
    weekDays: <bool>[
      for (final state in weekStates)
        state == WeekDayState.done || state == WeekDayState.today,
    ],
    weekStates: weekStates,
    weekDates: weekDates,
    notFinished: notFinished,
    bidders: bidders,
    countdown: '',
    freezeCount: freeze?.available ?? 0,
    freezePoints: 0,
    freezeUsed: wird?.assignment?.status == AssignmentStatus.frozen,
    bidPages: myBid?.pages ?? 0,
    bidAwarded: myBid?.counted ?? 0,
    pointsEarned: rows.isEmpty ? 0 : rows.last.points,
    dueStartPage: wird?.assignment?.dueStartPage,
    dueEndPage: wird?.assignment?.dueEndPage,
    hasLeadingReadPage: backlogLeading,
  );
}

/// A neutral Today view for a group that has only presentation data (used by
/// the screen's preview path, where no live assignment exists).
///
/// Every number is zero and the week strip is empty except for today, so a
/// preview never shows a demo value; once the real providers answer,
/// [uiTodayWird] replaces it.
TodayWirdView uiPreviewToday(UiGroup group, List<String> surahNames) {
  final page = group.currentPage;
  return TodayWirdView(
    group: group,
    fromPage: page,
    toPage: page,
    surahName: _surahName(surahNames, page),
    personalStreak: 0,
    // The preview path has no data behind it; it is only shown for the empty
    // state and tests, so the neutral 0 is explicit here rather than a real
    // reading that does not exist.
    groupStreak: group.streak ?? 0,
    finished: false,
    weekDays: const <bool>[false, false, false, false, false, false, false],
    weekStates: const <WeekDayState>[
      WeekDayState.none,
      WeekDayState.none,
      WeekDayState.none,
      WeekDayState.none,
      WeekDayState.none,
      WeekDayState.none,
      WeekDayState.today,
    ],
    notFinished: const <UiMember>[],
    bidders: const <UiBidder>[],
    countdown: '',
    freezePoints: 0,
    pointsEarned: 0,
  );
}

/// A group's real ranking for a period, plus each member's real scores.
///
/// The server's `place` is the order (sorted here only to be explicit, never
/// re-scored), and a member with no ledger row still appears because the server
/// returns them — nobody silently disappears from the ranking.
///
/// `scores` is keyed by user id so the member rows can show what the server
/// actually scored today instead of a number the app made up.
({List<UiRankingEntry> entries, Map<String, ({int points, int pages})> scores})
uiLeaderboard(Iterable<LeaderboardRow> rows, List<UiMember> members) {
  final byId = <String, UiMember>{
    for (final member in members) member.id: member,
  };
  final entries = <UiRankingEntry>[];
  final scores = <String, ({int points, int pages})>{};
  for (final row in rows) {
    scores[row.userId] = (points: row.totalPoints, pages: row.pagesRead);
    entries.add(
      UiRankingEntry(
        rank: row.place,
        member:
            byId[row.userId] ??
            UiMember(
              id: row.userId,
              name: row.displayName,
              avatarUrl: row.avatarUrl,
              status: row.finishedAt == null
                  ? MemberStatus.notFinished
                  : MemberStatus.finished,
              points: row.totalPoints,
              totalPoints: null,
              streak: 0,
            ),
        points: row.totalPoints,
        pagesRead: row.pagesRead,
        isCurrentUser: row.isMe,
      ),
    );
  }
  entries.sort((a, b) => a.rank.compareTo(b.rank));
  return (entries: entries, scores: scores);
}

/// The roster a leaderboard needs, built from the day view and today's bids.
///
/// The pushed Ranking screen reads the same two reads the Group screen does, so
/// its rows carry the real personal streak and the real bid badge — without
/// them `uiLeaderboard` falls back to a synthetic `0` streak and no badge.
List<UiMember> uiRoster(
  Iterable<GroupMemberDay> days,
  Iterable<GroupBid> bids, {
  required String? currentUserId,
}) => uiMembersWithBids(<UiMember>[
  for (final day in days) uiMember(day, currentUserId: currentUserId),
], bids.toList());

/// The day view's member rows with today's **real** bids on them (PRD §6.4).
///
/// The group screen's bidders card and every bid badge read from this, so a
/// badge can only ever show a bid the server recorded — never the prototype's
/// per-member page map.
List<UiMember> uiMembersWithBids(List<UiMember> members, List<GroupBid> bids) {
  final byUser = <String, GroupBid>{for (final bid in bids) bid.userId: bid};
  return <UiMember>[
    for (final member in members) _withBid(member, byUser[member.id]),
  ];
}

/// The caller's own mazayada today, as the Today screen's sheets need it.
///
/// A tiny record rather than the model itself: the UI layer maps what it shows
/// and never carries a data-layer type around (the same reason every other
/// screen goes through a mapper).
///
/// `pages` is the day's total (every session, open or confirmed) and
/// `counted` the part that has scored; `pending` is what «أنهيت مزايدتي» still
/// has to confirm, and `id` names the open session when there is one — the only
/// one a cancel or a confirmation may touch.
MyBidView? uiMyBid(Iterable<GroupBid> bids) {
  for (final bid in bids) {
    if (bid.isMe && !bid.isTransfer) {
      final fallbackPending = bid.extraPages - bid.countedPages;
      final activePages = bid.activePages > 0
          ? bid.activePages
          : (fallbackPending > 0 ? fallbackPending : 0);
      return MyBidView(
        id: bid.id,
        activeBidId: bid.activeBidId,
        pages: bid.extraPages,
        counted: bid.countedPages,
        pending: activePages,
        // The open session's own start first; otherwise the day's first extra
        // page, so «اقرأ الآن» opens where the reading actually begins.
        startPage:
            bid.activeStartPage ??
            bid.startPage ??
            ((bid.endPage ?? 0) - bid.extraPages + 1).clamp(1, 604),
        endPage: bid.endPage,
        activePages: activePages,
        activeStartPage: bid.activeStartPage,
        activeEndPage: bid.activeEndPage,
      );
    }
  }
  return null;
}

/// A member row with today's bid on it, when they have one.
UiMember _withBid(UiMember member, GroupBid? bid) {
  if (bid == null) return member;
  return UiMember(
    id: member.id,
    name: member.name,
    avatarUrl: member.avatarUrl,
    status: member.status,
    points: member.points,
    totalPoints: member.totalPoints,
    streak: member.streak,
    streakFrozen: member.streakFrozen,
    finishedAt: member.finishedAt,
    bidPages: bid.extraPages,
    bidFinished: bid.counts,
    color: member.color,
    speed: member.speed,
    isCurrentUser: member.isCurrentUser,
    role: member.role,
    nudgesToday: member.nudgesToday,
    canNudge: member.canNudge,
  );
}

/// A bidder's row when the day view no longer lists them (a member who left
/// after bidding). Their name and picture come from the read, never a guess.
UiMember _bidderRow(GroupBid bid) => UiMember(
  id: bid.userId,
  name: bid.displayName,
  avatarUrl: bid.avatarUrl,
  status: bid.counts ? MemberStatus.finished : MemberStatus.notFinished,
  points: 0,
  totalPoints: null,
  streak: 0,
  bidPages: bid.extraPages,
  bidFinished: bid.counts,
);

/// One notification, mapped for the sheet: what kind it is, when it arrived,
/// and the tile the design gives that kind.
///
/// The title and body pass through untouched — they are the words the member
/// was actually sent. Only the presentation is ours.
UiNotification uiNotification(AppNotification n, AppLocalizations l10n) {
  final style = _notifStyle(n.type, l10n);
  return UiNotification(
    id: n.id,
    title: n.title,
    body: n.body,
    kind: style.kind,
    time: _notifTime(n, l10n),
    icon: style.icon,
    tileBg: style.tile.bg,
    tileFg: style.tile.fg,
    tileBgDark: style.tile.bgDark,
    tileFgDark: style.tile.fgDark,
    unread: !n.read,
    groupId: n.groupId,
    type: n.type,
  );
}

/// The icon the bell shows for [type].
///
/// One mapping for the inbox and the live banner, so the same news never wears
/// two different faces depending on whether the app happened to be open when it
/// arrived.
IconData notificationIcon(String? type, AppLocalizations l10n) =>
    _notifStyle(type ?? '', l10n).icon;

/// One notification tile: the design's light tint and its dark counterpart.
typedef _NotifTile = ({Color bg, Color fg, Color bgDark, Color fgDark});

/// The design's per-kind tiles: the prototype's light tints, each with a dark
/// tint that stays readable on a dark card.
///
/// There is deliberately **one** warm family — [KhatwaColors.goldSoft] and its
/// dark twin. The prototype also carried a separate brown-amber tile; a frozen
/// streak and an upcoming khatmah are the gold register anyway, so they share
/// the gold one and no stray brown is left in the light theme (owner,
/// 2026-12-17).
const _NotifTile _emeraldTile = (
  bg: Color(0xFFDCF2E7),
  fg: Color(0xFF0D6B4A),
  bgDark: KhatwaColors.darkSoft,
  fgDark: KhatwaColors.emeraldDark,
);
const _NotifTile _goldTile = (
  bg: KhatwaColors.goldSoft,
  fg: KhatwaColors.goldText,
  bgDark: KhatwaColors.goldSoftDark,
  fgDark: KhatwaColors.goldTextDark,
);
const _NotifTile _blueTile = (
  bg: Color(0xFFE0F2FE),
  fg: KhatwaColors.freezeDeep,
  bgDark: Color(0xFF10222E),
  fgDark: KhatwaColors.freezeBlue,
);
const _NotifTile _alertTile = (
  bg: Color(0xFFFDE8E6),
  fg: KhatwaColors.danger,
  bgDark: Color(0xFF3A1D1B),
  fgDark: KhatwaColors.heartDark,
);

/// A notification's kind, drawn: which icon, which tile, which pill.
typedef _NotifStyle = ({IconData icon, _NotifTile tile, String kind});

/// Every type the server can send, mapped to its pill, icon and tile.
///
/// The list mirrors the renderer in send-notifications, so a type this build
/// does not know (a newer server) still shows up — with a bell and the plain
/// «الإشعارات» pill, rather than vanishing.
_NotifStyle _notifStyle(String type, AppLocalizations l10n) => switch (type) {
  'friend_finished' => (
    icon: LucideIcons.check,
    tile: _emeraldTile,
    kind: l10n.notifKindWrd,
  ),
  'wird' || 'afternoon' || 'warning' => (
    icon: LucideIcons.clock,
    tile: _emeraldTile,
    kind: l10n.notifKindTdhkyr,
  ),
  'friend_bid' => (
    icon: LucideIcons.gavel,
    tile: _goldTile,
    kind: l10n.bidWord,
  ),
  'season_announcement' => (
    icon: LucideIcons.trophy,
    tile: _goldTile,
    kind: l10n.notifKindAnnouncement,
  ),
  'group_streak_frozen' ||
  'group_frozen' ||
  'group_broken' ||
  'streak_broken' => (
    icon: LucideIcons.flame,
    tile: _goldTile,
    kind: l10n.notifKindSlsla,
  ),
  'freeze_available' || 'freeze_earned' || 'freeze_used' => (
    icon: LucideIcons.snowflake,
    tile: _blueTile,
    kind: l10n.notifKindFreeze,
  ),
  'nudge' => (
    icon: LucideIcons.heart,
    tile: _emeraldTile,
    kind: l10n.notifKindNudge,
  ),
  'member_joined' || 'member_left' || 'admin_transferred' || 'group_migrated' =>
    (icon: LucideIcons.users, tile: _emeraldTile, kind: l10n.notifKindMembers),
  'referral_joined' => (
    icon: LucideIcons.gift,
    tile: _goldTile,
    kind: l10n.notifKindReferral,
  ),
  'member_kicked' || 'member_banned' || 'report_new' || 'join_request' => (
    icon: LucideIcons.shield,
    tile: _blueTile,
    kind: l10n.notifKindAdmin,
  ),
  'join_approved' => (
    icon: LucideIcons.check,
    tile: _emeraldTile,
    kind: l10n.notifKindJoin,
  ),
  'join_rejected' => (
    icon: LucideIcons.x,
    tile: _alertTile,
    kind: l10n.notifKindJoin,
  ),
  'khatmah_soon' || 'khatmah_complete' => (
    icon: LucideIcons.bookOpen,
    tile: _goldTile,
    kind: l10n.notifKindKhatma,
  ),
  'usage_alert' => (
    icon: LucideIcons.circleAlert,
    tile: _alertTile,
    kind: l10n.notifKindAlert,
  ),
  'verification_badge' => (
    icon: LucideIcons.badgeCheck,
    tile: _goldTile,
    kind: l10n.notifKindVerification,
  ),
  // A warning from a group admin is a person's words about that one member, so
  // it carries the alert tile; an announcement is the group's own notice.
  'member_warning' || 'app_warning' => (
    icon: LucideIcons.shield,
    tile: _alertTile,
    kind: l10n.notifKindWarning,
  ),
  'penalty' => (
    icon: LucideIcons.gavel,
    tile: _alertTile,
    kind: l10n.notifKindPenalty,
  ),
  'points_deduction' || 'points_deduction_admin' => (
    icon: LucideIcons.arrowDown,
    tile: _alertTile,
    kind: l10n.notifKindPoints,
  ),
  'report_received' => (
    icon: LucideIcons.flag,
    tile: _goldTile,
    kind: l10n.notifKindReport,
  ),
  'group_announcement' => (
    icon: LucideIcons.info,
    tile: _goldTile,
    kind: l10n.notifKindAnnouncement,
  ),
  _ => (icon: LucideIcons.bell, tile: _emeraldTile, kind: l10n.notifications),
};

/// When it arrived, in words: minutes and hours for today, then «أمس», then
/// days. All of it from the server's Damascus facts, never the phone's clock.
String _notifTime(AppNotification n, AppLocalizations l10n) =>
    uiRelativeTime(n.minutesAgo, n.dayOffset, l10n);

/// The server's «how long ago», in words: minutes and hours for today, then
/// «أمس», then days. Both inputs are Damascus facts computed server-side, so a
/// phone with a wrong clock cannot relabel an event.
String uiRelativeTime(int minutesAgo, int dayOffset, AppLocalizations l10n) {
  if (dayOffset >= 2) return l10n.notifDaysAgo(dayOffset);
  if (dayOffset == 1) return l10n.yesterday;
  if (minutesAgo < 1) return l10n.notifJustNow;
  if (minutesAgo < 60) return l10n.notifMinutesAgo(minutesAgo);
  return l10n.notifHoursAgo(minutesAgo ~/ 60);
}

/// The wire value the server expects for a design privacy choice.
///
/// It lives here so the admin screen can pass a primitive and stay free of
/// data-layer types, exactly like every other screen.
String uiPolicyWire(GroupPrivacy privacy) => switch (privacy) {
  GroupPrivacy.public => 'open',
  GroupPrivacy.privateByApproval => 'approval',
  GroupPrivacy.privateByCode => 'code',
};

/// A roster row (`group_members_list`) as the Members tab renders it.
///
/// The colour follows the member's id, like every other avatar, so the roster
/// and the day view paint the same person the same way. [UiMember.status] is
/// not a claim here — the roster carries no day state, and the row shows the
/// streak and the ban state instead of pretending someone finished today.
UiMember uiAdminMember(AdminMember m) {
  final (color, _) = _gradient(m.userId);
  return UiMember(
    id: m.userId,
    name: m.displayName,
    avatarUrl: m.avatarUrl,
    status: MemberStatus.notFinished,
    points: 0,
    totalPoints: null,
    streak: m.personalStreak,
    streakFrozen: m.streakFrozen,
    color: color,
    isCurrentUser: m.isMe,
    role: GroupRole.parse(m.role),
  );
}

/// The avatar colour a member's id maps to — the same one the day view uses,
/// so a person looks the same on the roster, in a join request and in a report.
Color uiMemberColor(String userId) => _gradient(userId).$1;

/// One day's points breakdown, from the day the server scored.
///
/// The total is the server's own `points`, never a sum computed in the UI —
/// the same rule the wird card follows for the points it shows. `wirdPoints` is
/// the wird's own part, which the server derives as `pages_points -
/// bid_points` (the ledger keeps the whole page part together).
UiPointsBreakdown uiPointsBreakdown(DayStat day) => UiPointsBreakdown(
  wird: day.wirdPoints,
  speed: day.speedPoints,
  mazayada: day.bidPoints,
  attendance: day.bonusPoints,
  total: day.points,
);
