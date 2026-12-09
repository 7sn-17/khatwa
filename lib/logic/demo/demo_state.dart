// Arabic UI copy and long layout expressions exceed 80 columns by design,
// and closure parameter types are inferred from the provider types.
// ignore_for_file: lines_longer_than_80_chars, avoid_types_on_closure_parameters, cascade_invocations
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'demo_state.g.dart';

// Placeholder data for the design build.
//
// The prototype in `design_reference/` ships sample groups, members and points
// so every screen can be seen exactly as designed. This holds that sample
// state, behind one provider, so the screens stay logic-driven: when the real
// Supabase repositories land, only this file changes — no widget reads a
// literal.

/// One group as the design shows it.
class DemoGroup {
  /// Creates a group.
  DemoGroup({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.members,
    required this.doneCount,
    required this.from,
    required this.to,
    required this.surah,
    required this.streak,
    required this.khatmah,
    required this.points,
    required this.inviteCode,
    required this.desc,
    this.done = false,
    this.doneAt,
    this.bid = 0,
    this.bidAwarded = 0,
    this.freeze = 0,
    this.freezePts = 0,
    this.freezeUsed = false,
    this.admin = false,
    this.public = false,
    this.week = const <String>['ok', 'ok', 'ok', 'ok', 'ok', 'ok'],
  });

  /// Stable id.
  final int id;

  /// Display name.
  final String name;

  /// Lucide name key (see `demoIcon`).
  final String icon;

  /// Tile gradient index.
  final int color;

  /// Member count.
  int members;

  /// Members who finished today.
  int doneCount;

  /// First page of today's wird.
  int from;

  /// Last page of today's wird (before any bid).
  int to;

  /// Surah the wird opens in.
  final String surah;

  /// Group streak in days.
  final int streak;

  /// Khatmah progress 0–100.
  final int khatmah;

  /// Points for finishing.
  final int points;

  /// Invite code.
  final String inviteCode;

  /// Description.
  final String desc;

  /// Whether I finished today.
  bool done;

  /// When I finished.
  String? doneAt;

  /// Extra pages I bid today.
  int bid;

  /// Bid pages already finished.
  int bidAwarded;

  /// Freezes available in this group.
  int freeze;

  /// Freeze points toward the next one.
  int freezePts;

  /// Whether today is protected by a freeze.
  bool freezeUsed;

  /// Whether I administer this group.
  bool admin;

  /// Whether the group is discoverable.
  final bool public;

  /// The last six days, then today.
  final List<String> week;

  /// Pages in today's wird (wird + bid).
  int get pages => to - from + 1;

  /// Pages left in the bid.
  int get pendingBid => bid - bidAwarded;
}

/// One member of a group.
class DemoMember {
  /// Creates a member.
  const DemoMember({
    required this.name,
    required this.done,
    required this.at,
    required this.color,
    required this.points,
    required this.streak,
    required this.pages,
    this.bid = 0,
    this.bidDone = false,
    this.role = 'عضو',
    this.me = false,
  });

  /// Display name.
  final String name;

  /// Finished today.
  final bool done;

  /// Status line ("أنهى 6:12 صباحًا").
  final String at;

  /// Avatar colour.
  final int color;

  /// Today's points.
  final int points;

  /// Streak in days.
  final int streak;

  /// Pages read today.
  final int pages;

  /// Bid pages.
  final int bid;

  /// Whether the bid was finished.
  final bool bidDone;

  /// Role label.
  final String role;

  /// Whether this is me.
  final bool me;
}

/// One notification.
class DemoNotification {
  /// Creates a notification.
  DemoNotification({
    required this.icon,
    required this.title,
    required this.time,
    this.unread = true,
  });

  /// Lucide name key.
  final String icon;

  /// Body.
  final String title;

  /// When.
  final String time;

  /// Unread flag.
  bool unread;
}

/// A discoverable public group.
class DemoPublicGroup {
  /// Creates a public group entry.
  const DemoPublicGroup({
    required this.name,
    required this.members,
    required this.pages,
    required this.icon,
    required this.color,
  });

  /// Name.
  final String name;

