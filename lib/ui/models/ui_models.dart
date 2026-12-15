/// Presentation models shared by the design screens.
///
/// These are the shapes the approved design renders. They are deliberately
/// separate from the data-layer entities (`Group`, `GroupMemberDay`, ...) and
/// are built from them by the mappers, so a screen can move from demo data to
/// real data without its design changing at all.
library;

import 'package:khatwa/core/models/group_role.dart';
import 'package:material_ui/material_ui.dart';

/// Who can get into a group, as the design's chips show it: a **public** group
/// anyone may discover, a **private** group that needs the invite code, or a
/// **private** group whose admin approves each request.
///
/// This is the design's own vocabulary; the data layer splits the same idea
/// into `GroupType` (public / private) plus `JoinPolicy`
/// (open / code / approval), and the mappers in `ui_mappers.dart` join them
/// back together. Nothing in this folder reads Supabase or imports `data/`:
/// every screen takes these plain models through its constructor.
enum GroupPrivacy { public, privateByCode, privateByApproval }

/// One card in the Groups tab's discovery list (maps `public_groups_list`).
///
/// The design's public-group card draws a 56px gradient tile, the name, the
/// "N عضواً · M صفحات يومياً" meta and a pill. A real group has no icon or
/// colour of its own yet, so both come from the id — stable across launches,
/// exactly as the Today card's tiles do it.
class UiPublicGroup {
  /// Creates one discovery card.
  const UiPublicGroup({
    required this.id,
    required this.name,
    required this.memberCount,
    required this.pagesPerDay,
    required this.iconName,
    required this.color,
    required this.colorEnd,
    this.isMember = false,
    this.isFull = false,
    this.pictureUrl,
  });

  /// The group's id.
  final String id;

  /// The group's name.
  final String name;

  /// How many members it has today.
  final int memberCount;

  /// Pages the group reads each day.
  final int pagesPerDay;

  /// The icon to draw in the tile (`GroupLook.iconFor` turns it into a glyph).
  final String iconName;

  /// The gradient tile's top-left stop.
  final Color color;

  /// The gradient tile's bottom-right stop.
  final Color colorEnd;

  /// The caller is already a member: the card opens the group.
  final bool isMember;

  /// The group is at its ten members, so joining would be refused.
  final bool isFull;

  /// The group's uploaded picture; it wins over the gradient + icon.
  final String? pictureUrl;
}

/// The member's day read in the "لم يُنهوا بعد" list and the members tab.
enum MemberStatus { finished, notFinished, frozen }

/// One day in the "هذا الأسبوع" strip, exactly as the prototype
/// renders it: done (green check), frozen (blue snowflake),
/// missed (red x), none (before joining), today (dashed outline).
enum WeekDayState { done, frozen, missed, none, today }

/// A bid's state as the group screen badges it: finished (solid gold) or
/// still open (dashed outline). An unfinished bid never counts.
enum BidStatus { finished, pending }

/// Which part of the schedule today's assignment covers, as the Today card
/// labels it: the ordinary portion, a backlog the member still owes, or pages
/// they read ahead of the group.
enum WirdPortion { today, backlog, ahead }

class UiGroup {
  const UiGroup({
    required this.id,
    required this.name,
    required this.memberCount,
    required this.pagesPerDay,
    required this.privacy,
    required this.iconName,
    required this.color,
    this.colorEnd = const Color(0xFF0A3A33),
    this.doneCount = 0,
    this.streak,
    this.pictureUrl,
    this.inviteCode = '482913',
    this.currentPage = 1,
    this.khatmahPercent = 0,
    this.khatmahNumber = 1,
    this.encourageOn = true,
    this.biddingOn = true,
    this.freezeOn = true,
    this.rankingOn = true,
  });

  final String id;
  final String name;
  final int memberCount;
  final int pagesPerDay;
  final GroupPrivacy privacy;
  final String iconName;

  /// Gradient tile colours (HTML COVERS): [color] is the top-left
  /// stop, [colorEnd] the bottom-right stop.
  final Color color;
  final Color colorEnd;

  /// Members who finished today's wird.
  final int doneCount;

  /// The group's streak in days, or null when it was not available. Null makes
  /// the card draw nothing for it, instead of a 0 that nothing measured.
  final int? streak;
  final String? pictureUrl;
  final String inviteCode;
  final int currentPage;
  final double khatmahPercent;

  /// Which khatmah round the group is reading now (1 for its first).
  final int khatmahNumber;

  /// The group's real feature switches (PRD §6.4). Off means the group refuses
  /// that feature on the server and this app hides it.
  final bool encourageOn;
  final bool biddingOn;
  final bool freezeOn;
  final bool rankingOn;

  /// A local state update needs a changed copy (e.g. doneCount +1 when the
  /// user finishes the wird in that group, before the server read returns).
  UiGroup copyWith({int? memberCount, int? doneCount, int? streak}) {
    return UiGroup(
      id: id,
      name: name,
      memberCount: memberCount ?? this.memberCount,
      pagesPerDay: pagesPerDay,
      privacy: privacy,
      iconName: iconName,
      color: color,
      colorEnd: colorEnd,
      doneCount: doneCount ?? this.doneCount,
      streak: streak ?? this.streak,
      pictureUrl: pictureUrl,
      inviteCode: inviteCode,
      currentPage: currentPage,
      khatmahPercent: khatmahPercent,
    );
  }
}

