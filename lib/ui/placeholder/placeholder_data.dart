import 'package:material_ui/material_ui.dart';

/// View models passed into the screens.
///
/// Every screen in this package takes its data through these plain
/// Dart models (constructor parameters) and reports user actions
/// through callbacks. The screens never read Supabase, never import
/// `data/`, and never invent a backend call.
///
/// HOW TO WIRE TO THE REAL APP (for OpenCode):
/// map each model from the repo's existing Riverpod providers
/// (groups, daily wird, completions, streaks, points, bids) in the
/// shell / parent widget, and pass the mapped models down. The
/// placeholder factory below is DEMO DATA ONLY — it exists so the
/// screens can be previewed and so the mapping is obvious. It must
/// never be shipped as real data.
///
/// No stage numbers, no backend changes, no new tables.
enum GroupPrivacy { public, privateByCode, privateByApproval }

enum MemberStatus { finished, notFinished, frozen }

/// One day in the "هذا الأسبوع" strip, exactly as the prototype
/// renders it: done (green check), frozen (blue snowflake),
/// missed (red x), none (before joining), today (dashed outline).
enum WeekDayState { done, frozen, missed, none, today }

enum BidStatus { finished, pending }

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
    this.streak = 0,
    this.pictureUrl,
    this.inviteCode = '482913',
    this.currentPage = 1,
    this.khatmahPercent = 0,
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

  /// Members who finished today's wird, and the group streak.
  final int doneCount;
  final int streak;
  final String? pictureUrl;
  final String inviteCode;
  final int currentPage;
  final double khatmahPercent;

  /// Demo state updates need a changed copy (e.g. doneCount +1
  /// when the user finishes the wird in that group).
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
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final MemberStatus status;

  /// Points earned TODAY (ranking, member rows, daily score).
  final int points;

  /// TOTAL (lifetime) points of this member — what the Statistics
  /// screen, the member sheet and the user's own profile show.
  /// Never today's points: [points] is today's, [totalPoints] is
  /// the whole balance. DEMO ONLY below; TODO(provider): map from
  /// the real points provider (lifetime total per user) and delete
  /// the demo values.
  final int totalPoints;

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