  /// Member count.
  final int members;

  /// Daily pages.
  final int pages;

  /// Lucide name key.
  final String icon;

  /// Tile gradient index.
  final int color;
}

/// The whole sample state.
class DemoState {
  /// Creates the state.
  DemoState({
    required this.groups,
    required this.members,
    required this.notifications,
    required this.publicGroups,
    required this.streak,
    required this.pagesRead,
    required this.pointsToday,
    required this.freezes,
    required this.selectedGroupId,
    this.encouraged = const <String>{},
    this.lastReadSurah = 'سورة الكهف',
    this.lastReadPage = 293,
    this.privacy = 'groups',
    this.version = 0,
  });

  /// All my groups.
  final List<DemoGroup> groups;

  /// Members of the demo group.
  final List<DemoMember> members;

  /// Notifications.
  final List<DemoNotification> notifications;

  /// Public groups to discover.
  final List<DemoPublicGroup> publicGroups;

  /// My personal streak.
  int streak;

  /// Pages I have read in total.
  int pagesRead;

  /// Points earned today.
  int pointsToday;

  /// Personal freezes.
  int freezes;

  /// Which group the Today card shows.
  int selectedGroupId;

  /// Members I already encouraged.
  final Set<String> encouraged;

  /// Last opened surah.
  String lastReadSurah;

  /// Last opened page.
  int lastReadPage;

  /// Who sees my progress.
  String privacy;

  /// Bumped on every change so watchers rebuild.
  final int version;

  /// The selected group (or the first one).
  DemoGroup? get selected {
    if (groups.isEmpty) return null;
    for (final group in groups) {
      if (group.id == selectedGroupId) return group;
    }
    return groups.first;
  }

  /// A copy that shares the mutable collections but carries a new version.
  DemoState bump() => DemoState(
    groups: groups,
    members: members,
    notifications: notifications,
    publicGroups: publicGroups,
    streak: streak,
    pagesRead: pagesRead,
    pointsToday: pointsToday,
    freezes: freezes,
    selectedGroupId: selectedGroupId,
    encouraged: encouraged,
    lastReadSurah: lastReadSurah,
    lastReadPage: lastReadPage,
    privacy: privacy,
    version: version + 1,
  );
}