class UiMember {
  const UiMember({
    required this.id,
    required this.name,
    required this.status,
    required this.points,
    required this.totalPoints,
    required this.streak,
    this.avatarUrl,
    this.finishedAt,
    this.bidPages,
    this.bidFinished = false,
    this.color = const Color(0xFF0E5A4F),
    this.speed = 24.0,
    this.isCurrentUser = false,
    this.role = GroupRole.member,
    this.nudgesToday = 0,
    this.canNudge = true,
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final MemberStatus status;

  /// Points earned TODAY (ranking, member rows, daily score).
  final int points;

  /// TOTAL (lifetime) points of this member, when a source knows them.
  /// Never today's points: [points] is today's, [totalPoints] is the whole
  /// balance. Null means **not measured** — the group day view and the
  /// leaderboard both describe a period, not a lifetime — so a screen shows
  /// nothing rather than a 0 nobody took.
  final int? totalPoints;

  final int streak;
  final String? finishedAt;
  final int? bidPages;
  final bool bidFinished;

  /// Avatar tile colour (HTML membersAll `c`).
  final Color color;

  /// Hours the member usually takes to finish the wird (HTML
  /// rankScore `speed`): a faster finish scores higher. 24 means
  /// "not finished yet".
  final double speed;

  /// This member is the signed-in user (HTML `me`).
  final bool isCurrentUser;

  /// This member's role — the server's `role`, so the «المالك» and «مشرف»
  /// pills mark who leads the group rather than guessing from who is looking.
  final GroupRole role;

  /// Whether this member owns the group.
  bool get isOwner => role.isOwner;

  /// Whether this member administers the group (the owner or an admin).
  bool get isAdmin => role.isAdmin;

  /// How many times the signed-in caller has nudged THIS member today, as the
  /// server counts it (Damascus day). 0 when never. It is the only thing that
  /// decides whether «شجّعه» is still open (below 2) or settled as «شجّعته»
  /// (at the 2-a-day limit) — a session memory must never decide that.
  final int nudgesToday;

  /// Whether the recipient is taking encouragement at all (their own
  /// «التشجيعات» switch, straight from the roster). The button shows it as
  /// settled before it is tapped, and the tap still answers with the sentence
  /// that says why.
  final bool canNudge;
}

class UiBidder {
  const UiBidder({
    required this.member,
    required this.extraPages,
    required this.status,
  });

  final UiMember member;
  final int extraPages;
  final BidStatus status;
}

class UiRankingEntry {
  const UiRankingEntry({
    required this.rank,
    required this.member,
    required this.points,
    required this.pagesRead,
    this.finishedAt,
    this.isCurrentUser = false,
  });

  final int rank;
  final UiMember member;
  final int points;
  final int pagesRead;
  final String? finishedAt;
  final bool isCurrentUser;
}

class TodayWirdView {
  const TodayWirdView({
    required this.group,
    required this.fromPage,
    required this.toPage,
    required this.surahName,
    required this.personalStreak,
    required this.groupStreak,
    required this.finished,
    required this.weekDays,
    required this.weekStates,
    required this.notFinished,
    required this.bidders,
    this.countdown = '08:24:10',
    this.freezeCount = 0,
    this.freezePoints = 55,
    this.bidPages = 0,
    this.bidAwarded = 0,
    this.pointsEarned = 100,
    this.freezeUsed = false,
    this.dueStartPage,
    this.dueEndPage,
  });

  final UiGroup group;
  final int fromPage;
  final int toPage;
  final String surahName;
  final int personalStreak;
  final int groupStreak;
  final bool finished;
  final List<bool> weekDays;

  /// 7 states (الأحد..الجمعة + اليوم) for the week strip.
  final List<WeekDayState> weekStates;
  final List<UiMember> notFinished;
  final List<UiBidder> bidders;
  final String countdown;
  final int freezeCount;
  final int freezePoints;

  /// Today's bid on this group (0 = no bid) and how much of it
  /// was finished; points shown in the done box.
  final int bidPages;
  final int bidAwarded;
  final int pointsEarned;
  final bool freezeUsed;

  /// The day's own portion from the server's assignment row: where the group's
  /// next pages begin and end (`due_start_page`/`due_end_page`, whose start is
  /// the group's current page plus one). The assignment's own [fromPage] and
  /// [toPage] may reach before it (backlog owed) or past it (read ahead). Null
  /// when there is no assignment.
  final int? dueStartPage;
  final int? dueEndPage;

  int get pageCount => toPage - fromPage + 1;

  /// The honest portion the card labels, from the server's own range only: an
  /// assignment that starts before today's due portion — or at or before the
  /// group's live page — carries backlog, one that ends after the due portion
  /// read ahead, and the ordinary portion is neither. Null when there is no
  /// assignment to judge.
  WirdPortion? get portion {
    final dueStart = dueStartPage;
    final dueEnd = dueEndPage;
    if (dueStart == null || dueEnd == null) return null;
    // The due start and the group's page are the server's two records of the
    // same boundary (the due start is it plus one); either one is enough to
    // tell that the member is catching up, so both are checked.
    if (fromPage < dueStart || fromPage <= group.currentPage) {
      return WirdPortion.backlog;
    }
    if (toPage > dueEnd) return WirdPortion.ahead;
    return WirdPortion.today;
  }

  /// Last page of the wird including the bid, as the prototype
  /// shows it ("293 ← 297").
  int get endPage => toPage + bidPages;
}

class UiNotificationItem {
  const UiNotificationItem({
    required this.id,
    required this.title,
    required this.detail,
    required this.time,
    required this.iconName,
    this.read = false,
  });

  final String id;
  final String title;
  final String detail;
  final String time;
  final String iconName;
  final bool read;
}

class UiLogEvent {
  const UiLogEvent({
    required this.id,
    required this.text,
    required this.dayLabel,
    required this.time,
    required this.type,
    required this.actor,
  });

  final String id;
  final String text;
  final String dayLabel;
  final String time;
  final String type;
  final String actor;
}

/// A report filed by a member against another member of the group.
///
/// The report has reporter, reported, reason, details and time —
/// the admin sees all of it in Admin Settings (Supervision tab)
/// and acts on it. It does NOT auto-delete, and the admin can ban
/// the member from the group (a banned member cannot return with
/// the same code or from the public list). A report stays inside its
/// group: nothing hands it to the app admin.
class GroupReport {
  const GroupReport({
    required this.reporter,
    required this.reported,
    required this.color,
    required this.reason,
    required this.details,
    required this.at,
    this.id = '',
    this.reportedId = '',
    this.reportedAvatarUrl,
  });

  /// The report's id — what the decision is recorded against. Empty only for a
  /// report that has not been persisted (the group screen's demo form); every
  /// report the admin screen reads comes from the server and has one.
  final String id;

  /// The reported member's id — what a remove/ban acts on. Empty for an
  /// unpersisted report, like [id].
  final String reportedId;

  /// The reported member's stored photo, when the row carried one — the same
  /// picture the roster shows.
  final String? reportedAvatarUrl;

  /// Who reported.
  final String reporter;

  /// Who was reported.
  final String reported;

  /// Avatar colour of the reported member.
  final Color color;

  /// e.g. "اسم مخالف".
  final String reason;

  final String details;

  /// e.g. "قبل ساعة".
  final String at;
}

/// One notification as the sheet renders it.
///
/// [title] and [body] are the server's own words (what the member was sent);
/// [kind], [time], [icon] and the tile colours are the app's presentation of
/// *which kind* it is and *when* it arrived. Nothing here is invented: the
/// mapper only maps.
class UiNotification {
  const UiNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.kind,
    required this.time,
    required this.icon,
    required this.tileBg,
    required this.tileFg,
    required this.tileBgDark,
    required this.tileFgDark,
    required this.unread,
    this.groupId,
    required this.type,
  });