class TodayWird {
  const TodayWird({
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

  int get pageCount => toPage - fromPage + 1;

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

/// DEMO DATA ONLY — for previewing the screens.
/// Replace every call to this factory with a mapping from the real
/// Riverpod providers before release. Never ship this as real data.
class PlaceholderData {
  PlaceholderData._();

  /// The current (signed-in) user's display name, from the seed
  /// members list (the member flagged `isCurrentUser`).
  static String get currentUserName =>
      members.firstWhere((m) => m.isCurrentUser).name;

  /// The signed-in user's TOTAL (lifetime) points — what the
  /// Statistics screen and the user's own profile show. NOT
  /// today's points: [UiMember.points] is today's.
  /// DEMO ONLY (seed value from the member above);
  // TODO(provider): replace with the real lifetime-total points
  /// provider.
  static int get currentUserTotalPoints =>
      members.firstWhere((m) => m.isCurrentUser).totalPoints;

  /// DEMO DATA ONLY — values copied from the approved HTML
  /// prototype's seedDummy() (groups 1–3, membersAll colours).
  static const UiGroup groupA = UiGroup(
    id: 'g1',
    name: 'رفقة الختمة',
    memberCount: 8,
    doneCount: 5,
    pagesPerDay: 5,
    privacy: GroupPrivacy.privateByCode,
    iconName: 'users-round',
    color: Color(0xFF12705F),
    streak: 18,
    currentPage: 293,
    khatmahPercent: 0.49,
  );

  static const UiGroup groupB = UiGroup(
    id: 'g2',
    name: 'أصدقاء الفجر',
    memberCount: 6,
    doneCount: 5,
    pagesPerDay: 5,
    privacy: GroupPrivacy.public,
    iconName: 'sunrise',
    color: Color(0xFFC08A2E),
    colorEnd: Color(0xFF8A5E14),
    streak: 32,
    currentPage: 112,
    khatmahPercent: 0.19,
    // DEMO ONLY: distinct codes per group so join-by-code can tell
    // the groups apart (the shared default '482913' is group A's).
    inviteCode: '482914',
  );

  static const UiGroup groupC = UiGroup(
    id: 'g3',
    name: 'حلقة العائلة',
    memberCount: 5,
    doneCount: 3,
    pagesPerDay: 3,
    privacy: GroupPrivacy.privateByApproval,
    iconName: 'house',
    color: Color(0xFF2F6FA3),
    colorEnd: Color(0xFF1D4D78),
    streak: 9,
    currentPage: 562,
    khatmahPercent: 0.93,
    // DEMO ONLY: distinct code, see group B above.
    inviteCode: '482915',
  );

  /// The seed groups (HTML prototype `seedDummy()` groups 1–3).
  static const List<UiGroup> seedGroups = <UiGroup>[groupA, groupB, groupC];

  /// The groups the user has joined, LIVE: starts as [seedGroups]
  /// and changes when the user joins / creates / leaves a group in
  /// the demo ([DemoGroupsStore]). The AppShell red dot, the Today
  /// groups card and the group switcher all read this getter, so a
  /// join / leave / finish is reflected everywhere at once.
  // TODO(provider): replace with the real joined-groups provider.
  static List<UiGroup> get groups => DemoGroupsStore.groups;

  static const List<UiMember> members = <UiMember>[
    UiMember(
      id: 'm1',
      name: 'حسن المحمد',
      status: MemberStatus.notFinished,
      points: 0,
      totalPoints: 2460,
      streak: 24,
      speed: 6.2,
      color: Color(0xFF12A37F),
      isCurrentUser: true,
    ),
    UiMember(
      id: 'm2',
      name: 'أحمد الخطيب',
      status: MemberStatus.finished,
      points: 140,
      totalPoints: 3120,
      streak: 41,
      finishedAt: '07:12 ص',
      speed: 6.2,
      bidPages: 2,
      bidFinished: true,
      color: Color(0xFF0B6B52),
    ),
    UiMember(
      id: 'm3',
      name: 'عمر فاروق',
      status: MemberStatus.notFinished,
      points: 0,
      totalPoints: 480,
      streak: 6,
      speed: 24,
      bidPages: 6,
      color: Color(0xFF6D5A8F),
    ),
    UiMember(
      id: 'm4',
      name: 'خالد وليد',
      status: MemberStatus.finished,
      points: 70,
      totalPoints: 890,
      streak: 9,
      finishedAt: '08:03 ص',
      speed: 12.5,
      color: Color(0xFFA34A6B),
    ),
    UiMember(
      id: 'm5',
      name: 'يوسف ناصر',
      status: MemberStatus.finished,
      points: 130,
      totalPoints: 1450,
      streak: 12,
      finishedAt: '09:05 ص',
      speed: 9.1,
      bidPages: 4,
      bidFinished: true,
      color: Color(0xFF0E7490),
    ),
    UiMember(
      id: 'm6',
      name: 'بلال حسن',
      status: MemberStatus.notFinished,
      points: 0,
      totalPoints: 310,
      streak: 3,
      speed: 24,
      bidPages: 3,
      color: Color(0xFFB45309),
    ),
  ];

  static TodayWird today({UiGroup? group}) {
    final g = group ?? groupA;
    // Per-group demo values, copied from the HTML prototype seed.
    switch (g.id) {
      case 'g2':
        return TodayWird(
          group: g,
          fromPage: 112,
          toPage: 116,
          surahName: 'سورة المائدة',
          personalStreak: 24,
          groupStreak: 32,
          finished: true,
          weekDays: const <bool>[true, true, true, true, true, true, true],
          weekStates: const <WeekDayState>[
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
          ],
          notFinished: <UiMember>[members[5]],
          bidders: <UiBidder>[
            UiBidder(
              member: members[0],
              extraPages: 2,
              status: BidStatus.finished,
            ),
          ],
          bidPages: 2,
          bidAwarded: 2,
        );
      case 'g3':
        return TodayWird(
          group: g,
          fromPage: 562,
          toPage: 564,
          surahName: 'سورة الملك',
          personalStreak: 24,
          groupStreak: 9,
          finished: false,
          weekDays: const <bool>[true, true, false, true, true, true, false],
          weekStates: const <WeekDayState>[
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.missed,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.today,
          ],
          notFinished: <UiMember>[members[0], members[2]],
          bidders: const <UiBidder>[],
          pointsEarned: 60,
        );
      case 'g1':
      default:
        return TodayWird(
          group: g,
          fromPage: 293,
          toPage: 297,
          surahName: 'سورة الكهف',
          personalStreak: 24,
          groupStreak: 18,
          finished: false,
          weekDays: const <bool>[true, true, true, true, false, true, false],
          weekStates: const <WeekDayState>[
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.done,
            WeekDayState.frozen,
            WeekDayState.done,
            WeekDayState.today,
          ],
          // Pending in the prototype's order: you, then عمر, بلال.
          notFinished: <UiMember>[members[0], members[2], members[5]],
          bidders: <UiBidder>[
            UiBidder(
              member: members[1],
              extraPages: 2,
              status: BidStatus.finished,
            ),
            UiBidder(
              member: members[4],
              extraPages: 4,
              status: BidStatus.finished,
            ),
          ],
          freezeCount: 2,
        );
    }
  }

  /// One comprehensive ranking criterion — internal only, never
  /// explained in the UI. Exactly the HTML prototype's `rankScore`:
  /// finishers first, then points, pages, finished bids and a
  /// speed bonus, all scaled by the period multiplier, plus a
  /// capped streak bonus. Ties break by name.
  static double rankScore(UiRankingEntry entry, double mult) {
    final m = entry.member;
    final done = m.status == MemberStatus.finished;
    final completedBid = m.bidFinished ? (m.bidPages ?? 0) : 0;
    final speedBonus = done
        ? (60 - m.speed * 2.5).clamp(0, double.infinity)
        : 0;
    final middle =
        entry.points * 2 +
        entry.pagesRead * 15 +
        completedBid * 25 +
        speedBonus;
    final streak = m.streak < 60 ? m.streak : 60;
    return (done ? 1000 : 0) + middle * mult + streak * 2;
  }

  /// Entries sorted by [rankScore] for the given period multiplier
  /// (1 = day, 6 = week, 24 = month), with ranks reassigned 1..n.
  static List<UiRankingEntry> sortedRanking(
    List<UiRankingEntry> entries,
    double mult,
  ) {
    final sorted = List<UiRankingEntry>.of(entries)
      ..sort((a, b) {
        final byScore = rankScore(b, mult).compareTo(rankScore(a, mult));
        return byScore != 0 ? byScore : a.member.name.compareTo(b.member.name);
      });
    return <UiRankingEntry>[
      for (int i = 0; i < sorted.length; i++)
        UiRankingEntry(
          rank: i + 1,
          member: sorted[i].member,
          points: sorted[i].points,
          pagesRead: sorted[i].pagesRead,
          finishedAt: sorted[i].finishedAt,
          isCurrentUser: sorted[i].isCurrentUser,
        ),
    ];
  }

  /// The general (global) ranking, copied from the HTML prototype's
  /// `ranking` seed: eight people, full names, the two who are not
  /// group members included. Sorted by [rankScore] like the HTML.
  static List<UiRankingEntry> rankingGeneral(double mult) {
    const people = <UiMember>[
      UiMember(
        id: 'r1',
        name: 'أحمد الخطيب',
        status: MemberStatus.finished,
        points: 140,
        totalPoints: 3120,
        streak: 41,
        finishedAt: '07:12 ص',
        bidPages: 2,
        bidFinished: true,
        color: Color(0xFF0B6B52),
        speed: 6.2,
      ),
      UiMember(
        id: 'r2',
        name: 'حسن المحمد',
        status: MemberStatus.finished,
        points: 120,
        totalPoints: 2460,
        streak: 24,
        finishedAt: '09:05 ص',
        bidPages: 2,
        bidFinished: true,
        color: Color(0xFF12A37F),
        speed: 6.2,
        isCurrentUser: true,
      ),
      UiMember(
        id: 'r3',
        name: 'محمد سامر',
        status: MemberStatus.finished,
        points: 120,
        totalPoints: 1980,
        streak: 18,
        finishedAt: '07:40 ص',
        bidPages: 1,
        bidFinished: true,
        color: Color(0xFFB8892E),
        speed: 7.7,
      ),
      UiMember(
        id: 'r4',
        name: 'يوسف ناصر',
        status: MemberStatus.finished,
        points: 130,
        totalPoints: 1450,
        streak: 12,
        finishedAt: '09:05 ص',
        bidPages: 4,
        bidFinished: true,
        color: Color(0xFF0E7490),
        speed: 9.1,
      ),
      UiMember(
        id: 'r5',
        name: 'خالد وليد',
        status: MemberStatus.finished,
        points: 70,
        totalPoints: 890,
        streak: 9,
        finishedAt: '08:03 ص',
        color: Color(0xFFA34A6B),
        speed: 12.5,
      ),
      UiMember(
        id: 'r6',
        name: 'سارة العلي',
        status: MemberStatus.finished,
        points: 60,
        totalPoints: 720,
        streak: 15,
        finishedAt: '09:05 ص',
        bidPages: 2,
        color: Color(0xFF7C5CBF),
        speed: 10,
      ),
      UiMember(
        id: 'r7',
        name: 'عمر فاروق',
        status: MemberStatus.notFinished,
        points: 0,
        totalPoints: 480,
        streak: 6,
        bidPages: 6,
        color: Color(0xFF6D5A8F),
        speed: 24,
      ),
      UiMember(
        id: 'r8',
        name: 'بلال حسن',
        status: MemberStatus.notFinished,
        points: 0,
        totalPoints: 310,
        streak: 3,
        bidPages: 3,
        color: Color(0xFFB45309),
        speed: 24,
      ),
    ];
    const pages = <int>[7, 7, 6, 9, 3, 3, 0, 0];
    final entries = <UiRankingEntry>[
      for (int i = 0; i < people.length; i++)
        UiRankingEntry(
          rank: i + 1,
          member: people[i],
          points: people[i].points,
          pagesRead: pages[i],
          finishedAt: people[i].finishedAt,
          isCurrentUser: people[i].isCurrentUser,
        ),
    ];
    return sortedRanking(entries, mult);
  }

  static List<UiRankingEntry> ranking({bool currentUserFirst = false}) {
    // Pages read today per member (HTML membersAll `pages`): a
    // finisher's base 5 pages plus finished bid pages; unfinished
    // members read 0. Used only by [rankScore].
    const pages = <String, int>{'m2': 7, 'm5': 9, 'm4': 3};
    final entries = <UiRankingEntry>[
      for (int i = 0; i < members.length; i++)
        UiRankingEntry(
          rank: i + 1,
          member: members[i],
          points: members[i].points,
          pagesRead: members[i].status == MemberStatus.finished
              ? (pages[members[i].id] ??
                    (members[i].bidPages == null
                        ? 5
                        : 5 + members[i].bidPages!))
              : 0,
          finishedAt: members[i].finishedAt,
          isCurrentUser: members[i].isCurrentUser,
        ),
    ];
    if (currentUserFirst) {
      entries.sort((a, b) => a.isCurrentUser ? -1 : 1);
    }
    return entries;
  }

  static const List<UiNotificationItem> notifications = <UiNotificationItem>[
    UiNotificationItem(
      id: 'n1',
      title: 'ورد اليوم',
      detail: 'صفحات 41 ← 45 من سورة إبراهيم بانتظارك',
      time: '06:00 ص',
      iconName: 'book',
    ),
    UiNotificationItem(
      id: 'n2',
      title: 'أحمد الخطيب أنهى ورده',
      detail: 'أحمد الخطيب أنهى ورد اليوم في رفقة الختمة',
      time: '08:03 ص',
      iconName: 'check',
    ),
    UiNotificationItem(
      id: 'n3',
      title: 'خالد وليد زايد بـ 10 صفحات',
      detail: 'زايد خالد وليد بـ 10 صفحات إضافية اليوم',
      time: '09:20 ص',
      iconName: 'plus',
      read: true,
    ),
  ];

  static const List<UiLogEvent> logEvents = <UiLogEvent>[
    UiLogEvent(
      id: 'l1',
      text: 'انضم أحمد الخطيب إلى المجموعة',
      dayLabel: 'اليوم',
      time: '08:00 ص',
      type: 'join',
      actor: 'أحمد الخطيب',
    ),
    UiLogEvent(
      id: 'l2',
      text: 'غيّر المشرف عدد الصفحات إلى 5',
      dayLabel: 'اليوم',
      time: '07:30 ص',
      type: 'edit',
      actor: 'حسن المحمد',
    ),
    UiLogEvent(
      id: 'l3',
      text: 'استخدم يوسف التجميد',
      dayLabel: 'أمس',
      time: '10:15 م',
      type: 'freeze',
      actor: 'يوسف',
    ),
    UiLogEvent(
      id: 'l4',
      text: 'غادر عمر المجموعة',
      dayLabel: 'أمس',
      time: '06:40 م',
      type: 'leave',
      actor: 'عمر',
    ),
  ];
}

/// A report filed by a member against another member of the group.
///
/// The report has reporter, reported, reason, details and time —
/// the admin sees all of it in Admin Settings (Supervision tab)
/// and acts on it. It does NOT auto-delete, and the admin can ban
/// the member from the group (a banned member cannot return with
/// the same code or from the public list). The admin can also send
/// the report to app support, because it may lead to banning the
/// user from the WHOLE app, not just the group.
class GroupReport {
  const GroupReport({
    required this.reporter,
    required this.reported,
    required this.color,
    required this.reason,
    required this.details,
    required this.at,
    this.sentToSupport = false,
  });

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

  /// True once the admin sent this report to app support.
  final bool sentToSupport;

  GroupReport copyWith({bool? sentToSupport}) => GroupReport(
    reporter: reporter,
    reported: reported,
    color: color,
    reason: reason,
    details: details,
    at: at,
    sentToSupport: sentToSupport ?? this.sentToSupport,
  );
}

/// DEMO ONLY in-memory store for group reports, shared by the
/// Group screen (filing a report from a member sheet) and Admin
/// Settings (the admin's Reports list in the Supervision tab), so
/// a report filed in one screen appears in the other.
///
/// Replace with the real provider + backend before release: the
/// report system exists in the backend, and sending a report to
/// support may lead to banning the user from the whole app.
class GroupReportsStore {
  GroupReportsStore._();

  static final List<GroupReport> _reports = <GroupReport>[
    const GroupReport(
      reporter: 'أحمد الخطيب',
      reported: 'عمر فاروق',
      color: Color(0xFF2F6FA3),
      reason: 'اسم مخالف',
      details: 'غيّر اسمه إلى اسم غير لائق داخل المجموعة.',
      at: 'قبل ساعة',
    ),
    const GroupReport(
      reporter: 'يوسف ناصر',
      reported: 'خالد وليد',
      color: Color(0xFFB5651D),
      reason: 'إزعاج الأعضاء',
      details: 'يرسل رسائل كثيرة خارج وقت الورد ويزعج الأعضاء.',
      at: 'أمس',
    ),
  ];

  static List<GroupReport> get reports =>
      List<GroupReport>.unmodifiable(_reports);

  static void add(GroupReport report) {
    _reports.insert(0, report);
  }

  static void remove(GroupReport report) {
    _reports.remove(report);
  }

  /// Mark a report as sent to app support (kept in the list, with
  /// a "sent to support" badge, so the admin sees its state).
  static void markSentToSupport(GroupReport report) {
    final index = _reports.indexOf(report);
    if (index >= 0) {
      _reports[index] = report.copyWith(sentToSupport: true);
    }
  }

  /// Tests only: restore the seed reports.
  static void reset() {
    _reports
      ..clear()
      ..addAll(<GroupReport>[
        const GroupReport(
          reporter: 'أحمد الخطيب',
          reported: 'عمر فاروق',
          color: Color(0xFF2F6FA3),
          reason: 'اسم مخالف',
          details: 'غيّر اسمه إلى اسم غير لائق داخل المجموعة.',
          at: 'قبل ساعة',
        ),
        const GroupReport(
          reporter: 'يوسف ناصر',
          reported: 'خالد وليد',
          color: Color(0xFFB5651D),
          reason: 'إزعاج الأعضاء',
          details: 'يرسل رسائل كثيرة خارج وقت الورد ويزعج الأعضاء.',
          at: 'أمس',
        ),
      ]);
  }
}

/// DEMO ONLY shared in-memory state for the Track B state updates.
///
/// The screens in this package are stateless about the backend:
/// each one keeps its own local state, so a finish on Today never
/// reached the Groups card, the red dot, or the Group screen, and
/// a join never added the group anywhere. These tiny stores are the
/// demo stand-in for the real providers: every screen reads and
/// writes them, so one action updates every surface that reads it
/// (Today groups card, AppShell red dot via [PlaceholderData.groups],
/// Group screen, Group Log).
///
// TODO(provider): delete this whole section and replace every
/// read/write with the real Riverpod providers (joined groups,
/// daily wird progress, group settings, group log, notifications).
/// Nothing here may be shipped as real data.
class DemoGroupsStore {
  DemoGroupsStore._();

  static List<UiGroup> _groups = List<UiGroup>.of(PlaceholderData.seedGroups);

  /// The id of the group shown on Today ("today-group").
  static String todayGroupId = PlaceholderData.groupA.id;

  static List<UiGroup> get groups => List<UiGroup>.unmodifiable(_groups);

  static bool isJoined(String groupId) => _groups.any((g) => g.id == groupId);

  static UiGroup? groupById(String groupId) {
    for (final g in _groups) {
      if (g.id == groupId) return g;
    }
    return null;
  }

  /// A seed group (joined or not) whose invite code matches [code]
  /// (case-insensitive, dashes ignored). Group A also answers to
  /// its HTML share code `KHATWA-4821`.
  static UiGroup? seedGroupByCode(String code) {
    final norm = code.toUpperCase().replaceAll('-', '');
    for (final g in PlaceholderData.seedGroups) {
      if (g.inviteCode.toUpperCase().replaceAll('-', '') == norm) {
        return g;
      }
      if (g.id == PlaceholderData.groupA.id && norm == 'KHATWA4821') {
        return g;
      }
    }
    return null;
  }

  /// Adds [group] to the joined list and makes it the today-group.
  /// Returns false when the user is already a member (guard:
  /// "أنت عضو فيها أصلاً").
  static bool addGroup(UiGroup group) {
    if (isJoined(group.id)) return false;
    _groups.add(group);
    todayGroupId = group.id;
    return true;
  }

  static void removeGroup(String groupId) {
    _groups.removeWhere((g) => g.id == groupId);
    if (todayGroupId == groupId) {
      todayGroupId = _groups.isNotEmpty ? _groups.first.id : '';
    }
  }

  /// doneCount +[delta] for one group (finish +1, undo −1),
  /// clamped to 0..memberCount. This is what the Today groups card
  /// ("5/8 أنهوا") and the AppShell Today red dot read.
  static void bumpDone(String groupId, int delta) {
    final i = _groups.indexWhere((g) => g.id == groupId);
    if (i < 0) return;
    final g = _groups[i];
    _groups[i] = g.copyWith(
      doneCount: (g.doneCount + delta).clamp(0, g.memberCount),
    );
  }

  /// Tests only: restore the seed groups and today-group.
  static void reset() {
    _groups = List<UiGroup>.of(PlaceholderData.seedGroups);
    todayGroupId = PlaceholderData.groupA.id;
  }
}

/// Today's progress in one group, shared by the Today screen and
/// the Group screen so a finish / bid / freeze in one is seen in
/// the other. Freeze *points* stay local to each screen (their
/// seeds differ: Today 55, Group 40); only the freeze *count* and
/// the used flag are shared here.
class DemoWirdProgress {
  const DemoWirdProgress({
    required this.finished,
    required this.freezeCount,
    required this.freezeUsed,
    required this.bidPages,
    required this.bidAwarded,
  });

  final bool finished;
  final int freezeCount;
  final bool freezeUsed;
  final int bidPages;
  final int bidAwarded;

  DemoWirdProgress copyWith({
    bool? finished,
    int? freezeCount,
    bool? freezeUsed,
    int? bidPages,
    int? bidAwarded,
  }) {
    return DemoWirdProgress(
      finished: finished ?? this.finished,
      freezeCount: freezeCount ?? this.freezeCount,
      freezeUsed: freezeUsed ?? this.freezeUsed,
      bidPages: bidPages ?? this.bidPages,
      bidAwarded: bidAwarded ?? this.bidAwarded,
    );
  }
}

class DemoWirdStore {
  DemoWirdStore._();

  static final Map<String, DemoWirdProgress> _byGroup =
      <String, DemoWirdProgress>{};

  static DemoWirdProgress? progressFor(String groupId) => _byGroup[groupId];

  static void put(String groupId, DemoWirdProgress progress) {
    _byGroup[groupId] = progress;
  }

  /// Tests only.
  static void reset() => _byGroup.clear();
}

/// The admin kill-switches (Admin Settings → "قواعد المجموعة":
/// المزايدة / تشجيع الأعضاء / تجميد السلسلة / إظهار ترتيب
/// المجموعة), read by the Group screen. They live here — not in
/// Admin Settings' local state — so the Group screen can actually
/// check them.
///
// TODO(provider): Admin Settings (admin_settings_screen.dart,
/// owned by another track) must write to this store when its
/// toggles change, and the real provider must own these flags.
/// Until then the toggles only change Admin Settings' local state
/// and the Group screen keeps reading the defaults (all on).
class GroupSettings {
  const GroupSettings({
    this.freezeOn = true,
    this.biddingOn = true,
    this.encourageOn = true,
    this.rankVisible = true,
  });

  final bool freezeOn;
  final bool biddingOn;
  final bool encourageOn;
  final bool rankVisible;

  GroupSettings copyWith({
    bool? freezeOn,
    bool? biddingOn,
    bool? encourageOn,
    bool? rankVisible,
  }) {
    return GroupSettings(
      freezeOn: freezeOn ?? this.freezeOn,
      biddingOn: biddingOn ?? this.biddingOn,
      encourageOn: encourageOn ?? this.encourageOn,
      rankVisible: rankVisible ?? this.rankVisible,
    );
  }
}

class GroupSettingsStore {
  GroupSettingsStore._();

  static final Map<String, GroupSettings> _settings = <String, GroupSettings>{};

  /// DEMO admin flag: the signed-in user administers group A
  /// ("رفقة الختمة") only. This is a demo stand-in, NOT a check.
  // TODO(provider): replace with the real check —
  /// `group.adminId == currentUser.id` (or the membership role)
  /// from the groups provider — and delete [_adminGroupIds].
  static final Set<String> _adminGroupIds = <String>{PlaceholderData.groupA.id};

  static bool isAdmin(String groupId) => _adminGroupIds.contains(groupId);

  static void setAdmin(String groupId, bool value) {
    if (value) {
      _adminGroupIds.add(groupId);
    } else {
      _adminGroupIds.remove(groupId);
    }
  }

  static GroupSettings settingsFor(String groupId) =>
      _settings[groupId] ?? const GroupSettings();

  static void update(String groupId, GroupSettings settings) {
    _settings[groupId] = settings;
  }

  /// Tests only.
  static void reset() {
    _settings.clear();
    _adminGroupIds
      ..clear()
      ..add(PlaceholderData.groupA.id);
  }
}

/// Group-log events go through the SHARED GroupLogStore in
/// `lib/ui/screens/group_log/group_log_screen.dart`
/// (`add(title:, sub:, type:)`), which the Group Log sheet already
/// reads — do not add a second log store here. The screens in this
/// track call that store directly (finish / bid / freeze / join /
/// leave / encourage), so new events appear in the log at once.
// TODO(provider): replace those calls with the real provider.
/// DEMO ONLY unread-notifications count for the Today bell badge.
///
/// `NotificationsScreen` (notifications_screen.dart) writes here via
/// [markAllRead] / [markOneRead] when an item is tapped or
/// "تعليم الكل كمقروء" is pressed; the Today screen reads
/// [unreadCount] and rebuilds from it, so the badge stays in sync.
class NotificationsStore {
  NotificationsStore._();

  /// Seed: the notifications sheet's demo list has 3 unread items.
  static final ValueNotifier<int> unreadCount = ValueNotifier<int>(3);

  static void markAllRead() => unreadCount.value = 0;

  static void markOneRead() {
    if (unreadCount.value > 0) unreadCount.value--;
  }

  /// Tests only.
  static void reset() => unreadCount.value = 3;
}

/// DEMO ONLY session scope for the stores above.
///
/// The stores are static so the screens share one demo state
/// within an app session — but statics also survive across
/// `testWidgets` in one file, so a finish / join in one test
/// would leak into the next test's fresh pump. Each demo screen
/// therefore mounts on init and dismounts on dispose; when the
/// last demo screen goes away (app closed, or a test's teardown)
/// every store resets to its seed. While the app is alive the
/// shell keeps all four tabs mounted, so the count never reaches
/// zero mid-session and nothing is lost on navigation.
class DemoSession {
  DemoSession._();

  static int _liveScreens = 0;

  static void screenMounted() {
    _liveScreens++;
  }

  static void screenDisposed() {
    if (_liveScreens > 0) _liveScreens--;
    if (_liveScreens == 0) {
      DemoGroupsStore.reset();
      DemoWirdStore.reset();
      GroupSettingsStore.reset();
      NotificationsStore.reset();
      // NOTE: the shared GroupLogStore (group_log_screen.dart)
      // is NOT reset here — placeholder_data cannot import it
      // (import cycle). Its own reset() exists for tests.
    }
  }
}