/// Holds and mutates the sample state.
@riverpod
class DemoController extends _$DemoController {
  @override
  DemoState build() => DemoState(
    groups: <DemoGroup>[
      DemoGroup(
        id: 1,
        name: 'رفقة الختمة',
        icon: 'users',
        color: 0,
        members: 8,
        doneCount: 5,
        from: 293,
        to: 297,
        surah: 'سورة الكهف',
        streak: 18,
        khatmah: 49,
        points: 100,
        inviteCode: 'KHATWA-4821',
        desc: 'رفقة ثابتة على ورد يومي، نشجّع بعضنا كل صباح.',
        freeze: 2,
        freezePts: 40,
        admin: true,
      ),
      DemoGroup(
        id: 2,
        name: 'أصدقاء الفجر',
        icon: 'sunrise',
        color: 1,
        members: 6,
        doneCount: 6,
        from: 112,
        to: 116,
        surah: 'سورة المائدة',
        streak: 32,
        khatmah: 19,
        points: 100,
        inviteCode: 'KHATWA-7315',
        desc: 'ورد بعد الفجر، خمس صفحات كل يوم.',
        done: true,
        doneAt: '6:45 صباحًا',
        bid: 2,
        bidAwarded: 2,
        week: <String>['ok', 'ok', 'ok', 'ok', 'ok', 'ok'],
      ),
      DemoGroup(
        id: 3,
        name: 'حلقة العائلة',
        icon: 'house',
        color: 2,
        members: 5,
        doneCount: 3,
        from: 562,
        to: 564,
        surah: 'سورة الملك',
        streak: 9,
        khatmah: 93,
        points: 60,
        inviteCode: 'KHATWA-2094',
        desc: 'حلقة العائلة على ثلاث صفحات كل يوم.',
        freezePts: 30,
        week: <String>['ok', 'ok', 'bad', 'ok', 'ok', 'ok'],
      ),
    ],
    members: const <DemoMember>[
      DemoMember(
        name: 'أحمد الخطيب',
        done: true,
        at: 'أنهى 6:12 صباحًا',
        color: 0,
        points: 140,
        streak: 41,
        pages: 7,
        bid: 2,
        bidDone: true,
      ),
      DemoMember(
        name: 'حسن المحمد',
        done: false,
        at: 'لم يُنهِ بعد',
        color: 1,
        points: 0,
        streak: 24,
        pages: 0,
        role: 'مشرف',
        me: true,
      ),
      DemoMember(
        name: 'محمد سامر',
        done: true,
        at: 'أنهى 7:40 صباحًا',
        color: 2,
        points: 120,
        streak: 18,
        pages: 6,
        bid: 1,
        bidDone: true,
      ),
      DemoMember(
        name: 'يوسف ناصر',
        done: true,
        at: 'أنهى 9:05 صباحًا',
        color: 3,
        points: 130,
        streak: 12,
        pages: 9,
        bid: 4,
        bidDone: true,
      ),
      DemoMember(
        name: 'عمر فاروق',
        done: false,
        at: 'لم يُنهِ بعد',
        color: 4,
        points: 0,
        streak: 6,
        pages: 0,
        bid: 6,
      ),
      DemoMember(
        name: 'خالد وليد',
        done: true,
        at: 'أنهى 12:30 ظهرًا',
        color: 5,
        points: 70,
        streak: 9,
        pages: 3,
      ),
      DemoMember(
        name: 'بلال حسن',
        done: false,
        at: 'لم يُنهِ بعد',
        color: 6,
        points: 0,
        streak: 3,
        pages: 0,
        bid: 3,
      ),
      DemoMember(
        name: 'سامي رامي',
        done: true,
        at: 'أنهى 3:15 عصرًا',
        color: 7,
        points: 110,
        streak: 14,
        pages: 8,
        bid: 3,
        bidDone: true,
      ),
    ],
    notifications: <DemoNotification>[
      DemoNotification(
        icon: 'check',
        title: 'أنهى أحمد الخطيب ورده في «رفقة الختمة»',
        time: 'قبل ساعة',
      ),
      DemoNotification(
        icon: 'gavel',
        title: 'زايد يوسف ناصر +4 صفحات وأنهى مزايدته',
        time: 'قبل ساعتين',
      ),
      DemoNotification(
        icon: 'flame',
        title: 'سلسلتك 24 يوماً — ورد «رفقة الختمة» بانتظارك اليوم',
        time: '6 صباحًا',
      ),
      DemoNotification(
        icon: 'clock',
        title: 'تذكير: ورد «حلقة العائلة» لم يُنهَ بعد',
        time: 'أمس',
        unread: false,
      ),
    ],
    publicGroups: const <DemoPublicGroup>[
      DemoPublicGroup(
        name: 'ختمة رمضان',
        members: 124,
        pages: 10,
        icon: 'moon',
        color: 1,
      ),
      DemoPublicGroup(
        name: 'صفحة كل يوم',
        members: 58,
        pages: 1,
        icon: 'bookOpen',
        color: 2,
      ),
      DemoPublicGroup(
        name: 'رفقة الفجر',
        members: 37,
        pages: 3,
        icon: 'sunrise',
        color: 0,
      ),
      DemoPublicGroup(
        name: 'ختمة في شهرين',
        members: 86,
        pages: 5,
        icon: 'usersRound',
        color: 3,
      ),
    ],
    streak: 24,
    pagesRead: 486,
    pointsToday: 120,
    freezes: 0,
    selectedGroupId: 1,
  );

  /// Selects the group shown on Today.
  void selectGroup(int id) {
    state.selectedGroupId = id;
    state = state.bump();
  }

  /// Switches the group shown on Today to the next unfinished one.
  void finish(int id) {
    final group = _group(id);
    if (group == null || group.done) return;
    group.done = true;
    group.doneCount = (group.doneCount + 1).clamp(0, group.members);
    group.doneAt = '8:10 صباحًا';
    final pending = group.pendingBid;
    group.bidAwarded = group.bid;
    state.pointsToday += group.points + pending * 10;
    state.pagesRead += group.pages + pending;
    state.streak += 1;
    group.freezePts += 10;
    if (group.freezePts >= 70) {
      group.freezePts -= 70;
      group.freeze += 1;
    }
    state = state.bump();
  }