  /// The row id, for marking it read.
  final int id;

  /// The headline the member was sent.
  final String title;

  /// The detail line the member was sent (may be empty).
  final String body;

  /// The kind pill's label.
  final String kind;

  /// When it arrived, relative to the server's Damascus now.
  final String time;

  final IconData icon;
  final Color tileBg;
  final Color tileFg;

  /// Dark-mode tile colours: a pale box on a dark card is unreadable, so each
  /// kind keeps its own dark tint (the prototype's rule).
  final Color tileBgDark;
  final Color tileFgDark;

  /// Whether the member has not read it yet.
  final bool unread;

  /// The group it is about, when it is about one.
  final String? groupId;

  /// The server's own kind for the row (``friend_finished``, ``penalty``…).
  ///
  /// The pill's label is presentation; this is the fact, and it is what decides
  /// where a tap goes.
  final String type;
}

/// What one day's points were made of, as «تفصيل نقاط اليوم» shows them.
///
/// Every number is the server's own (`my_stats`), including [total] — which is
/// why it is a field and not a sum computed here: the card must never claim a
/// total the ledger does not hold. The four parts are the ledger's own split of
/// a scored day.
class UiPointsBreakdown {
  /// Creates a breakdown.
  const UiPointsBreakdown({
    required this.wird,
    required this.speed,
    required this.mazayada,
    required this.attendance,
    required this.total,
  });

  /// The wird's own page points (1 a page, capped at 20).
  final int wird;

  /// The speed bonus: before 12:00 Damascus, and the day's first three.
  final int speed;

  /// The mazayada's own points (1 a page, no cap).
  final int mazayada;

  /// The flat 10 for finishing the day's wird.
  final int attendance;

  /// The day's total, as the ledger holds it.
  final int total;

  /// How much of the day came from reading — the wird's pages and the
  /// mazayada — as a fraction of the four parts (0 when there is nothing).
  double get readingShare {
    final parts = wird + speed + mazayada + attendance;
    if (parts <= 0) return 0;
    return (wird + mazayada) / parts;
  }
}