  /// Undoes today's finish.
  void undo(int id) {
    final group = _group(id);
    if (group == null || !group.done) return;
    state.pointsToday -= group.points + group.bidAwarded * 10;
    state.pagesRead -= group.pages + group.bidAwarded;
    group.done = false;
    group.doneAt = null;
    group.doneCount = (group.doneCount - 1).clamp(0, group.members);
    group.bidAwarded = 0;
    state.streak = (state.streak - 1).clamp(0, 9999);
    state = state.bump();
  }

  /// Sets the bid for a group.
  void setBid(int id, int pages) {
    final group = _group(id);
    if (group == null) return;
    group.bid = pages.clamp(1, 20);
    state = state.bump();
  }

  /// Marks the bid as finished.
  void finishBid(int id) {
    final group = _group(id);
    if (group == null || group.pendingBid <= 0) return;
    state.pointsToday += group.pendingBid * 10;
    state.pagesRead += group.pendingBid;
    group.bidAwarded = group.bid;
    state = state.bump();
  }

  /// Encourages a member.
  void encourage(String name) {
    state.encouraged.add(name);
    state = state.bump();
  }

  /// Marks every notification read.
  void markAllRead() {
    for (final notification in state.notifications) {
      notification.unread = false;
    }
    state = state.bump();
  }

  /// Marks one notification read.
  void readNotification(int index) {
    if (index < 0 || index >= state.notifications.length) return;
    state.notifications[index].unread = false;
    state = state.bump();
  }

  /// Joins a public group.
  void join(DemoPublicGroup group) {
    final id = DateTime.now().millisecondsSinceEpoch.remainder(100000);
    state.groups.add(
      DemoGroup(
        id: id,
        name: group.name,
        icon: group.icon,
        color: group.color,
        members: group.members + 1,
        doneCount: 2,
        from: 1,
        to: group.pages,
        surah: 'سورة الفاتحة',
        streak: 0,
        khatmah: 0,
        points: group.pages * 10,
        inviteCode: 'KHATWA-${1000 + id % 9000}',
        desc: '',
        public: true,
        week: const <String>['none', 'none', 'none', 'none', 'none', 'none'],
      ),
    );
    state.selectedGroupId = id;
    state = state.bump();
  }

  /// Creates a group and selects it.
  void create({
    required String name,
    required int pages,
    required bool isPublic,
  }) {
    final id = DateTime.now().millisecondsSinceEpoch.remainder(100000);
    state.groups.add(
      DemoGroup(
        id: id,
        name: name,
        icon: 'users',
        color: 0,
        members: 1,
        doneCount: 0,
        from: 1,
        to: pages,
        surah: 'سورة الفاتحة',
        streak: 0,
        khatmah: 0,
        points: pages * 10,
        inviteCode: 'KHATWA-${1000 + id % 9000}',
        desc: '',
        admin: true,
        public: isPublic,
        week: const <String>['none', 'none', 'none', 'none', 'none', 'none'],
      ),
    );
    state.selectedGroupId = id;
    state = state.bump();
  }

  /// Leaves a group.
  void leave(int id) {
    state.groups.removeWhere((DemoGroup group) => group.id == id);
    if (state.selectedGroupId == id && state.groups.isNotEmpty) {
      state.selectedGroupId = state.groups.first.id;
    }
    state = state.bump();
  }

  /// Sets who sees my progress.
  void setPrivacy(String value) {
    state.privacy = value;
    state = state.bump();
  }

  /// Remembers the last page opened in the mushaf.
  void setLastRead(String surah, int page) {
    state.lastReadSurah = surah;
    state.lastReadPage = page;
    state = state.bump();
  }

  DemoGroup? _group(int id) {
    for (final group in state.groups) {
      if (group.id == id) return group;
    }
    return null;
  }
}
