import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/mushaf_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/placeholder/placeholder_data.dart';
import 'package:khatwa/ui/screens/admin_settings/admin_settings_screen.dart';
import 'package:khatwa/ui/screens/group_log/group_log_screen.dart';
import 'package:khatwa/ui/screens/mushaf/mushaf_screen.dart';
import 'package:khatwa/ui/screens/statistics/statistics_screen.dart';
import 'package:khatwa/ui/widgets/design/encourage_heart.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One clean sentence for a refused wird action, shared by this screen's finish
/// and undo (the same mapping Today uses).
/// One clean sentence for a refused group action, shared by the handlers here.
String _groupError(AppLocalizations l10n, GroupError error) => switch (error) {
  GroupError.notMember => l10n.errorNotMember,
  _ => l10n.errorGeneric,
};

String _wirdError(AppLocalizations l10n, WirdError error) => switch (error) {
  WirdError.notYours => l10n.errorWirdNotYours,
  WirdError.wrongDay => l10n.errorWirdWrongDay,
  WirdError.undoAfterMidnight => l10n.errorWirdUndoAfterMidnight,
  WirdError.invalidKey => l10n.errorWirdInvalidKey,
  WirdError.notAuthenticated => l10n.errorWirdNotAuthenticated,
  WirdError.unknown => l10n.errorGeneric,
};

/// Group screen — faithful to the HTML prototype's `#view-group`.
///
/// Header: group name only, back button beside it, share + menu
/// buttons on the left. No cover, no group picture in the header.
/// Below it the three group stats, then the inner tabs
/// الورد / الأعضاء / الترتيب, then the tab panels.
///
/// * Wird tab: the hero wird card (same gradient hero as Today,
///   freeze button top-left, big page range, gold finish button,
///   "اقرأ الآن" + "زايد"), the "مزايدو اليوم" card (two
///   sub-sections, ranked rows, collapse after three, NO progress
///   bar anywhere) and the khatmah card (92px ring, Juz chip,
///   three stat boxes, 30 Juz segments).
/// * Members tab: "الأعضاء اليوم" + done-count pill, avatar with
///   a status badge, role chip + bid badge, encourage button.
/// * Ranking tab: emerald first-place card with crown, medals,
///   finish-time / streak chips, "أنت" marker, NO progress bar.
///
/// Shadows are used ONLY where the HTML has one: the active
/// group tab (0 8 18 rgba(14,90,79,.25)). Everything else is
/// flat — card borders, no elevation, no drop shadow.
///
/// DEMO: wird, members, bidders and ranking come from
/// [PlaceholderData]. Replace with a mapping from the real Riverpod
/// providers before release.
// TODO(provider): wire group data from Riverpod providers.
class GroupScreen extends ConsumerStatefulWidget {
  const GroupScreen({super.key, required this.group});

  final UiGroup group;

  @override
  ConsumerState<GroupScreen> createState() => _GroupScreenState();
}

/// Freeze points towards the next freeze (HTML group 1
/// `freezePts`: 40 of 70).
const int _kHtmlFreezePts = 40;

/// One success overlay (HTML `showFx`): icon + title + sub,
/// shown briefly after finish / bid / freeze / leave.
class _FxData {
  const _FxData({
    required this.icon,
    required this.title,
    required this.sub,
    this.iconBackground = KhatwaColors.emerald,
  });

  final IconData icon;
  final String title;
  final String sub;
  final Color iconBackground;
}

class _GroupScreenState extends ConsumerState<GroupScreen>
    with SingleTickerProviderStateMixin {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  late final TabController _tabController = TabController(
    length: 3,
    vsync: this,
  );

  // DEMO state, mirroring the HTML prototype's per-group state.
  // DEMO state for the features that are still Stage B.2: a bid and a freeze
  // have no provider yet, so they start at their honest empty values. Their
  // controls still honour the group's switches and explain an off feature.
  int _myBid = 0;
  int _bidAwarded = 0;
  int _freezeCount = 0;
  bool _freezeUsed = false;
  final int _freezePts = _kHtmlFreezePts;

  // The real data, refreshed once per build from the providers: today's
  // wird (`my_today_assignment`) and the day view (`group_day_view`). The demo
  // stores this screen used to read are gone.
  late TodayWirdView _today;
  List<UiMember> _membersCache = const <UiMember>[];

  /// The group's real ranking for today (scored and placed by the server) and
  /// each member's real scores, keyed by user id. Empty until the read lands —
  /// never filled with a demo row.
  List<UiRankingEntry> _rankingCache = const <UiRankingEntry>[];
  Map<String, ({int points, int pages})> _scores =
      const <String, ({int points, int pages})>{};

  /// Whether today's wird is done — the real answer, plus the optimistic tick
  /// while the server (or the offline queue) answers.
  bool _finished = false;
  bool _optimisticFinished = false;

  bool _showAllBidders = false;
  _FxData? _fx;
  Timer? _fxTimer;
  bool _undoing = false;
  bool _rewound = false;
  final Set<String> _encouraged = <String>{};
  final Set<String> _blockedIds = <String>{};

  /// The real group row and the signed-in user, refreshed once per build from
  /// the providers (they are what the admin gate and the invite code read).
  String? _adminId;
  String? _serverInviteCode;
  String? _myId;

  /// Real admin gate: the group row's `admin_id`, against the signed-in user.
  ///
  /// The demo store this used to read only ever made the prototype's own
  /// group ("g1") admin, so a real group could never reach its own settings.
  /// While the row is still loading the gate stays closed rather than
  /// guessing.
  bool get _isAdmin => _adminId != null && _adminId == _myId;

  /// Real per-group feature switches (PRD §6.4), mirrored from the group row.
  ///
  /// They default to on: a group keeps every feature until its admin turns one
  /// off, and a row that has not loaded yet must not flash the features away.
  /// When one is off the server refuses that feature's writes too — switching
  /// it off really stops it, it is not only hidden.
  bool _encourageOn = true;
  bool _biddingOn = true;
  bool _freezeOn = true;
  bool _rankingOn = true;

  /// The real invite code from the group row (the [UiGroup] handed to this
  /// screen already carries it; the row is the authority once it has loaded).
  String get _inviteCode => _serverInviteCode ?? widget.group.inviteCode;

  /// Group members for today, from `group_day_view`: real completion state,
  /// personal streak, role and picture.
  ///
  /// The current user's own row follows the wird's answered state, so the
  /// member list and the finish button can never disagree — the day view's own
  /// refresh (patched by Realtime) then replaces it.
  List<UiMember> get _members {
    if (!_finished) return _membersCache;
    return <UiMember>[
      for (final member in _membersCache)
        if (member.isCurrentUser && member.status != MemberStatus.finished)
          UiMember(
            id: member.id,
            name: member.name,
            status: MemberStatus.finished,
            points: member.points,
            totalPoints: member.totalPoints,
            streak: member.streak,
            avatarUrl: member.avatarUrl,
            finishedAt: member.finishedAt,
            color: member.color,
            speed: member.speed,
            isCurrentUser: true,
          )
        else
          member,
    ];
  }

  int get _doneCount =>
      _members.where((m) => m.status == MemberStatus.finished).length;

  /// Bidders, exactly like the HTML `openGroup`: finished first
  /// (biggest bid first), then pending (biggest bid first). A bid
  /// counts only when it has been finished.
  List<UiMember> get _bidders {
    final done =
        _members.where((m) => (m.bidPages ?? 0) > 0 && m.bidFinished).toList()
          ..sort((a, b) => (b.bidPages ?? 0) - (a.bidPages ?? 0));
    final pending =
        _members.where((m) => (m.bidPages ?? 0) > 0 && !m.bidFinished).toList()
          ..sort((a, b) => (b.bidPages ?? 0) - (a.bidPages ?? 0));
    return <UiMember>[...done, ...pending];
  }

  /// Pages a member really read today, from the server's ranking read. Zero
  /// only when the read has not landed yet — never a guessed 5.
  int _pagesRead(UiMember member) => _scores[member.id]?.pages ?? 0;

  /// The group's ranking as the server placed it (PRD §8.5).
  List<UiRankingEntry> get _rankedEntries => _rankingCache;

  /// The day view's member row with today's real points from the ranking read.
  UiMember _withScore(UiMember member) {
    final score = _scores[member.id];
    if (score == null) return member;
    return UiMember(
      id: member.id,
      name: member.name,
      status: member.status,
      points: score.points,
      totalPoints: member.totalPoints,
      streak: member.streak,
      avatarUrl: member.avatarUrl,
      finishedAt: member.finishedAt,
      bidPages: member.bidPages,
      bidFinished: member.bidFinished,
      color: member.color,
      speed: member.speed,
      isCurrentUser: member.isCurrentUser,
    );
  }

  void _showFx(_FxData fx) {
    _fxTimer?.cancel();
    setState(() => _fx = fx);
    _fxTimer = Timer(const Duration(milliseconds: 1750), () {
      if (mounted) setState(() => _fx = null);
    });
  }

  @override
  void initState() {
    super.initState();
    DemoSession.screenMounted();
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _fxTimer?.cancel();
    _tabController.dispose();
    DemoSession.screenDisposed();
    super.dispose();
  }

  Future<void> _finishWird() async {
    final groupId = widget.group.id;
    if (_finished) return;
    final view = ref.read(todayWirdProvider(groupId)).value;
    // Nothing to finish before the day's distribution: the card shows the
    // group's pointer, but there is no assignment row yet.
    if (view == null || (view.assignment == null && view.pending == null)) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    // The tick is immediate — it is the user's own hand, and the provider
    // reports a queued (offline) finish as done (PRD §15.4). A refusal puts it
    // back and says why.
    setState(() => _optimisticFinished = true);
    _showFx(
      _FxData(
        icon: LucideIcons.check,
        title: l10n.fxFinishTitle,
        sub: l10n.fxFinishSub(widget.group.name, _today.pointsEarned),
      ),
    );
    try {
      await ref.read(todayWirdProvider(groupId).notifier).complete();
    } on WirdException catch (error) {
      if (!mounted) return;
      setState(() => _optimisticFinished = false);
      KhatwaToast.show(
        context,
        title: _wirdError(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _optimisticFinished = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    // A network failure is not an error: the provider queued the finish. Say so
    // rather than pretend the server confirmed it.
    if (ref.read(todayWirdProvider(groupId)).value?.pendingSync ?? false) {
      KhatwaToast.show(context, title: l10n.wirdPendingSync);
    }
  }

  Future<void> _undoFinish() async {
    if (_undoing) return;
    final groupId = widget.group.id;
    setState(() => _undoing = true);
    // The done-box plays a 380ms "undoing" animation first, then the state
    // reverts and the finish button returns with a rewind-in animation.
    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted) return;
    try {
      await ref.read(todayWirdProvider(groupId).notifier).undo();
    } on WirdException catch (error) {
      if (!mounted) return;
      setState(() => _undoing = false);
      KhatwaToast.show(
        context,
        title: _wirdError(AppLocalizations.of(context), error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _undoing = false);
      KhatwaToast.show(
        context,
        title: AppLocalizations.of(context).errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _optimisticFinished = false;
      _undoing = false;
      _rewound = true;
    });
  }

  /// Leaves the group for real (PRD §6.3): the server removes the membership
  /// row, hands the admin role to the oldest member when the admin leaves
  /// without naming a successor, and deletes the group if the last member goes.
  ///
  /// The confirmation already closed, so a busy card carries the wait and the
  /// success overlay only plays once the server has answered. A refusal says
  /// one clean sentence and leaves the member where they were.
  Future<void> _leaveGroup() async {
    final l10n = AppLocalizations.of(context);
    final closeBusy = showKhatwaBusy(context, l10n.leavingGroup);
    try {
      await ref.read(myGroupsProvider.notifier).leave(widget.group.id);
    } on GroupException catch (error) {
      closeBusy();
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: _groupError(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      closeBusy();
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    closeBusy();
    if (!mounted) return;
    // The overlay plays on THIS screen for 1.75s, then the screen pops — never
    // just a toast on the screen underneath. The group has already left the
    // joined list, so Today follows at once.
    _showFx(
      _FxData(
        icon: LucideIcons.logOut,
        title: l10n.leftGroupTitle,
        sub: l10n.leftGroupSub(widget.group.name),
      ),
    );
    Timer(const Duration(milliseconds: 1750), () {
      if (mounted) Navigator.of(context).pop();
    });
  }

  void _finishBid() {
    final pending = _myBid - _bidAwarded;
    if (pending <= 0) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _bidAwarded = _myBid);

    _showFx(
      _FxData(
        icon: LucideIcons.gavel,
        iconBackground: KhatwaColors.gold,
        title: l10n.fxFinishBidTitle,
        sub: l10n.fxFinishBidSub(widget.group.name, pending, pending * 10),
      ),
    );
  }

  void _readNow() {
    final today = _today;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            MushafReaderPage(page: today.fromPage, title: today.surahName),
      ),
    );
  }

  void _encourage(UiMember member) {
    // HTML: no toast here — the button itself becomes "شجّعته"
    // (with a floating heart) and the list re-renders.
    setState(() => _encouraged.add(member.id));
  }

  void _openBidSheet() {
    // Admin kill-switch: bidding off → the sheet never opens.
    if (!_biddingOn) {
      // HTML `openBid`: warn toast, gavel icon.
      KhatwaToast.show(
        context,
        title: l10n.biddingOffInGroup,
        detail: l10n.biddingOffDetail(widget.group.name),
        type: ToastType.warning,
        icon: LucideIcons.gavel,
      );
      return;
    }
    var bidPages = _myBid > 0 ? _myBid : 3;
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheetContext) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final muted = isDark
                  ? KhatwaColors.darkMuted
                  : KhatwaColors.lightMuted;
              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _GrabHandle(),
                      const SizedBox(height: 12),
                      // HTML `.sheet h3` / `.ssub`: 19px title and
                      // 13px muted sub, both start-aligned (the
                      // confirm modal centres its own, regular
                      // sheets do not).
                      Text(
                        l10n.bidSheetTitle,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.bidSheetSub,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.85,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const SizedBox(height: 18),
                      // HTML `.bid-stepper`: soft rounded container
                      // (radius 22, padding 14/16) with 54px round
                      // buttons (card bg, 1px line border, pri icon)
                      // and a 44px number.
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? KhatwaColors.darkSoft
                              : KhatwaColors.lightSoft,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            _StepperButton(
                              icon: LucideIcons.minus,
                              onPressed: bidPages > 1
                                  ? () => setSheetState(() => bidPages--)
                                  : null,
                            ),
                            Column(
                              children: <Widget>[
                                Text(
                                  '$bidPages',
                                  style: const TextStyle(
                                    fontSize: 44,
                                    height: 1.1,
                                    fontWeight: FontWeight.w800,
                                    fontFamily: AppTheme.fontFamily,
                                    fontFeatures: <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  l10n.extraPagesLabel,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: muted,
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                              ],
                            ),
                            _StepperButton(
                              icon: LucideIcons.plus,
                              onPressed: bidPages < 20
                                  ? () => setSheetState(() => bidPages++)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      // HTML `#bidSummary`: "اليوم تقرأ حتى الصفحة
                      // <b>{to+bid}</b> · غدًا تبدأ من <b>{to+bid+1}</b>".
                      _BidSummaryLine(
                        toPage: _today.toPage + bidPages,
                        nextPage: _today.toPage + bidPages + 1,
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 56,
                        child: ElevatedButton(
                          onPressed: () {
                            final placed = bidPages;
                            setState(() => _myBid = placed);

                            Navigator.of(sheetContext).pop();
                            _showFx(
                              _FxData(
                                icon: LucideIcons.gavel,
                                iconBackground: KhatwaColors.gold,
                                title: l10n.bidPlacedTitle(placed),
                                sub: l10n.bidPlacedSub(widget.group.name),
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: KhatwaColors.gold,
                            foregroundColor: const Color(0xFF3D2C05),
                            // Flat: no shadow bleeding onto the
                            // buttons below (theme default elevation 2).
                            elevation: 0,
                            shadowColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            l10n.bidConfirmLabel(bidPages),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  void _openFreezeSheet() {
    // Admin kill-switch: freeze off → the sheet never opens.
    if (!_freezeOn) {
      // HTML `openFreeze`: warn toast, snowflake icon.
      KhatwaToast.show(
        context,
        title: l10n.freezeOffInGroup,
        detail: l10n.freezeOffDetail(widget.group.name),
        type: ToastType.warning,
        icon: LucideIcons.snowflake,
      );
      return;
    }
    final today = _today;
    // HTML `openFreeze`: hero text, action button state, points
    // (group 1: 40 of 70), 7 day-segments, calc rows.
    final n = _freezeCount;
    final pts = _freezePts;
    final left = (70 - pts).clamp(0, 70);
    final daysLeft = (left / 10).ceil();
    final heroText = _freezeUsed
        ? '${l10n.freezeProtectedToday} ${l10n.freezeProtectsOneDay}'
        : n == 1
        ? '${l10n.freezeAvailableOne} ${l10n.freezeProtectsOneDay}'
        : n == 2
        ? '${l10n.freezeAvailableTwo} ${l10n.freezeProtectsOneDay}'
        : n > 2
        ? '${l10n.freezeAvailableMany(n)} ${l10n.freezeProtectsOneDay}'
        : '${l10n.freezeNoneAvailable} ${l10n.freezeProtectsOneDay}';
    final todayStatus = _freezeUsed
        ? l10n.freezeStatusProtected
        : _finished
        ? l10n.freezeStatusDone
        : l10n.freezeStatusPending;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheetContext) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _GrabHandle(),
                  const SizedBox(height: 12),
                  // Hero (HTML `.freeze-hero`): light-blue gradient,
                  // 58px snowflake circle with a shadow, title + text.
                  // clipBehavior contains the snowflake shadow inside
                  // the hero card: without it the shadow spills ~3px
                  // onto the action button below (gap is only 16px).
                  Container(
                    clipBehavior: Clip.antiAlias,
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDark
                            ? const <Color>[
                                Color(0xFF082F49),
                                Color(0xFF0C2436),
                              ]
                            : const <Color>[
                                Color(0xFFE0F2FE),
                                Color(0xFFF0F9FF),
                              ],
                      ),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF155E75)
                            : const Color(0xFFBAE6FD),
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: <Color>[
                                Color(0xFF38BDF8),
                                Color(0xFF0369A1),
                              ],
                            ),
                            shape: BoxShape.circle,
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: const Color(0xFF0369A1)
                                    .withValues(alpha: 0.35),
                                blurRadius: 24,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            LucideIcons.snowflake,
                            size: 30,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                l10n.freezeSheetTitle(widget.group.name),
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? const Color(0xFFE0F2FE)
                                      : const Color(0xFF0C4A6E),
                                  fontFamily: AppTheme.fontFamily,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                heroText,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.75,
                                  color:
                                      (isDark
                                              ? const Color(0xFFE0F2FE)
                                              : const Color(0xFF0C4A6E))
                                          .withValues(alpha: 0.85),
                                  fontFamily: AppTheme.fontFamily,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // HTML `.freeze-hero{margin-bottom:14px}`.
                  const SizedBox(height: 14),
                  // Action button (HTML `openFreeze` `action`).
                  if (_freezeUsed)
                    _FreezeActionButton(
                      label: l10n.freezeActivatedToday,
                      icon: LucideIcons.check,
                      enabled: false,
                    )
                  else if (_finished)
                    _FreezeActionButton(
                      label: l10n.freezeDoneNoNeed,
                      enabled: false,
                    )
                  else if (n > 0)
                    SizedBox(
                      height: 56,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          // HTML `confirmAction` opens the confirm via
                          // `openSheet`, which closes every sheet first
                          // — so the freeze sheet closes BEFORE the
                          // confirm appears, not after it is answered.
                          // (Same fix as the Today freeze flow in
                          // wird_screen.dart.)
                          Navigator.of(sheetContext).pop();
                          final confirmed = await showKhatwaConfirm(
                            context,
                            icon: LucideIcons.snowflake,
                            title: l10n.freezeActivateTitle,
                            message: l10n.freezeActivateMessage(
                              widget.group.name,
                            ),
                            confirmLabel: l10n.freezeActivateConfirm,
                            cancelLabel: l10n.cancel,
                          );
                          if (confirmed == true) {
                            setState(() {
                              _freezeUsed = true;
                              if (_freezeCount > 0) _freezeCount--;
                            });

                            if (mounted) {
                              _showFx(
                                _FxData(
                                  icon: LucideIcons.snowflake,
                                  iconBackground: const Color(0xFF0284C7),
                                  title: l10n.freezeActivatedTitle,
                                  sub: l10n.freezeActivatedSub(
                                    widget.group.name,
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          // HTML `.btn.primary` in dark mode: the bright
                          // pri fill with dark text — the dark emerald
                          // fill with white text is the light theme.
                          backgroundColor: isDark
                              ? KhatwaColors.emeraldDark
                              : KhatwaColors.emerald,
                          foregroundColor: isDark
                              ? const Color(0xFF07332B)
                              : Colors.white,
                          // Flat: no shadow bleeding onto the
                          // buttons below (theme default elevation 2).
                          elevation: 0,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(LucideIcons.snowflake, size: 18),
                        label: Text(
                          l10n.freezeUseToday,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                    )
                  else
                    _FreezeActionButton(
                      label: l10n.freezeNoneYet,
                      enabled: false,
                    ),
                  const SizedBox(height: 16),
                  // Accordions (HTML `.freeze-acc`, folded until tapped).
                  // Titles match the HTML exactly: "كيف تحصل عليه؟" /
                  // "كيف تستخدمه؟".
                  _FreezeAcc(
                    key: const ValueKey<String>('freezeHowToEarn'),
                    icon: LucideIcons.star,
                    title: l10n.freezeHowToEarnHtml,
                    children: <Widget>[
                      _FreezeStep(
                        icon: LucideIcons.check,
                        text: l10n.freezeEarnStep1,
                      ),
                      _FreezeStep(
                        icon: LucideIcons.snowflake,
                        text: l10n.freezeEarnStep2,
                      ),
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: isDark
                              ? KhatwaColors.darkSoft
                              : KhatwaColors.lightSoft,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                Text(
                                  l10n.freezeProgressTitle,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? KhatwaColors.darkMuted
                                        : KhatwaColors.lightMuted,
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                                Text(
                                  '$pts / 70',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? const Color(0xFF7DD3FC)
                                        : const Color(0xFF0369A1),
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Container(
                              height: 9,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? KhatwaColors.darkCard
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: FractionallySizedBox(
                                  widthFactor: (pts / 70).clamp(0.0, 1.0),
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: <Color>[
                                          Color(0xFF38BDF8),
                                          Color(0xFF0369A1),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 9),
                            Row(
                              children: <Widget>[
                                for (int i = 0; i < 7; i++)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2.5,
                                      ),
                                      child: Container(
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: i < pts ~/ 10
                                              ? const Color(0xFF38BDF8)
                                              : (isDark
                                                    ? KhatwaColors.darkCard
                                                    : Colors.white),
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 9),
                            Text(
                              left > 0
                                  ? (daysLeft == 1
                                        ? l10n.freezeProgressNoteLeftOne(left)
                                        : l10n.freezeProgressNoteLeftMany(
                                            // gen-l10n orders parameters
                                            // alphabetically (days, left).
                                            daysLeft,
                                            left,
                                          ))
                                  : l10n.freezeProgressNoteReady,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.7,
                                color: isDark
                                    ? KhatwaColors.darkMuted
                                    : KhatwaColors.lightMuted,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _FreezeAcc(
                    key: const ValueKey<String>('freezeHowToUse'),
                    icon: LucideIcons.shield,
                    title: l10n.freezeHowToUse,
                    children: <Widget>[
                      _FreezeStep(
                        icon: LucideIcons.clock,
                        text: l10n.freezeUseStep1,
                      ),
                      _FreezeStep(
                        icon: LucideIcons.flame,
                        text: l10n.freezeUseStep2,
                      ),
                      _FreezeStep(
                        icon: LucideIcons.users,
                        text: l10n.freezeUseStep3,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _FreezeAcc(
                    key: const ValueKey<String>('freezeGroupDetails'),
                    icon: LucideIcons.flame,
                    title: l10n.freezeGroupDetails,
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? KhatwaColors.darkSoft
                              : KhatwaColors.lightSoft,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: <Widget>[
                            _CalcRow(
                              label: l10n.freezeGroupStreakLabel,
                              value: l10n.groupStreakDays(today.groupStreak),
                            ),
                            _CalcRow(
                              label: l10n.freezeAvailableHere,
                              value: '$n',
                            ),
                            _CalcRow(
                              label: l10n.freezeTodayStatus,
                              value: todayStatus,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showShareSheet() {
    final l10n = AppLocalizations.of(context);
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheetContext) {
          // Dark theme: the light emerald (HTML `--pri` in dark mode)
          // — the dark emerald code is unreadable on a dark sheet.
          final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _GrabHandle(),
                  const SizedBox(height: 12),
                  // HTML `.sheet h3`: 19px, start-aligned, flex row
                  // with a 9px gap; the share icon is pri-coloured.
                  Row(
                    children: <Widget>[
                      Icon(
                        LucideIcons.share2,
                        size: 20,
                        color: isDark
                            ? KhatwaColors.emeraldDark
                            : KhatwaColors.emerald,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          l10n.shareInviteTitle(widget.group.name),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.shareInviteSub,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.85,
                      color: isDark
                          ? KhatwaColors.darkMuted
                          : KhatwaColors.lightMuted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 16),
                  CustomPaint(
                    painter: _DashedBorderPainter(
                      color: KhatwaColors.gold,
                      radius: 18,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              _inviteCode,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 3,
                                color: isDark
                                    ? KhatwaColors.emeraldDark
                                    : KhatwaColors.emerald,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ),
                          _EncourageButton(
                            label: l10n.copyCode,
                            icon: LucideIcons.copy,
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: _inviteCode),
                              );
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop();
                              }
                              if (mounted) {
                                KhatwaToast.show(
                                  context,
                                  title: l10n.copied,
                                  // HTML `copyText`: the copy icon,
                                  // not the success check.
                                  // HTML `copyText`: "كود الدعوة
                                  // KHATWA-4821 جاهز للصق والمشاركة."
                                  detail: l10n.inviteCodeReadyToPaste(
                                    _inviteCode,
                                  ),
                                  type: ToastType.success,
                                  icon: LucideIcons.copy,
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  // HTML `.share-code{margin-bottom:14px}`.
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 54,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        final text =
                            '${l10n.shareInviteTitle(widget.group.name)}\n'
                            '${l10n.inviteCode}: $_inviteCode\n'
                            '${AppConstants.shareTextAr}';
                        await Clipboard.setData(ClipboardData(text: text));
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                        if (mounted) {
                          // HTML `#shareNative` fallback (no
                          // navigator.share): copy + "تم النسخ" toast.
                          KhatwaToast.show(
                            context,
                            title: l10n.copied,
                            detail: l10n.inviteMessageReadyDetail,
                            type: ToastType.success,
                            icon: LucideIcons.copy,
                          );
                        }
                      },
                      icon: const Icon(LucideIcons.share2, size: 20),
                      // HTML `.btn.primary`: emerald fill, white text
                      // (dark: light emerald fill, #07332B text). The
                      // theme's ElevatedButton default is GOLD — set
                      // explicitly here. Flat: no shadow bleeding onto
                      // the buttons below (theme default elevation 2).
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isDark
                            ? KhatwaColors.emeraldDark
                            : KhatwaColors.emerald,
                        foregroundColor: isDark
                            ? const Color(0xFF07332B)
                            : Colors.white,
                        elevation: 0,
                        shadowColor: Colors.transparent,
                      ),
                      label: Text(
                        l10n.shareInvite,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showMenuSheet() {
    final l10n = AppLocalizations.of(context);
    final requestsSuffix = widget.group.id == 'g1'
        ? l10n.menuSettingsRequests(2)
        : '';
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheetContext) {
          final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
          final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _GrabHandle(),
                  const SizedBox(height: 12),
                  // HTML `.sheet h3` / `.ssub`: start-aligned 19px
                  // title, 13px muted sub.
                  Text(
                    widget.group.name,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isAdmin ? l10n.menuAdminSub : l10n.menuMemberSub,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.85,
                      color: isDark
                          ? KhatwaColors.darkMuted
                          : KhatwaColors.lightMuted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_isAdmin) ...<Widget>[
                    _MenuItem(
                      icon: LucideIcons.settings,
                      title: l10n.groupSettings,
                      subtitle: '${l10n.menuSettingsSub}$requestsSuffix',
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => AdminSettingsScreen(
                              group: widget.group,
                              isAdmin: true,
                            ),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: line),
                  ],
                  _MenuItem(
                    icon: LucideIcons.history,
                    title: l10n.groupLog,
                    subtitle: widget.group.id == 'g1'
                        ? l10n.menuLogLastEvent('زايد يوسف ناصر +4 صفحات')
                        : l10n.menuLogSub,
                    onTap: () async {
                      // The log is a bottom sheet in the HTML
                      // (`openGroupLog()` → `openSheet("#groupLogSheet")`),
                      // not a screen: let the menu sheet slide down
                      // first, then slide the log sheet up over the group.
                      Navigator.of(sheetContext).pop();
                      await Future<void>.delayed(
                        const Duration(milliseconds: 300),
                      );
                      if (!mounted) return;
                      await GroupLogScreen.show(context, group: widget.group);
                    },
                  ),
                  Divider(height: 1, color: line),
                  _MenuItem(
                    icon: LucideIcons.logOut,
                    title: l10n.leaveGroup,
                    subtitle: l10n.menuLeaveSub,
                    danger: true,
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      // HTML `#leaveSheet`: centred square confirmation
                      // with the exact leave text, "إلغاء" / "نعم، مغادرة".
                      final confirmed = await showKhatwaConfirm(
                        context,
                        icon: LucideIcons.logOut,
                        title: l10n.leaveTitle,
                        message: l10n.leaveMessage(widget.group.name),
                        confirmLabel: l10n.leaveConfirmLabel,
                        cancelLabel: l10n.cancel,
                        danger: true,
                      );
                      if (confirmed == true && mounted) {
                        await _leaveGroup();
                      }
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openMemberSheet(UiMember member) {
    final l10n = AppLocalizations.of(context);
    final isMe = member.isCurrentUser;
    final encouraged = _encouraged.contains(member.id);
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheetContext) {
          // Scrollable: the sheet content (avatar, stats, info box,
          // report/block row) is ~11px taller than the sheet's max
          // height on a 390px phone, which overflowed the Column.
          // The HTML sheet scrolls too.
          return SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _GrabHandle(),
                    const SizedBox(height: 12),
                    CircleAvatar(
                      radius: 31,
                      backgroundColor: member.color,
                      child: Text(
                        member.name.characters.first,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 27,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      // HTML `openMember` shows the raw name, which for
                      // the current user includes " (أنت)".
                      isMe ? '${member.name} ${l10n.youInParens}' : member.name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      // HTML: "{role} في «{group}» • {status}".
                      // NOTE: gen-l10n orders the parameters
                      // alphabetically (group, role, status), not in
                      // message order — pass them in that order.
                      l10n.memberSheetSub(
                        widget.group.name,
                        isMe && _isAdmin
                            ? l10n.supervisorRole
                            : l10n.memberRole,
                        member.status == MemberStatus.finished
                            ? l10n.finishedToday
                            : l10n.notFinishedWirdToday,
                      ),
                      textAlign: TextAlign.center,
                      // HTML `.mp-sub`: 12.5px muted.
                      style: TextStyle(
                        fontSize: 12.5,
                        color:
                            Theme.of(sheetContext).brightness == Brightness.dark
                            ? KhatwaColors.darkMuted
                            : KhatwaColors.lightMuted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    // HTML `.mp-head{padding-bottom:10px}`.
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: <Widget>[
                        // TOTAL points, not today's: [UiMember.points]
                        // is today's points, [UiMember.totalPoints] is
                        // the member's whole balance (user note
                        // 2026-12-09: Statistics, member sheet and
                        // own profile all show total points).
                        StatBlock(
                          // The day view and the ranking read describe a
                          // period, not a lifetime: show a dash rather than a 0
                          // nobody measured.
                          value: member.totalPoints == null
                              ? '—'
                              : '${member.totalPoints}',
                          label: l10n.totalPointsLabel,
                        ),
                        StatBlock(
                          value: '${member.streak}',
                          label: l10n.streakDaysLabel,
                        ),
                        StatBlock(
                          value: '${_pagesRead(member)}',
                          label: l10n.pagesTodayLabel,
                        ),
                      ],
                    ),
                    // HTML `.calc{margin-top:14px}` (collapsed with
                    // `.mp-stats{margin-bottom:10px}`).
                    const SizedBox(height: 14),
                    // Info box (HTML `.calc` in `openMember`): wird
                    // status, today's bid, last activity.
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color:
                            Theme.of(sheetContext).brightness == Brightness.dark
                            ? KhatwaColors.darkCard
                            : Colors.white,
                        border: Border.all(
                          color:
                              Theme.of(sheetContext).brightness ==
                                  Brightness.dark
                              ? KhatwaColors.darkLine
                              : KhatwaColors.lightLine,
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        children: <Widget>[
                          _CalcRow(
                            label: l10n.wirdStatusLabel,
                            value: member.status == MemberStatus.finished
                                ? l10n.wirdDoneStatus
                                : l10n.wirdPendingStatus,
                          ),
                          _CalcRow(
                            label: l10n.bidTodayLabel,
                            value: (member.bidPages ?? 0) > 0
                                ? (member.bidFinished
                                      ? l10n.bidDoneToday(member.bidPages!)
                                      : l10n.bidPendingToday(member.bidPages!))
                                : l10n.noBidToday,
                          ),
                          _CalcRow(
                            label: l10n.lastActivityLabel,
                            value: member.status == MemberStatus.finished
                                ? l10n.finishedAtLabel(member.finishedAt ?? '')
                                : l10n.notFinishedToday,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (isMe)
                      _SoftButton(
                        label: l10n.myFullStatistics,
                        icon: LucideIcons.trendingUp,
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const StatisticsScreen(),
                            ),
                          );
                        },
                      )
                    else if (!_encourageOn)
                      // The group's admin switched encouragement off. The
                      // button stays — visibly off — and tapping it says why:
                      // a member must never be left wondering where a feature
                      // went, only that this group does not use it.
                      _SoftButton(
                        label: l10n.encourageOffInGroup,
                        icon: LucideIcons.heart,
                        onPressed: () => KhatwaToast.show(
                          context,
                          title: l10n.encourageOffInGroup,
                          detail: l10n.encourageOffDetail(widget.group.name),
                          type: ToastType.warning,
                          icon: LucideIcons.heart,
                        ),
                      )
                    else if (encouraged)
                      // HTML `openMember`: `.btn soft` disabled,
                      // "شجّعته اليوم" — the arb `encouragedLabel`
                      // says "شجّعته" (no "اليوم").
                      _SoftButton(
                        label: l10n.encouragedTodayLabel,
                        icon: LucideIcons.check,
                        onPressed: null,
                      )
                    else if (member.status == MemberStatus.finished)
                      // A finisher gets NO "شجّعه" button: شجّعه is
                      // only for someone who has NOT finished today's
                      // wird. He gets a disabled "أنهى ورد اليوم"
                      // state instead (same soft button shape as the
                      // "شجّعته اليوم" state above). User note
                      // 2026-12-09 — this OVERRIDES the earlier brief
                      // that showed "شجّعه" for finished members too.
                      _SoftButton(
                        label: l10n.finishedToday,
                        icon: LucideIcons.check,
                        onPressed: null,
                      )
                    else
                      Builder(
                        builder: (buttonContext) => KhatwaGoldButton(
                          label: l10n.encourage,
                          icon: LucideIcons.heart,
                          onPressed: () {
                            // Aimed before the sheet closes: afterwards there
                            // would be no button left to fly out of.
                            unawaited(KhatwaHeart.burst(buttonContext));
                            Navigator.of(sheetContext).pop();
                            _encourage(member);
                          },
                        ),
                      ),
                    // HTML: the report/block row exists for every
                    // member except yourself, finished or not.
                    // `.mp-actions{gap:9px}` between the action
                    // button and the danger row.
                    if (!isMe) ...<Widget>[
                      const SizedBox(height: 9),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _DangerSoftButton(
                              label: l10n.report,
                              icon: LucideIcons.flag,
                              onPressed: () {
                                // The report form: the member's name is
                                // already known (the reporter tapped him),
                                // so the form SHOWS it as context and never
                                // asks for it — only reason + details.
                                Navigator.of(sheetContext).pop();
                                _openReportForm(member);
                              },
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: _DangerSoftButton(
                              label: l10n.block,
                              icon: LucideIcons.ban,
                              onPressed: () async {
                                final confirmed = await showKhatwaConfirm(
                                  sheetContext,
                                  icon: LucideIcons.ban,
                                  title: l10n.blockAboutTitle(member.name),
                                  message: l10n.blockAboutMessage,
                                  confirmLabel: l10n.blockConfirmLabel,
                                  cancelLabel: l10n.cancel,
                                  danger: true,
                                );
                                if (confirmed == true && sheetContext.mounted) {
                                  Navigator.of(sheetContext).pop();
                                  if (mounted) {
                                    // The block can be undone: the
                                    // toast carries a "تراجع" action
                                    // that lifts the block again.
                                    setState(() => _blockedIds.add(member.id));
                                    KhatwaToast.show(
                                      context,
                                      title: l10n.blockedTitle(member.name),
                                      detail: l10n.blockedMessage,
                                      type: ToastType.warning,
                                      // HTML: the block toast carries
                                      // the ban icon, not the clock.
                                      icon: LucideIcons.ban,
                                      actionLabel: l10n.undo,
                                      onAction: () {
                                        setState(
                                          () => _blockedIds.remove(member.id),
                                        );
                                        // HTML undo: "تم إلغاء الحظر" +
                                        // "X عاد يصلك منه كل شيء."
                                        KhatwaToast.show(
                                          context,
                                          title: l10n.unblockedTitle,
                                          detail: l10n.unblockedMessage(
                                            member.name,
                                          ),
                                          type: ToastType.success,
                                        );
                                      },
                                    );
                                  }
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Ranking-tab tap: a READ-ONLY member profile.
  ///
  /// Same visual language as [_openMemberSheet] (grab handle,
  /// avatar, name, stats, info box) but with NO action at all —
  /// no encourage / finish / report / block, nothing tappable.
  /// It only reports the member's ranking numbers and the group
  /// name, and is dismissed by dragging down or tapping outside.
  void _openReadOnlyProfile(UiRankingEntry entry) {
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (_) => _ReadOnlyProfileSheet(
          entry: entry,
          groupName: widget.group.name,
          roleLabel: entry.isCurrentUser && _isAdmin
              ? l10n.supervisorRole
              : l10n.memberRole,
        ),
      ),
    );
  }

  /// Report form (bottom sheet): the reported member's name is
  /// shown as context ("الإبلاغ عن {name}") — it is never asked
  /// for, because the reporter already tapped that member. Only
  /// what is not known is asked: the reason (DROPDOWN with many
  /// reasons, "أخرى" last) + details. Details are OPTIONAL for
  /// the preset reasons, but REQUIRED when the reason is "أخرى".
  /// On submit the report (reporter + reported + reason + details
  /// + time) is added to [GroupReportsStore], so it reaches the
  /// group admin complete in Admin Settings (Supervision tab),
  /// where he can dismiss / warn / remove / ban / send to support.
  void _openReportForm(UiMember member) {
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => _ReportFormSheet(
          member: member,
          onSubmit: (reason, details) {
            final reporter = PlaceholderData.members
                .firstWhere(
                  (m) => m.isCurrentUser,
                  orElse: () => PlaceholderData.members.first,
                )
                .name;
            GroupReportsStore.add(
              GroupReport(
                reporter: reporter,
                reported: member.name,
                color: member.color,
                reason: reason,
                details: details.trim(),
                at: l10n.now,
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final tabIndex = _tabController.index;

    // The real data for this group, once per build: the group row, today's
    // wird, the day view, the week's points and today's counts. The demo stores
    // this screen used to read are gone; nothing below is invented.
    final realGroup = ref.watch(groupProvider(widget.group.id)).value;
    final dayRows =
        ref.watch(groupDayProvider(widget.group.id)).value ?? const [];
    final wird = ref.watch(todayWirdProvider(widget.group.id)).value;
    final week =
        ref.watch(weekSummaryProvider(widget.group.id)).value ?? const [];
    final countsToday = ref.watch(groupsTodayProvider).value ?? const [];
    final mushaf = ref.watch(mushafRepositoryProvider);
    _myId = ref.watch(accountUserProvider)?.id;

    // The group row is mirrored onto fields because the admin gate, the invite
    // code and the switches are also read by handlers that run outside a build.
    if (realGroup != null) {
      _adminId = realGroup.adminId;
      _serverInviteCode = realGroup.inviteCode;
      _encourageOn = realGroup.encourageOn;
      _biddingOn = realGroup.biddingOn;
      _freezeOn = realGroup.freezeOn;
      _rankingOn = realGroup.rankingOn;
    }

    var membersNow = 0;
    var doneNow = 0;
    for (final row in countsToday) {
      if (row.groupId != widget.group.id) continue;
      membersNow = row.memberCount;
      doneNow = row.doneCount;
      break;
    }

    // The tick follows the wird's answered state, so the card and the finish
    // button can never disagree with the member list.
    _finished = (wird?.isCompleted ?? false) || _optimisticFinished;

    // The ranking is one small read for the whole tab (PRD §8.5). The server
    // scores and places it; this only maps the rows over the members we already
    // have, so the member list and the tab agree on today's points.
    final boardAsync = ref.watch(
      groupLeaderboardProvider(widget.group.id, 'day'),
    );
    final board = boardAsync.value ?? const [];
    final boardLoading = boardAsync.isLoading && !boardAsync.hasValue;
    final boardFailed = boardAsync.hasError && !boardAsync.hasValue;
    final rawMembers = <UiMember>[
      for (final row in dayRows) uiMember(row, currentUserId: _myId),
    ];
    final boardView = uiLeaderboard(board, rawMembers);
    _scores = boardView.scores;
    _rankingCache = boardView.entries;
    _membersCache = <UiMember>[
      for (final member in rawMembers) _withScore(member),
    ];
    _today = realGroup == null
        ? uiPreviewToday(widget.group, mushaf)
        : uiTodayWird(
            group: realGroup,
            wird: wird,
            members: dayRows,
            week: week,
            mushaf: mushaf,
            currentUserId: _myId,
            memberCount: membersNow,
            doneCount: doneNow,
          );

    final today = _today;
    final bidders = _bidders;
    // Admin kill-switch: ranking hidden → the tab button goes
    // away too, and a stale ranking tab bounces back to Wird.
    if (!_rankingOn && tabIndex == 2) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tabController.animateTo(0);
      });
    }

    return KhatwaBackScope(
      child: Scaffold(
        body: Stack(
          children: <Widget>[
            SafeArea(
              bottom: false,
              child: Column(
                children: <Widget>[
                  // Header: back + group name only + share / menu.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                    child: Row(
                      children: <Widget>[
                        KhatwaPressScale(
                          pressedScale: 0.93,
                          child: InkWell(
                            key: const ValueKey<String>('back'),
                            onTap: () => Navigator.of(context).pop(),
                            customBorder: const CircleBorder(),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: cardColor,
                                shape: BoxShape.circle,
                                border: Border.all(color: line),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                LucideIcons.chevronRight,
                                size: 22,
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            widget.group.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: ink,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ),
                        _HeaderIconButton(
                          key: const ValueKey<String>('share'),
                          icon: LucideIcons.share2,
                          tooltip: l10n.share,
                          onPressed: _showShareSheet,
                        ),
                        const SizedBox(width: 9),
                        _HeaderIconButton(
                          key: const ValueKey<String>('menu'),
                          icon: LucideIcons.moreVertical,
                          tooltip: l10n.groupLog,
                          onPressed: _showMenuSheet,
                        ),
                      ],
                    ),
                  ),
                  // Three group stats.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Row(
                      children: <Widget>[
                        _GroupStat(
                          icon: LucideIcons.flame,
                          value: '${widget.group.streak ?? '—'}',
                          label: l10n.groupStreak,
                        ),
                        const SizedBox(width: 9),
                        _GroupStat(
                          icon: LucideIcons.users,
                          value: '$_doneCount/${_members.length}',
                          label: l10n.groupDoneToday,
                        ),
                        const SizedBox(width: 9),
                        _GroupStat(
                          icon: LucideIcons.book,
                          value:
                              '${(widget.group.khatmahPercent * 100).round()}%',
                          label: l10n.khatmahOf,
                        ),
                      ],
                    ),
                  ),
                  // Inner tabs: filled emerald active tab.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: line),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          // 2 tabs when ranking is hidden, 3 otherwise:
                          // one emerald thumb slides between them
                          // (200ms, strong ease-out) instead of every
                          // tab fading its own fill in and out.
                          final tabCount = _rankingOn ? 3 : 2;
                          const gap = 5.0;
                          final width =
                              (constraints.maxWidth - gap * (tabCount - 1)) /
                              tabCount;
                          final activeTab = tabIndex.clamp(0, tabCount - 1);
                          return Stack(
                            children: <Widget>[
                              AnimatedPositionedDirectional(
                                duration: const Duration(milliseconds: 200),
                                curve: const Cubic(0.23, 1, 0.32, 1),
                                start: activeTab * (width + gap),
                                top: 0,
                                width: width,
                                height: 50,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    // HTML `.gtabs button.on`: var(--pri)
                                    // (bright emerald in dark).
                                    color: isDark
                                        ? KhatwaColors.emeraldDark
                                        : KhatwaColors.emerald,
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                              ),
                              Row(
                                children: <Widget>[
                                  _GroupTabButton(
                                    key: const ValueKey<String>('wird'),
                                    icon: LucideIcons.bookOpen,
                                    label: l10n.wird,
                                    active: tabIndex == 0,
                                    onTap: () => _tabController.animateTo(0),
                                  ),
                                  const SizedBox(width: 5),
                                  _GroupTabButton(
                                    key: const ValueKey<String>('members'),
                                    icon: LucideIcons.users,
                                    label: l10n.members,
                                    count: _members.length,
                                    active: tabIndex == 1,
                                    onTap: () => _tabController.animateTo(1),
                                  ),
                                  if (_rankingOn) ...<Widget>[
                                    const SizedBox(width: 5),
                                    _GroupTabButton(
                                      key: const ValueKey<String>('ranking'),
                                      icon: LucideIcons.trophy,
                                      label: l10n.ranking,
                                      active: tabIndex == 2,
                                      onTap: () => _tabController.animateTo(2),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: <Widget>[
                        _WirdTab(
                          group: widget.group,
                          today: today,
                          finished: _finished,
                          undoing: _undoing,
                          rewound: _rewound,
                          myBid: _myBid,
                          bidAwarded: _bidAwarded,
                          freezeCount: _freezeCount,
                          freezeUsed: _freezeUsed,
                          freezeOn: _freezeOn,
                          biddingOn: _biddingOn,
                          bidders: bidders,
                          showAllBidders: _showAllBidders,
                          onToggleShowAll: () => setState(
                            () => _showAllBidders = !_showAllBidders,
                          ),
                          onFinish: _finishWird,
                          onUndo: _undoFinish,
                          onReadNow: _readNow,
                          onBid: _openBidSheet,
                          onFinishBid: _finishBid,
                          onFreezeTap: _openFreezeSheet,
                        ),
                        _MembersTab(
                          members: _members,
                          doneCount: _doneCount,
                          isAdmin: _isAdmin,
                          encourageOn: _encourageOn,
                          encouragedIds: _encouraged,
                          onMemberTap: _openMemberSheet,
                          onEncourage: _encourage,
                        ),
                        if (boardLoading)
                          Center(
                            child: KhatwaSpinner(
                              color: isDark
                                  ? KhatwaColors.emeraldDark
                                  : KhatwaColors.emerald,
                            ),
                          )
                        else if (boardFailed)
                          _RankingError(
                            onRetry: () => ref.invalidate(
                              groupLeaderboardProvider(widget.group.id, 'day'),
                            ),
                          )
                        else
                          _RankingTab(
                            entries: _rankedEntries,
                            isAdmin: _isAdmin,
                            rankVisible: _rankingOn,
                            onMemberTap: _openReadOnlyProfile,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_fx != null) _SuccessFx(fx: _fx!),
          ],
        ),
      ),
    );
  }
}

/// Bottom-sheet grab handle (HTML `.grab`): 44×5, line colour.
/// Report form (bottom sheet, opened from a member sheet's
/// "إبلاغ" button).
///
/// The reported member's name is shown as context in the title
/// ("الإبلاغ عن {name}") — there is NO field asking for it, the
/// reporter already tapped that member. Only the reason (dropdown)
/// and the details are asked:
/// * reason: a DROPDOWN with many common reasons, "أخرى" LAST.
/// * details: OPTIONAL for the preset reasons, REQUIRED when the
///   reason is "أخرى" (the reporter must write what happened).
class _ReportFormSheet extends StatefulWidget {
  const _ReportFormSheet({required this.member, required this.onSubmit});

  final UiMember member;

  /// Called with (reason, details) when the form is valid.
  final void Function(String reason, String details) onSubmit;

  @override
  State<_ReportFormSheet> createState() => _ReportFormSheetState();
}

class _ReportFormSheetState extends State<_ReportFormSheet> {
  /// All preset reasons, "أخرى" last — the same wording the
  /// admin sees next to the reported name in the Reports list.
  List<String> _reasons(AppLocalizations l10n) => <String>[
    l10n.reportReasonBadName,
    l10n.reportReasonAnnoyingMembers,
    l10n.reportReasonRuleViolation,
    l10n.reportReasonInappropriateContent,
    l10n.reportReasonSpam,
    l10n.reportReasonImpersonation,
    l10n.reportReasonHarassingMember,
    l10n.reportReasonDisrespectingWird,
    l10n.reportReasonHarmfulLinks,
    l10n.reportReasonOther,
  ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _detailsController = TextEditingController();
  String? _reason;

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final reason = _reason!;
    final details = _detailsController.text;
    widget.onSubmit(reason, details);
    final l10n = AppLocalizations.of(context);
    KhatwaToast.show(
      context,
      title: l10n.reportSentTitle,
      detail: l10n.reportSentMessage(widget.member.name),
      type: ToastType.success,
      // HTML: the report toast carries the flag icon.
      icon: LucideIcons.flag,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final fill = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final isOther = _reason == l10n.reportReasonOther;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? KhatwaColors.darkCard : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          22 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _GrabHandle(),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: widget.member.color,
                      child: Text(
                        widget.member.name.characters.first,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          // Name shown as context only — never asked.
                          Text(
                            l10n.reportFormTitle(widget.member.name),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: ink,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.reportFormMessage(widget.member.name),
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.7,
                              color: muted,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                DropdownButtonFormField<String>(
                  initialValue: _reason,
                  decoration: InputDecoration(
                    labelText: l10n.reportReasonLabel,
                    hintText: l10n.reportReasonHint,
                    filled: true,
                    fillColor: fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                  style: TextStyle(
                    fontSize: 15,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                  icon: const Icon(LucideIcons.chevronDown, size: 20),
                  items: _reasons(l10n)
                      .map(
                        (reason) => DropdownMenuItem<String>(
                          value: reason,
                          child: Text(reason),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    setState(() => _reason = value);
                  },
                  validator: (value) =>
                      value == null ? l10n.reportReasonRequired : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _detailsController,
                  minLines: 3,
                  maxLines: 5,
                  style: TextStyle(
                    fontSize: 15,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                  decoration: InputDecoration(
                    labelText: isOther
                        ? l10n.reportDetailsRequiredLabel
                        : l10n.reportDetailsOptionalLabel,
                    hintText: isOther
                        ? l10n.reportDetailsHint
                        : l10n.reportDetailsOptionalHint,
                    filled: true,
                    fillColor: fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                  validator: (value) {
                    // Details are OPTIONAL for the preset reasons,
                    // REQUIRED only when the reason is "أخرى".
                    if (isOther && (value == null || value.trim().isEmpty)) {
                      return l10n.reportDetailsRequired;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 18),
                KhatwaGoldButton(
                  label: l10n.reportSubmitLabel,
                  icon: LucideIcons.send,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GrabHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Container(
        width: 44,
        height: 5,
        decoration: BoxDecoration(
          color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

/// Round stepper button in the bid sheet (HTML `.bid-btn`):
/// 54px, card background, 1px line border, 24px pri icon.
class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return KhatwaPressScale(
      pressedScale: 0.93,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: isDark ? KhatwaColors.darkCard : Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
            ),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 24,
            color: onPressed == null
                ? (isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted)
                : (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald),
          ),
        ),
      ),
    );
  }
}

/// One freeze accordion (HTML `.freeze-acc`): card with a border,
/// 54px header, blue leading icon, chevron that rotates open.
class _FreezeAcc extends StatefulWidget {
  const _FreezeAcc({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  State<_FreezeAcc> createState() => _FreezeAccState();
}

class _FreezeAccState extends State<_FreezeAcc> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      // The ExpansionTile's ink ripple paints on the nearest
      // Material ancestor: without this inner Material the
      // tile's splash would be hidden behind the card colour
      // (and Flutter asserts about it in debug mode).
      child: Material(
        color: isDark ? KhatwaColors.darkCard : Colors.white,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            onExpansionChanged: (expanded) {
              setState(() => _expanded = expanded);
            },
            leading: Icon(
              widget.icon,
              size: 18,
              color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7),
            ),
            title: Text(
              widget.title,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            // HTML `.acc-chev`: 20px Lucide chevron-down, muted,
            // rotating 180° when open. ExpansionTile only rotates
            // its default Material chevron, so the rotation is
            // driven by the expansion state here.
            trailing: AnimatedRotation(
              turns: _expanded ? 0.5 : 0,
              duration: const Duration(milliseconds: 280),
              child: Icon(
                LucideIcons.chevronDown,
                size: 20,
                color: isDark
                    ? KhatwaColors.darkMuted
                    : KhatwaColors.lightMuted,
              ),
            ),
            tilePadding: const EdgeInsets.symmetric(horizontal: 15),
            minTileHeight: 54,
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: widget.children,
          ),
        ),
      ),
    );
  }
}

/// One freeze step (HTML `.freeze-step`): 34px soft-blue icon
/// tile + 13px muted text.
class _FreezeStep extends StatelessWidget {
  const _FreezeStep({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF082F49) : const Color(0xFFE0F2FE),
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: 18,
              color: isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0284C7),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.75,
                color: isDark
                    ? KhatwaColors.darkMuted
                    : KhatwaColors.lightMuted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Disabled freeze action button (HTML `openFreeze` `action` when
/// the freeze cannot be used right now): soft, 54px, centred —
/// `.btn.soft` is a soft background with PRI text, 17px icon.
class _FreezeActionButton extends StatelessWidget {
  const _FreezeActionButton({
    required this.label,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final IconData? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return SizedBox(
      height: 54,
      child: ElevatedButton.icon(
        onPressed: null,
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark
              ? KhatwaColors.darkSoft
              : KhatwaColors.lightSoft,
          foregroundColor: pri,
          disabledBackgroundColor: isDark
              ? KhatwaColors.darkSoft
              : KhatwaColors.lightSoft,
          disabledForegroundColor: pri,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 17),
        label: Text(
          label,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    );
  }
}

/// One row of the HTML `.calc` box: label on one side, bold
/// value on the other.
class _CalcRow extends StatelessWidget {
  const _CalcRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              color: Theme.of(context).brightness == Brightness.dark
                  ? KhatwaColors.darkMuted
                  : KhatwaColors.lightMuted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// Bid-sheet summary line (HTML `#bidSummary`): "اليوم تقرأ حتى
/// الصفحة <b>{to}</b> · غدًا تبدأ من <b>{next}</b>" — 13.5px muted
/// with the two page numbers bold in gold.
class _BidSummaryLine extends StatelessWidget {
  const _BidSummaryLine({required this.toPage, required this.nextPage});

  final int toPage;
  final int nextPage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 13.5,
          height: 1.9,
          color: muted,
          fontFamily: AppTheme.fontFamily,
        ),
        children: <TextSpan>[
          TextSpan(text: '${l10n.bidSummaryReadTo} '),
          TextSpan(
            text: '$toPage',
            style: TextStyle(fontWeight: FontWeight.w800, color: gold),
          ),
          const TextSpan(text: ' · '),
          TextSpan(text: '${l10n.bidSummaryStartFrom} '),
          TextSpan(
            text: '$nextPage',
            style: TextStyle(fontWeight: FontWeight.w800, color: gold),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

/// Gold-soft pill button (HTML `.encourage`): gold-soft bg,
/// gold text, radius 999. The sent state is emerald-soft / ok.
class _EncourageButton extends StatelessWidget {
  const _EncourageButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.sent = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool sent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = sent
        ? (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft)
        : (isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft);
    final foreground = sent
        ? (isDark ? KhatwaColors.successBright : KhatwaColors.success)
        : (isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText);
    return KhatwaPressScale(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Soft danger button (HTML `.btn.danger-soft`).
class _DangerSoftButton extends StatelessWidget {
  const _DangerSoftButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 52,
      child: TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: KhatwaColors.danger),
        label: Text(
          label,
          style: const TextStyle(
            color: KhatwaColors.danger,
            fontWeight: FontWeight.w700,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        style: TextButton.styleFrom(
          backgroundColor: isDark
              ? const Color(0xFF331A16)
              : const Color(0xFFFDECEA),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}

/// Soft emerald button (HTML `.btn.soft`): soft background,
/// pri text, radius 14, min-height 52. Used in the member sheet
/// for "إحصائياتي الكاملة" and for the disabled "شجّعته اليوم"
/// state — the shared `KhatwaOutlineButton` is outlined, which
/// the HTML is not. A disabled soft button keeps its colours
/// (the HTML has no disabled-opacity rule for `.btn`).
class _SoftButton extends StatelessWidget {
  const _SoftButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return SizedBox(
      height: 52,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark
              ? KhatwaColors.darkSoft
              : KhatwaColors.lightSoft,
          foregroundColor: pri,
          disabledBackgroundColor: isDark
              ? KhatwaColors.darkSoft
              : KhatwaColors.lightSoft,
          disabledForegroundColor: pri,
          elevation: 0,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        icon: Icon(icon, size: 17),
        label: Text(
          label,
          style: const TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    );
  }
}

/// One row in the group menu sheet (HTML `.menuitem`).
class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          // HTML `.menuitem`: 15px 6px, 15px w600 title, hairline
          // divider below (added by the sheet, except last).
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 6),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: isDark
                      ? KhatwaColors.darkSoft
                      : KhatwaColors.lightSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 20,
                  color: danger
                      ? KhatwaColors.danger
                      : (isDark
                            ? KhatwaColors.emeraldDark
                            : KhatwaColors.emerald),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: danger ? KhatwaColors.danger : ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Header icon button (HTML `.iconbtn`): 42px circle, card bg,
/// 1px line border. Flat — no shadow.
class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return KhatwaPressScale(
      pressedScale: 0.93,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: isDark ? KhatwaColors.darkCard : Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
            ),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 20,
            color: isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk,
          ),
        ),
      ),
    );
  }
}

/// One of the three group stats (HTML `.gstat`): card, border,
/// radius 18, gold icon, 17px value, 11px muted label. Flat.
class _GroupStat extends StatelessWidget {
  const _GroupStat({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
        decoration: BoxDecoration(
          color: isDark ? KhatwaColors.darkCard : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
          ),
        ),
        child: Column(
          children: <Widget>[
            // HTML `.gstat .m` / `.m{width:22px;height:22px}`.
            Icon(icon, size: 22, color: KhatwaColors.gold),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: isDark
                    ? KhatwaColors.darkMuted
                    : KhatwaColors.lightMuted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One inner group tab (HTML `.gtabs button`): min-height 50,
/// radius 13, icon 17 + label 13.5 w800. Active: emerald bg,
/// white text. Flat — no shadow: the HTML tab shadow spilled
/// onto the card below and the user asked for it removed.
class _GroupTabButton extends StatelessWidget {
  const _GroupTabButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.count,
  });

  final IconData icon;
  final String label;
  final int? count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    // HTML: `.gtabs button.on{background:var(--pri);color:#fff}`
    // in light mode, `color:#07332B` in dark mode — and in dark
    // mode `--pri` is the LIGHT emerald #4CC5A5, so the dark
    // text sits on a light fill. The active FILL itself is now a
    // single sliding thumb painted behind this row (see the call
    // site), so only the label/icon colours live here.
    final activeColor = isDark ? const Color(0xFF07332B) : Colors.white;
    return Expanded(
      child: KhatwaPressScale(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(13),
            child: Container(
              height: 50,
              alignment: Alignment.center,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 17, color: active ? activeColor : muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: active ? activeColor : muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                  if (count != null) ...<Widget>[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? Colors.white.withValues(alpha: 0.22)
                            : (isDark
                                  ? KhatwaColors.darkSoft
                                  : KhatwaColors.lightSoft),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: active
                              ? activeColor
                              : (isDark
                                    ? KhatwaColors.emeraldDark
                                    : KhatwaColors.emerald),
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Success overlay after finishing the wird (HTML `showFx`):
/// dimmed scrim, drawn ring + popping check, title and points.
/// Plays for ~1.75s, then disappears.
/// Animated success / action overlay (HTML `.fx` / `showFx`):
/// dimmed backdrop, a card that pops in with a spring, a 96px
/// ring that draws itself around a coloured icon circle, title
/// + sub, and a short confetti burst.
/// Success overlay after finishing the wird (HTML `showFx`):
/// dimmed scrim, drawn ring + popping check, title and points.
/// Plays for ~1.75s, then disappears.
/// Animated success / action overlay (HTML `.fx` / `showFx`):
/// dimmed blurred backdrop (fade .25s, blur 3px), a card that
/// springs in (.4s, scale .85→1 + rise 18px), a 96px ring that
/// draws itself (.65s) around a 44px icon that pops in (.55s,
/// .25s delay, HTML `fxIconPop` keyframes), title + sub, and the
/// HTML 28-piece confetti fall (1.5s, 340px, 560°).
class _SuccessFx extends StatefulWidget {
  const _SuccessFx({required this.fx});

  final _FxData fx;

  @override
  State<_SuccessFx> createState() => _SuccessFxState();
}

class _SuccessFxState extends State<_SuccessFx>
    with SingleTickerProviderStateMixin {
  static const List<Color> _confettiColors = <Color>[
    Color(0xFFC08A2E),
    Color(0xFFE7C26E),
    Color(0xFF0E5A4F),
    Color(0xFF4CC5A5),
    Colors.white,
  ];

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  /// One confetti piece: horizontal position, fall delay, colour.
  /// Seeded so the burst is identical every run (and in tests).
  /// Delays are in controller units (0..1 over 1900ms):
  /// at most 0.35s, like the HTML. Left and delay use unrelated
  /// golden-ratio multipliers so the pieces scatter randomly
  /// (like the HTML's independent Math.random calls).
  late final List<({double left, double delay, Color color})> _pieces =
      List<({double left, double delay, Color color})>.generate(28, (i) {
        return (
          left: (i * 0.6180339887) % 1.0,
          delay: ((i * 0.3183098861) % 1.0) * 0.35 / 1.9,
          color: _confettiColors[i % _confettiColors.length],
        );
      });

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // In dark mode the default emerald tone is too dark on the
    // dark card — use the bright dark-theme emerald instead.
    // Gold and blue tones are unchanged.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tone = isDark && widget.fx.iconBackground == KhatwaColors.emerald
        ? KhatwaColors.emeraldDark
        : widget.fx.iconBackground;
    return Positioned.fill(
      child: AbsorbPointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 250),
          builder: (context, fade, child) {
            return Opacity(opacity: fade, child: child);
          },
          child: Stack(
            children: <Widget>[
              // HTML .fx backdrop: rgba(5,20,15,.45), no blur (a
              // full-screen blur forces a saveLayer every frame).
              const Positioned.fill(
                child: ColoredBox(color: Color(0x8C05140F)),
              ),
              Align(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 400),
                  curve: const Cubic(0.34, 1.4, 0.64, 1),
                  builder: (context, t, child) {
                    return Transform.translate(
                      offset: Offset(0, 18 * (1 - t)),
                      child: Transform.scale(
                        scale: 0.85 + 0.15 * t,
                        child: child,
                      ),
                    );
                  },
                  child: Container(
                    width: 300,
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        // Confetti spans the whole card, padding
                        // included — like HTML .confetti inset:0
                        // inside .fx-card (overflow:hidden).
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: AnimatedBuilder(
                              animation: _controller,
                              builder: (context, child) {
                                return Stack(
                                  children: <Widget>[
                                    for (final piece in _pieces)
                                      _FxConfettiPiece(
                                        progress:
                                            ((_controller.value - piece.delay) /
                                                    0.79)
                                                .clamp(0.0, 1.0),
                                        left: piece.left,
                                        color: piece.color,
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              SizedBox(
                                width: 96,
                                height: 96,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: <Widget>[
                                    TweenAnimationBuilder<double>(
                                      tween: Tween<double>(begin: 0, end: 1),
                                      duration: const Duration(
                                        milliseconds: 650,
                                      ),
                                      curve: const Cubic(0.16, 1, 0.3, 1),
                                      builder: (context, progress, child) {
                                        return CustomPaint(
                                          size: const Size(96, 96),
                                          painter: _FxRingPainter(
                                            progress: progress,
                                            color: tone,
                                          ),
                                        );
                                      },
                                    ),
                                    TweenAnimationBuilder<double>(
                                      tween: Tween<double>(begin: 0, end: 1),
                                      duration: const Duration(
                                        milliseconds: 800,
                                      ),
                                      builder: (context, t, child) {
                                        // HTML fxIconPop (.55s, .25s delay):
                                        // 0%: scale .3, rotate -14°, opacity 0;
                                        // 60%: scale 1.18, rotate 4°,
                                        // opacity 1;
                                        // 100%: scale 1, rotate 0°.
                                        final delayed = ((t * 800 - 250) / 550)
                                            .clamp(0.0, 1.0);
                                        final double scale;
                                        final double rotation;
                                        final double opacity;
                                        if (delayed <= 0.6) {
                                          final q = Curves.easeOut.transform(
                                            delayed / 0.6,
                                          );
                                          scale = 0.3 + 0.88 * q;
                                          rotation =
                                              (-14 + 18 * q) * 3.14159 / 180;
                                          opacity = q;
                                        } else {
                                          final q = Curves.easeInOut.transform(
                                            (delayed - 0.6) / 0.4,
                                          );
                                          scale = 1.18 - 0.18 * q;
                                          rotation =
                                              (4 - 4 * q) * 3.14159 / 180;
                                          opacity = 1;
                                        }
                                        return Opacity(
                                          opacity: opacity,
                                          child: Transform.rotate(
                                            angle: rotation,
                                            child: Transform.scale(
                                              scale: scale,
                                              child: child,
                                            ),
                                          ),
                                        );
                                      },
                                      child: Icon(
                                        widget.fx.icon,
                                        size: 44,
                                        color: tone,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                widget.fx.title,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.color,
                                  fontFamily: AppTheme.fontFamily,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                widget.fx.sub,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.8,
                                  color: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.color,
                                  fontFamily: AppTheme.fontFamily,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The drawn ring of the success overlay (HTML `.fx .ring`):
/// soft track + coloured arc drawn from the top.
class _FxRingPainter extends CustomPainter {
  const _FxRingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const double radius = 42;
    final trackPaint = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawCircle(center, radius, trackPaint);
    if (progress <= 0) return;
    final progPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      progPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _FxRingPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

/// Rewind-in: the finish button springs back after an undo
/// (HTML `rewindIn`, .52s) — same animation as the Today
/// screen's `_RewindIn`, but with an [enabled] gate so it only
/// plays when the card was actually rewound; otherwise the
/// child is returned unchanged. (Local copy: the Today
/// version is private to its file.)
class _RewindIn extends StatelessWidget {
  const _RewindIn({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: const Cubic(0.34, 1.45, 0.64, 1),
      builder: (context, t, child) {
        return Opacity(
          opacity: t.clamp(0, 1),
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)),
            child: Transform.scale(scale: 0.94 + 0.08 * t, child: child),
          ),
        );
      },
      child: child,
    );
  }
}

/// One confetti piece — the HTML `showFx` burst, exactly:
/// 8×13px, radius 2, one of 5 colours, falling 340px in 1.5s
/// with cubic-bezier(.2,.7,.4,1) easing, rotating 0→560deg
/// and fading 1→0. [progress] is the linear 0..1 fall progress.
class _FxConfettiPiece extends StatelessWidget {
  const _FxConfettiPiece({
    required this.progress,
    required this.left,
    required this.color,
  });

  final double progress;
  final double left;
  final Color color;

  static const Cubic _fallCurve = Cubic(0.2, 0.7, 0.4, 1);

  @override
  Widget build(BuildContext context) {
    final eased = _fallCurve.transform(progress);
    return Positioned(
      left: left * 300,
      top: -12 + eased * 340,
      child: Opacity(
        opacity: 1 - eased,
        child: Transform.rotate(
          angle: eased * 560 * 3.14159 / 180,
          child: Container(
            width: 8,
            height: 13,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

/// Freeze button: the HTML `.freeze-btn` — a glassy blue circle
/// (pale-blue gradient, 1px pale-blue border, 21px #DFF3FF
/// snowflake that slowly spins 0→60° over 9s, like the Today
/// screen's button) with a white count badge (#0369A1 text, 11px)
/// at the bottom inline-start corner. Used: the solid blue
/// gradient; no freezes left: dimmed + desaturated (HTML `.used`
/// / `.none`).
class _FreezeButton extends StatefulWidget {
  const _FreezeButton({
    required this.count,
    required this.used,
    required this.onTap,
  });

  final int count;
  final bool used;
  final VoidCallback onTap;

  @override
  State<_FreezeButton> createState() => _FreezeButtonState();
}

class _FreezeButtonState extends State<_FreezeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  )..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final none = widget.count == 0 && !widget.used;
    final Widget button = KhatwaPressScale(
      pressedScale: 0.9,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey<String>('freeze'),
          onTap: widget.onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: widget.used
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              Color(0xFF38BDF8),
                              Color(0xFF0369A1),
                            ],
                          )
                        : LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            // SOLID (pre-composited over the hero
                            // gradient): this button sits inside the
                            // decorative arc's circle, so a translucent
                            // fill would let the arc show through and
                            // change the button's colour. solidOver()
                            // gives exactly the colour the translucent
                            // gradient had over the plain gradient.
                            colors: <Color>[
                              solidOver(
                                const Color(0x617DD3FC),
                                KhatwaColors.hero,
                              ),
                              solidOver(
                                const Color(0x21FFFFFF),
                                KhatwaColors.hero,
                              ),
                            ],
                          ),
                    border: Border.all(
                      color: solidOver(
                        const Color(0xA6BAE6FD),
                        KhatwaColors.hero,
                      ),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: RotationTransition(
                    turns: Tween<double>(begin: 0, end: 1 / 6).animate(_spin),
                    child: const Icon(
                      LucideIcons.snowflake,
                      size: 21,
                      color: Color(0xFFDFF3FF),
                    ),
                  ),
                ),
                Positioned(
                  bottom: -4,
                  right: -4,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 19,
                      minHeight: 19,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xCC7DD3FC),
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: widget.used
                        ? const Icon(
                            LucideIcons.check,
                            size: 12,
                            color: KhatwaColors.freezeDeep,
                          )
                        : Text(
                            '${widget.count}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: KhatwaColors.freezeDeep,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!none) return button;
    // HTML `.freeze-btn.none`: opacity .55 + grayscale(.5).
    return Opacity(
      opacity: 0.55,
      child: ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.6065,
          0.3575,
          0.036,
          0,
          0,
          0.1065,
          0.8575,
          0.036,
          0,
          0,
          0.1065,
          0.3575,
          0.536,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: button,
      ),
    );
  }
}

/// Wird tab: hero wird card, today's bidders, khatmah card.
/// No "فائز اليوم" card — the HTML has none here.
class _WirdTab extends StatelessWidget {
  const _WirdTab({
    required this.group,
    required this.today,
    required this.finished,
    required this.undoing,
    required this.rewound,
    required this.myBid,
    required this.bidAwarded,
    required this.freezeCount,
    required this.freezeUsed,
    required this.freezeOn,
    required this.biddingOn,
    required this.bidders,
    required this.showAllBidders,
    required this.onToggleShowAll,
    required this.onFinish,
    required this.onUndo,
    required this.onReadNow,
    required this.onBid,
    required this.onFinishBid,
    required this.onFreezeTap,
  });

  final UiGroup group;
  final TodayWirdView today;
  final bool finished;
  final bool undoing;
  final bool rewound;
  final int myBid;
  final int bidAwarded;
  final int freezeCount;
  final bool freezeUsed;

  /// Admin kill-switches: freeze off hides the freeze button,
  /// bidding off hides the bid buttons and the bidders card.
  final bool freezeOn;
  final bool biddingOn;
  final List<UiMember> bidders;
  final bool showAllBidders;
  final VoidCallback onToggleShowAll;
  final VoidCallback onFinish;
  final VoidCallback onUndo;
  final VoidCallback onReadNow;
  final VoidCallback onBid;
  final VoidCallback onFinishBid;
  final VoidCallback onFreezeTap;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: <Widget>[
        _HeroWirdCard(
          today: today,
          finished: finished,
          undoing: undoing,
          rewound: rewound,
          myBid: myBid,
          bidAwarded: bidAwarded,
          freezeCount: freezeCount,
          freezeUsed: freezeUsed,
          freezeOn: freezeOn,
          biddingOn: biddingOn,
          onFinish: onFinish,
          onUndo: onUndo,
          onReadNow: onReadNow,
          onBid: onBid,
          onFinishBid: onFinishBid,
          onFreezeTap: onFreezeTap,
        ),
        const SizedBox(height: 14),
        if (biddingOn)
          _BiddersCard(
            bidders: bidders,
            showAll: showAllBidders,
            onToggleShowAll: onToggleShowAll,
            onBid: onBid,
          ),
        _KhatmahCard(group: group, today: today),
      ],
    );
  }
}

/// Hero wird card (HTML `.gwird-card`): gradient 160deg
/// #0E4F45 → #0A3A33, radius 24, padding 18, decorative ring
/// top-left, freeze button absolute top-left, "ورد اليوم",
/// big page range 40px, gold surah sub-line, gold finish button
/// or done box, and the two soft buttons.
class _HeroWirdCard extends StatelessWidget {
  const _HeroWirdCard({
    required this.today,
    required this.finished,
    required this.undoing,
    required this.rewound,
    required this.myBid,
    required this.bidAwarded,
    required this.freezeCount,
    required this.freezeUsed,
    required this.freezeOn,
    required this.biddingOn,
    required this.onFinish,
    required this.onUndo,
    required this.onReadNow,
    required this.onBid,
    required this.onFinishBid,
    required this.onFreezeTap,
  });

  final TodayWirdView today;
  final bool finished;
  final bool undoing;
  final bool rewound;
  final int myBid;
  final int bidAwarded;
  final int freezeCount;
  final bool freezeUsed;

  /// Admin kill-switches (see [_WirdTab]).
  final bool freezeOn;
  final bool biddingOn;
  final VoidCallback onFinish;
  final VoidCallback onUndo;
  final VoidCallback onReadNow;
  final VoidCallback onBid;
  final VoidCallback onFinishBid;
  final VoidCallback onFreezeTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pendingBid = myBid - bidAwarded;
    final range = '${today.fromPage} ← ${today.toPage + myBid}';
    final bidSuffix = myBid > 0
        ? ' (${l10n.bidWord} +$myBid '
              '${pendingBid > 0 ? l10n.bidNotFinishedYet : l10n.bidDoneWord})'
        : '';
    final sub = '${today.pageCount + myBid} ${l10n.pages}$bidSuffix';
    return Stack(
      // The gradient card below clips the decorative arc to its
      // rounded rect (like HTML overflow:hidden); the outer Stack
      // itself stays unclipped so the freeze button's badge can
      // hang outside the card.
      clipBehavior: Clip.none,
      children: <Widget>[
        Container(
          // Clips the decorative arc to the card's rounded rect
          // (like HTML overflow:hidden): the arc's band ends sit
          // outside the card and are cut here, so the arc reads as
          // connected to the top and left edges.
          clipBehavior: Clip.antiAlias,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-0.34, -1),
              end: Alignment(0.34, 1),
              colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
            ),
            borderRadius: BorderRadius.all(Radius.circular(24)),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // Decorative arc, BEHIND the card content — the HTML
              // `.gwird-card::after` ring, drawn as an arc ONLY
              // (see HeroArc): a 150px circle at top:-40px,
              // inset-inline-end:-40px (the LEFT edge in RTL),
              // border 26px rgba(255,255,255,.06). The arc enters
              // through the top edge and exits through the left
              // edge; nothing is drawn outside the card, in light
              // or dark mode — no full circle, no clipping. (The
              // old 180px whole circle sat UNDER this opaque
              // gradient, so it was invisible. This Stack fills
              // the card — the padding moved onto the content
              // below — so these are card coordinates.)
              const HeroArc(
                diameter: 150,
                top: -40,
                left: -40,
                strokeWidth: 26,
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.wirdToday,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 15,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      range,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 2),
                    RichText(
                      text: TextSpan(
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 15,
                          fontFamily: AppTheme.fontFamily,
                        ),
                        children: <TextSpan>[
                          TextSpan(
                            text: today.surahName,
                            style: const TextStyle(
                              color: Color(0xFFE7C26E),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(text: ' · $sub'),
                        ],
                      ),
                    ),
                    if (finished) ...<Widget>[
                      const SizedBox(height: 14),
                      AnimatedOpacity(
                        opacity: undoing ? 0 : 1,
                        duration: const Duration(milliseconds: 380),
                        child: AnimatedScale(
                          scale: undoing ? 0.96 : 1,
                          duration: const Duration(milliseconds: 380),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  LucideIcons.badgeCheck,
                                  size: 22,
                                  color: Color(0xFFE7C26E),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        l10n.wirdFinishedTitle,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          fontFamily: AppTheme.fontFamily,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        l10n.pointsEarnedToday(
                                          today.pointsEarned + bidAwarded * 10,
                                        ),
                                        style: const TextStyle(
                                          color: Color(0xFFCFE8DD),
                                          fontSize: 12.5,
                                          fontFamily: AppTheme.fontFamily,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                KhatwaPressScale(
                                  child: InkWell(
                                    key: const ValueKey<String>('undo'),
                                    onTap: onUndo,
                                    borderRadius: BorderRadius.circular(99),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.14,
                                        ),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          const Icon(
                                            LucideIcons.undo,
                                            size: 16,
                                            color: Colors.white,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            l10n.undo,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              fontFamily: AppTheme.fontFamily,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (biddingOn && pendingBid > 0) ...<Widget>[
                        const SizedBox(height: 10),
                        // HTML `.pending-bid-strip`: white-14% box
                        // with a 1.5px dashed gold border, a gold-2
                        // clock, and a solid gold pill button.
                        CustomPaint(
                          painter: _DashedBorderPainter(
                            color: const Color(0xBFE7C26E),
                            radius: 14,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  LucideIcons.clock,
                                  size: 18,
                                  color: Color(0xFFE7C26E),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    l10n.pendingBidStrip(pendingBid),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                KhatwaPressScale(
                                  child: Material(
                                    color: KhatwaColors.gold,
                                    borderRadius: BorderRadius.circular(999),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      key: const ValueKey<String>('finishBid'),
                                      onTap: onFinishBid,
                                      borderRadius: BorderRadius.circular(999),
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          minHeight: 42,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 9,
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          l10n.finishBidNow,
                                          style: const TextStyle(
                                            color: Color(0xFF3D2C05),
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            fontFamily: AppTheme.fontFamily,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else ...<Widget>[
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: _HeroSoftButton(
                                label: l10n.readNow,
                                icon: LucideIcons.bookOpen,
                                onPressed: onReadNow,
                              ),
                            ),
                            if (biddingOn) ...<Widget>[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _HeroSoftButton(
                                  label: l10n.bid,
                                  icon: LucideIcons.circlePlus,
                                  onPressed: onBid,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ] else ...<Widget>[
                      const SizedBox(height: 14),
                      _RewindIn(
                        enabled: rewound,
                        child: KhatwaPressScale(
                          child: InkWell(
                            key: const ValueKey<String>('finishWird'),
                            onTap: onFinish,
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              height: 52,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: <Color>[
                                    Color(0xFFD9B45C),
                                    KhatwaColors.gold,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  const Icon(
                                    LucideIcons.circleCheck,
                                    size: 20,
                                    color: Color(0xFF3D2C05),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    myBid > 0
                                        ? l10n.finishWirdAndBid
                                        : l10n.finishWird,
                                    style: const TextStyle(
                                      color: Color(0xFF3D2C05),
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _HeroSoftButton(
                              label: l10n.readNow,
                              icon: LucideIcons.bookOpen,
                              onPressed: onReadNow,
                            ),
                          ),
                          if (biddingOn) ...<Widget>[
                            const SizedBox(width: 8),
                            Expanded(
                              child: _HeroSoftButton(
                                label: myBid > 0
                                    ? l10n.bidded(myBid)
                                    : l10n.bid,
                                icon: LucideIcons.circlePlus,
                                onPressed: onBid,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        // Freeze button, absolute top-left (inline-end in RTL).
        // Admin kill-switch: freeze off → no button at all.
        if (freezeOn)
          Positioned(
            top: 14,
            left: 14,
            child: _FreezeButton(
              count: freezeCount,
              used: freezeUsed,
              onTap: onFreezeTap,
            ),
          ),
      ],
    );
  }
}

/// Soft white-on-hero button (HTML `.hero-soft`).
class _HeroSoftButton extends StatelessWidget {
  const _HeroSoftButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 20, color: Colors.white),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "مزايدو اليوم" card (HTML `.bidders-card`): gavel header +
/// count pill, two sub-sections (finished / pending), ranked
/// rows, collapse after the first three, NO progress bar.
class _BiddersCard extends StatelessWidget {
  const _BiddersCard({
    required this.bidders,
    required this.showAll,
    required this.onToggleShowAll,
    required this.onBid,
  });

  final List<UiMember> bidders;
  final bool showAll;
  final VoidCallback onToggleShowAll;
  final VoidCallback onBid;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final visible = showAll ? bidders : bidders.take(3).toList();
    // HTML `openGroup`: the sub-section headers are rendered
    // whenever their list is non-empty — the pending header stays
    // visible even while its rows are collapsed ("extra").
    final allDone = bidders.where((m) => m.bidFinished).toList();
    final allPending = bidders.where((m) => !m.bidFinished).toList();
    final visibleDone = visible.where((m) => m.bidFinished).toList();
    final visiblePending = visible.where((m) => !m.bidFinished).toList();
    final bidderWord = bidders.length == 1
        ? l10n.bidderSingular
        : l10n.bidderPlural;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(LucideIcons.gavel, size: 20, color: KhatwaColors.gold),
              const SizedBox(width: 8),
              Text(
                l10n.todaysBidders,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? KhatwaColors.goldSoftDark
                      : KhatwaColors.goldSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${bidders.length} '
                  '$bidderWord',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? KhatwaColors.goldTextDark
                        : KhatwaColors.goldText,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          if (bidders.isEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.noBiddersYet,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                _EncourageButton(
                  label: l10n.bidFirstCta,
                  icon: LucideIcons.gavel,
                  onPressed: onBid,
                ),
              ],
            ),
          ] else ...<Widget>[
            if (allDone.isNotEmpty) ...<Widget>[
              _BiddersSub(title: l10n.biddersFinishedSub),
              for (int i = 0; i < visibleDone.length; i++)
                _BidderRow(
                  member: visibleDone[i],
                  rank: bidders.indexOf(visibleDone[i]) + 1,
                  pending: false,
                  firstInSection: i == 0,
                ),
            ],
            if (allPending.isNotEmpty) ...<Widget>[
              _BiddersSub(title: l10n.biddersPendingSub),
              for (int i = 0; i < visiblePending.length; i++)
                _BidderRow(
                  member: visiblePending[i],
                  rank: bidders.indexOf(visiblePending[i]) + 1,
                  pending: true,
                  firstInSection: i == 0,
                ),
            ],
            if (bidders.length > 3)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    key: const ValueKey<String>('showAllBidders'),
                    onPressed: onToggleShowAll,
                    style: TextButton.styleFrom(
                      backgroundColor: isDark
                          ? KhatwaColors.darkSoft
                          : KhatwaColors.lightSoft,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                      minimumSize: const Size.fromHeight(46),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          showAll
                              ? l10n.hideRemainingBidders
                              : '${l10n.showAllBidders} (${bidders.length})',
                          style: TextStyle(
                            color: isDark
                                ? KhatwaColors.emeraldDark
                                : KhatwaColors.emerald,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                        const SizedBox(width: 6),
                        AnimatedRotation(
                          turns: showAll ? 0.5 : 0,
                          duration: const Duration(milliseconds: 300),
                          child: Icon(
                            LucideIcons.chevronDown,
                            size: 16,
                            color: isDark
                                ? KhatwaColors.emeraldDark
                                : KhatwaColors.emerald,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Sub-section label inside the bidders card (HTML `.bidders-sub`):
/// 12px extra-bold muted, 12px above / 4px below. (HTML's
/// `:first-of-type{margin-top:0}` is already covered here: the
/// HTML header supplies the 12px below itself, Flutter's does
/// not, so the sub keeps its 12px top margin in both positions.)
class _BiddersSub extends StatelessWidget {
  const _BiddersSub({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// One bidder row (HTML `.bidder-row`): rank circle (gold for the
/// first row of EACH sub-section — HTML `.bidder-row:first-child`
/// applies per `.bidder-rows` container — clock for a pending
/// bidder), 36px avatar, name + state line, gold +N pill —
/// finished: gold gradient; pending: transparent with a dashed
/// gold border. NO progress bar.
class _BidderRow extends StatelessWidget {
  const _BidderRow({
    required this.member,
    required this.rank,
    required this.pending,
    this.firstInSection = false,
  });

  final UiMember member;
  final int rank;
  final bool pending;
  final bool firstInSection;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMe = member.isCurrentUser;
    final Widget row = Row(
      children: <Widget>[
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: firstInSection
                ? KhatwaColors.gold
                : (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: pending
              ? Icon(
                  LucideIcons.clock,
                  size: 12,
                  color: firstInSection
                      ? const Color(0xFF1B1405)
                      : (isDark
                            ? KhatwaColors.emeraldDark
                            : KhatwaColors.emerald),
                )
              : Text(
                  '$rank',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: firstInSection
                        ? const Color(0xFF1B1405)
                        : (isDark
                              ? KhatwaColors.emeraldDark
                              : KhatwaColors.emerald),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
        ),
        const SizedBox(width: 11),
        CircleAvatar(
          radius: 18,
          backgroundColor: member.color,
          child: Text(
            member.name.characters.first,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                member.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    pending ? LucideIcons.clock : LucideIcons.check,
                    size: 12,
                    color: pending
                        ? (isDark
                              ? KhatwaColors.darkMuted
                              : KhatwaColors.lightMuted)
                        : (isDark
                              ? KhatwaColors.successBright
                              : KhatwaColors.success),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    pending
                        ? l10n.bidderPendingState
                        : l10n.bidderFinishedState,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: pending
                          ? (isDark
                                ? KhatwaColors.darkMuted
                                : KhatwaColors.lightMuted)
                          : (isDark
                                ? KhatwaColors.successBright
                                : KhatwaColors.success),
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (pending)
          CustomPaint(
            painter: _DashedBorderPainter(
              color: KhatwaColors.gold,
              radius: 999,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              child: Text(
                '+${member.bidPages ?? 0}',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: isDark
                      ? KhatwaColors.goldTextDark
                      : KhatwaColors.goldText,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFFE7C26E), KhatwaColors.gold],
              ),
              borderRadius: BorderRadius.all(Radius.circular(999)),
            ),
            child: Text(
              '+${member.bidPages ?? 0}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF3D2C05),
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
      ],
    );
    return Opacity(
      opacity: pending ? 0.78 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: isMe
              ? (isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: row,
      ),
    );
  }
}

/// Khatmah card (HTML `.khatmah-card`): 92px ring, Juz chip,
/// three stat boxes, 30 Juz segments, الفاتحة / الناس labels.
class _KhatmahCard extends StatelessWidget {
  const _KhatmahCard({required this.group, required this.today});

  final UiGroup group;
  final TodayWirdView today;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final percent = group.khatmahPercent;
    final currentJuz = (today.toPage / 604 * 30).ceil().clamp(1, 30);
    final left = (604 - today.toPage).clamp(0, 604);
    final days = (left / group.pagesPerDay).ceil();
    final filledSegs = (percent * 30).round();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: line),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 92,
                height: 92,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: percent),
                      duration: const Duration(milliseconds: 700),
                      curve: const Cubic(0.2, 0.85, 0.25, 1),
                      builder: (context, value, child) {
                        return SizedBox(
                          width: 92,
                          height: 92,
                          child: CircularProgressIndicator(
                            value: value,
                            strokeWidth: 9,
                            // Rounded arc ends (explicit task
                            // requirement) — the HTML `.kh-ring
                            // .prog` comment that claimed butt
                            // ends was overridden: round caps.
                            strokeCap: StrokeCap.round,
                            color: KhatwaColors.gold,
                            backgroundColor: soft,
                          ),
                        );
                      },
                    ),
                    Text(
                      '${(percent * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.khatmahProgress,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 3),
                    // Which round this is: the group's khatmah is a series of
                    // rounds («حلقة الختمة»), not a single pass, and the number
                    // comes from the group row.
                    Text(
                      l10n.khatmahRound(group.khatmahNumber),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: soft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${l10n.juz} $currentJuz / 30',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? KhatwaColors.emeraldDark
                              : KhatwaColors.emerald,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: <Widget>[
                _KhStat(value: '${today.toPage}', label: l10n.currentPageLabel),
                _KhDivider(),
                _KhStat(value: '$left', label: l10n.pagesLeftLabel),
                _KhDivider(),
                _KhStat(value: '$days', label: l10n.daysToKhatmah),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              for (int i = 0; i < 30; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: i < filledSegs - 1
                          ? (isDark
                                ? KhatwaColors.emeraldDark
                                : KhatwaColors.emerald)
                          : i == filledSegs - 1
                          ? KhatwaColors.gold
                          : soft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 7),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                l10n.firstSurahLabel,
                style: TextStyle(
                  fontSize: 11,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              Text(
                l10n.lastSurahLabel,
                style: TextStyle(
                  fontSize: 11,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KhStat extends StatelessWidget {
  const _KhStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).brightness == Brightness.dark
                  ? KhatwaColors.darkMuted
                  : KhatwaColors.lightMuted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

class _KhDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 1,
      height: 32,
      color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
    );
  }
}

/// Members tab (HTML `#gpanel-members`): "الأعضاء اليوم" +
/// done-count pill, one card with avatar + status badge rows,
/// role chip + bid badge, done pill / encourage button.
class _MembersTab extends StatelessWidget {
  const _MembersTab({
    required this.members,
    required this.doneCount,
    required this.isAdmin,
    required this.encourageOn,
    required this.encouragedIds,
    required this.onMemberTap,
    required this.onEncourage,
  });

  final List<UiMember> members;
  final int doneCount;
  final bool isAdmin;

  /// Admin kill-switch: encouraging off hides every شجّعه button.
  final bool encourageOn;
  final Set<String> encouragedIds;
  final ValueChanged<UiMember> onMemberTap;
  final ValueChanged<UiMember> onEncourage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              l10n.membersToday,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(
                color: isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                // HTML `#gdDoneCount`: "5/8 أنجزوا" — the arb
                // `doneOfTotal` says "أنهوا" instead.
                l10n.doneOfTotalFinished(doneCount, members.length),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? KhatwaColors.emeraldDark
                      : KhatwaColors.emerald,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: line),
          ),
          child: Column(
            children: <Widget>[
              for (int i = 0; i < members.length; i++) ...<Widget>[
                if (i > 0) Divider(height: 1, color: line),
                _MemberRow(
                  member: members[i],
                  isAdmin: isAdmin,
                  encourageOn: encourageOn,
                  encouraged: encouragedIds.contains(members[i].id),
                  onTap: () => onMemberTap(members[i]),
                  onEncourage: () => onEncourage(members[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One member row (HTML `.member`): avatar with a status badge
/// (green check / grey clock), name + role chip + bid badge,
/// status line, and a done pill / encourage button tail.
class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.isAdmin,
    required this.encourageOn,
    required this.encouraged,
    required this.onTap,
    required this.onEncourage,
  });

  final UiMember member;
  final bool isAdmin;

  /// Admin kill-switch: encouraging off hides the شجّعه button.
  final bool encourageOn;
  final bool encouraged;
  final VoidCallback onTap;
  final VoidCallback onEncourage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFinished = member.status == MemberStatus.finished;
    final isMe = member.isCurrentUser;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final statusText = isFinished
        ? (member.finishedAt == null
              ? l10n.finished
              : l10n.finishedAtLabel(member.finishedAt!))
        : l10n.notFinishedToday;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(14),
                child: Row(
                  children: <Widget>[
                    Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: member.color,
                          child: Text(
                            member.name.characters.first,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: -2,
                          left: -2,
                          child: Container(
                            width: 21,
                            height: 21,
                            decoration: BoxDecoration(
                              color: isFinished
                                  ? KhatwaColors.success
                                  : const Color(0xFF9DB0A6),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isDark
                                    ? KhatwaColors.darkCard
                                    : Colors.white,
                                width: 2.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              isFinished
                                  ? LucideIcons.check
                                  : LucideIcons.clock,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    // 6px (was 8): the name is 15px now and the
                    // badge beside it is wide — every pixel counts
                    // so the full name still fits.
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              // Loose fit: the name takes only its
                              // own width, so the bid badge sits
                              // IMMEDIATELY after it — a tight
                              // Flexible expands to fill the row and
                              // pushes the badge to the far end,
                              // leaving the big gap the user saw.
                              Flexible(
                                child: Text(
                                  member.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    // 15px: the member name is a
                                    // little bigger at the user's
                                    // request. It still fits beside
                                    // the wide badge because the
                                    // badge is in tight mode (less
                                    // horizontal padding) and the
                                    // avatar gap is 6px.
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                              ),
                              if (isMe && isAdmin) ...<Widget>[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? KhatwaColors.goldSoftDark
                                        : KhatwaColors.goldSoft,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    // HTML `rolechip`: "مشرف" (no "ال").
                                    l10n.supervisorRole,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: isDark
                                          ? KhatwaColors.goldTextDark
                                          : KhatwaColors.goldText,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                ),
                              ],
                              if ((member.bidPages ?? 0) > 0) ...<Widget>[
                                // The bid badge sits exactly like
                                // the "مشرف" chip: in the same name
                                // line, directly after the name —
                                // and after the "مشرف" chip when
                                // the member is an admin (HTML
                                // `.mname`: name + rolechip +
                                // bidBadge in one inline span).
                                // 1px gap, tight mode so the badge
                                // paints centred on the name line
                                // without stretching the row (the
                                // old 55px badge pushed the status
                                // line a whole empty line down).
                                const SizedBox(width: 1),
                                _BidBadge(
                                  entry: UiRankingEntry(
                                    rank: 0,
                                    member: member,
                                    points: member.points,
                                    pagesRead: 0,
                                    isCurrentUser: isMe,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 12,
                              color: muted,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (isFinished)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
              decoration: BoxDecoration(
                color: isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    LucideIcons.check,
                    size: 15,
                    color: isDark
                        ? KhatwaColors.successBright
                        : KhatwaColors.success,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    l10n.finished,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? KhatwaColors.successBright
                          : KhatwaColors.success,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            )
          else if (isMe)
            const SizedBox.shrink()
          else if (!encourageOn)
            const SizedBox.shrink()
          else if (encouraged)
            _EncourageButton(
              label: l10n.encouragedLabel,
              icon: LucideIcons.check,
              sent: true,
              onPressed: null,
            )
          else
            Builder(
              builder: (buttonContext) => _EncourageButton(
                label: l10n.encourage,
                icon: LucideIcons.heart,
                onPressed: () {
                  unawaited(KhatwaHeart.burst(buttonContext));
                  onEncourage();
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// The bid ("مزايدة") badge shared by the Members and Ranking
/// rows — one widget, so the two lists can never drift apart.
///
/// Both call sites use the Ranking reference configuration:
/// [KhatwaBidBadge] in name-line tight mode with
/// [KhatwaBidBadge.moderate] (13px text / 15px icons).
class _BidBadge extends StatelessWidget {
  const _BidBadge({required this.entry});

  /// The ranking entry whose member carries the bid.
  final UiRankingEntry entry;

  @override
  Widget build(BuildContext context) {
    return KhatwaBidBadge(
      entry: entry,
      small: false,
      tight: true,
      moderate: true,
    );
  }
}

/// Read-only member profile opened by tapping a Ranking row.
///
/// Purely informational: avatar, name, ranking numbers (position,
/// points, streak) and the group name. It has NO button and
/// nothing tappable — no encourage / finish / report / block — and
/// is dismissed by dragging down or tapping outside.
class _ReadOnlyProfileSheet extends StatelessWidget {
  const _ReadOnlyProfileSheet({
    required this.entry,
    required this.groupName,
    required this.roleLabel,
  });

  /// The ranking entry shown (position, points, streak).
  final UiRankingEntry entry;

  /// The group the member is being viewed in.
  final String groupName;

  /// "مشرف" / "عضو" for the sub-line.
  final String roleLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final member = entry.member;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _GrabHandle(),
              const SizedBox(height: 12),
              CircleAvatar(
                radius: 31,
                backgroundColor: member.color,
                child: Text(
                  member.name.characters.first,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w700,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                entry.isCurrentUser
                    ? '${member.name} ${l10n.youInParens}'
                    : member.name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                // Reuses the member-sheet sub-line: role + group
                // name + wird status — no new strings.
                l10n.memberSheetSub(
                  groupName,
                  roleLabel,
                  member.status == MemberStatus.finished
                      ? l10n.finishedToday
                      : l10n.notFinishedWirdToday,
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: <Widget>[
                  StatBlock(value: '${entry.rank}', label: l10n.ranking),
                  StatBlock(value: '${entry.points}', label: l10n.points),
                  StatBlock(value: '${member.streak}', label: l10n.streak),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark ? KhatwaColors.darkCard : Colors.white,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: <Widget>[
                    _CalcRow(
                      label: l10n.wirdStatusLabel,
                      value: member.status == MemberStatus.finished
                          ? l10n.wirdDoneStatus
                          : l10n.wirdPendingStatus,
                    ),
                    _CalcRow(
                      label: l10n.lastActivityLabel,
                      value: member.status == MemberStatus.finished
                          ? l10n.finishedAtLabel(member.finishedAt ?? '')
                          : l10n.notFinishedToday,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Group ranking tab: the HTML group-detail ranking rows.
///
/// A header (trophy tile + "ترتيب المجموعة اليوم" + your rank
/// pill), then one tappable row per member, ranked by the HTML's
/// one comprehensive `rankScore` (day multiplier 1).
/// * Rank 1 AND finished: a deep emerald card with a plain gold
///   crown icon at the end (HTML `.crown-ic`), white text and
///   light chips; with a gold inset ring when it is you.
/// * Ranks 1–3: gold / silver / bronze gradient rank circles
///   and avatar rings. First place's avatar is 52px with a gold
///   border; a pending member's avatar is desaturated.
/// * Meta chips: finish time ("أنهى 6:12 صباحًا") with a check,
///   or "لم يُنهِ بعد" with a dashed outline, plus the streak
///   chip with a gold flame.
/// * "أنت" chip next to the name (gold on the first-place card).
/// No points shown, no explanation text, no progress bar.
/// Tapping a row opens a READ-ONLY profile sheet (no actions).
/// NO shadow on any row, and none on the first-place card:
/// HTML `.grank2` has 0 2 10 on every row and 0 14 30
/// rgba(7,66,51,.28) on the first-place card, but that shadow
/// spilled below the first-place card onto the second place and
/// the user reported it as a defect. Flat cards, 1px borders
/// only; the first-place card gets an extra 16px gap below it
/// instead (see _RankingTab). The "me" row keeps its inset 1px
/// emerald border (1.5px here, the closest Flutter equivalent
/// to border + inset shadow).
/// The ranking could not be read: one clean sentence and a retry. Never an
/// empty list pretending the group has no scores.
class _RankingError extends StatelessWidget {
  const _RankingError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(LucideIcons.trophy, size: 34, color: pri),
            const SizedBox(height: 12),
            Text(
              l10n.errorGeneric,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onRetry,
              child: Text(
                l10n.retry,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: pri,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankingTab extends StatelessWidget {
  const _RankingTab({
    required this.entries,
    required this.isAdmin,
    required this.rankVisible,
    required this.onMemberTap,
  });

  final List<UiRankingEntry> entries;

  /// The signed-in user is a group admin: the admin member gets
  /// the "مشرف" chip beside his name (HTML `.mname`).
  final bool isAdmin;

  /// Admin kill-switch: ranking hidden → no rows at all, just the
  /// admin's note (the tab button is hidden too, see build()).
  final bool rankVisible;
  final ValueChanged<UiRankingEntry> onMemberTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (!rankVisible) {
      return Center(
        child: Text(
          l10n.rankingHiddenByAdmin,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, fontFamily: AppTheme.fontFamily),
        ),
      );
    }
    final ranked = entries;
    if (ranked.isEmpty) {
      return Center(child: Text(l10n.noRankingYet));
    }
    final myIndex = ranked.indexWhere((e) => e.isCurrentUser);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: <Widget>[
        _RankHead(myRank: myIndex >= 0 ? myIndex + 1 : null),
        const SizedBox(height: 12),
        for (final UiRankingEntry entry in ranked)
          Padding(
            // The first-place card sits 16px above the second
            // row, not 8: its dark emerald card must not press
            // on — or read as a shadow over — the second place.
            // The card itself is flat (boxShadow: null in
            // _GroupRankRow); the extra gap is what keeps the
            // two cards visually separate in both themes.
            padding: EdgeInsets.only(bottom: entry.rank == 1 ? 16 : 8),
            child: _GroupRankRow(
              entry: entry,
              isAdmin: isAdmin,
              onTap: () => onMemberTap(entry),
            ),
          ),
      ],
    );
  }
}

/// `.rank-head`: a 36px gold-soft rounded-square trophy tile,
/// the title, and a pill with your rank.
class _RankHead extends StatelessWidget {
  const _RankHead({required this.myRank});

  final int? myRank;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Row(
      children: <Widget>[
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Icon(
            LucideIcons.trophy,
            size: 19,
            color: isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            l10n.groupRankToday,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ),
        if (myRank != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              l10n.myRankPosition(myRank!),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: isDark
                    ? KhatwaColors.goldTextDark
                    : KhatwaColors.goldText,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
      ],
    );
  }
}

/// One group ranking row (HTML `.grank2`): rank circle, avatar,
/// name + bid badge + "أنت" chip, finish-time and streak chips.
/// First place (when finished) is the deep emerald card.
class _GroupRankRow extends StatelessWidget {
  const _GroupRankRow({
    required this.entry,
    required this.isAdmin,
    required this.onTap,
  });

  final UiRankingEntry entry;

  /// The signed-in user is a group admin: the admin member gets
  /// the "مشرف" chip beside his name, before the bid badge.
  final bool isAdmin;
  final VoidCallback onTap;

  static const Color _gold2 = Color(0xFFE7C26E);
  static const Color _darkText = Color(0xFF3D2C05);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final member = entry.member;
    final done = member.status == MemberStatus.finished;
    final isFirst = entry.rank == 1 && done;
    final isMe = entry.isCurrentUser;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final avatarSize = entry.rank == 1 ? 43.0 : 44.0;

    // HTML `.grank2 .mava`: a 2px card ring + a 3.5px outer ring —
    // silver for #2, bronze for #3, line colour otherwise. First
    // place instead has the 2.5px gold border and no ring.
    final avatarRing = entry.rank == 2
        ? (isDark ? const Color(0xFF3D5047) : const Color(0xFFC7D5CD))
        : entry.rank == 3
        ? (isDark ? const Color(0xFF6B4E24) : const Color(0xFFE3B77E))
        : line;
    final Widget avatar = Container(
      width: avatarSize,
      height: avatarSize,
      decoration: BoxDecoration(
        color: member.color,
        shape: BoxShape.circle,
        border: Border.all(
          color: entry.rank == 1 ? _gold2 : cardColor,
          width: entry.rank == 1 ? 2.5 : 2,
        ),
        boxShadow: entry.rank == 1
            ? null
            : <BoxShadow>[
                BoxShadow(color: avatarRing, blurRadius: 0, spreadRadius: 1.5),
              ],
      ),
      alignment: Alignment.center,
      child: Text(
        member.name.characters.first,
        style: TextStyle(
          color: Colors.white,
          fontSize: entry.rank == 1 ? 23 : 19,
          fontWeight: FontWeight.w700,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );

    final Widget content = Row(
      children: <Widget>[
        _RankCircle(rank: entry.rank),
        // 8px on the first-place row (11 elsewhere): the
        // enlarged badge beside the name needs the room so
        // the name stays whole.
        SizedBox(width: isFirst ? 8 : 11),
        if (done)
          avatar
        else
          ColorFiltered(
            colorFilter: const ColorFilter.matrix(<double>[
              0.646,
              0.322,
              0.032,
              0,
              0,
              0.096,
              0.872,
              0.032,
              0,
              0,
              0.096,
              0.322,
              0.582,
              0,
              0,
              0,
              0,
              0,
              1,
              0,
            ]),
            child: avatar,
          ),
        // 8px on the first-place row (11 elsewhere): the
        // enlarged badge beside the name needs the room so
        // the name stays whole.
        SizedBox(width: isFirst ? 8 : 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  // Loose fit: the name takes only its own width,
                  // so the bid badge sits IMMEDIATELY after it.
                  Flexible(
                    child: Text(
                      member.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        // 16px on every ranking row: the user said
                        // the name was very small. At 16px
                        // "أحمد الخطيب" is ~90px and still fits
                        // beside the badge (name 90 + badge ~107 <
                        // ~215px column on first place).
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        // White only on the dark gold-soft card: on
                        // the light gold-soft card the name is ink
                        // (HTML `.grank2.first` sets no colour in
                        // light mode — it inherits the row ink).
                        color: isFirst && isDark ? Colors.white : ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                  // Order in the name line, exactly like the
                  // "مشرف" chip in the Members tab and the HTML
                  // `.mname` span: name → "مشرف" chip (admin
                  // only) → bid badge → "أنت" chip. The badge
                  // sits directly after the name, or directly
                  // after the "مشرف" chip when the member is an
                  // admin. Tight mode so the badge paints centred
                  // on the name line without stretching the row
                  // (the old 55px badge pushed the chips a whole
                  // empty line down). It must NOT go on its own
                  // line under the name.
                  if (isMe && isAdmin) ...<Widget>[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        // HTML `rolechip`: "مشرف" (no "ال"). On
                        // the first-place card it uses the gold
                        // chip like the "أنت" chip there.
                        color: isFirst
                            ? _gold2
                            : (isDark
                                  ? KhatwaColors.goldSoftDark
                                  : KhatwaColors.goldSoft),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        l10n.supervisorRole,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: isFirst
                              ? _darkText
                              : (isDark
                                    ? KhatwaColors.goldTextDark
                                    : KhatwaColors.goldText),
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                  if ((member.bidPages ?? 0) > 0) ...<Widget>[
                    // NO gap: the badge touches the name (or the
                    // "مشرف" chip) directly — the user said it
                    // still looked detached with even a 1px gap.
                    // Same shared [_BidBadge] as the Members row.
                    _BidBadge(entry: entry),
                  ],
                  if (isMe) ...<Widget>[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        // Dark theme: a solid pri chip uses the bright
                        // emerald fill with dark text, like the
                        // active group tab and the HTML `.chip.on`.
                        color: isFirst
                            ? _gold2
                            : (isDark
                                  ? KhatwaColors.emeraldDark
                                  : KhatwaColors.emerald),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        l10n.you,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: isFirst
                              ? _darkText
                              : (isDark
                                    ? const Color(0xFF07332B)
                                    : Colors.white),
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  if (done)
                    _GrankChip(
                      icon: LucideIcons.check,
                      label: l10n.finishedAtLabel(entry.finishedAt ?? ''),
                      variant: _GrankChipVariant.ok,
                      // Light first place is a light gold card, so
                      // the white-on-dark chip treatment only
                      // applies in dark mode.
                      onFirst: isFirst && isDark,
                    )
                  else
                    _GrankChip(
                      icon: LucideIcons.clock,
                      label: l10n.notFinishedToday,
                      variant: _GrankChipVariant.wait,
                      onFirst: isFirst,
                    ),
                  _GrankChip(
                    icon: LucideIcons.flame,
                    label: l10n.streakCount(member.streak),
                    variant: _GrankChipVariant.streak,
                    // Light first place is a light gold card (see
                    // the ok chip above).
                    onFirst: isFirst && isDark,
                  ),
                  // (Bid badge moved up: it now sits beside the
                  // name in the row above, not in this chips row.)
                ],
              ),
            ],
          ),
        ),
        if (isFirst) ...<Widget>[
          // 2px: the first-place name plus the badge beside it
          // must fit the column — every pixel counts.
          const SizedBox(width: 2),
          // Crown: a bare icon with NO circle around it — the
          // circle was removed at the user's request (bad
          // design). The crown itself is 28px, a little bigger
          // than the original bare 24px crown (HTML `.crown-ic`
          // is a plain icon with no circle).
          Icon(
            LucideIcons.crown,
            size: 28,
            color: isDark ? _gold2 : KhatwaColors.gold,
          ),
        ],
      ],
    );

    final Widget body = Container(
      decoration: BoxDecoration(
        gradient: isFirst
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                // HTML `.grank2.first` (light): gold-soft → card
                // with a gold border. The old deep-emerald gradient
                // was the HTML *dark* rule; first place reads gold
                // in both themes now (goldSoftDark → card in dark).
                colors: <Color>[
                  if (isDark)
                    KhatwaColors.goldSoftDark
                  else
                    KhatwaColors.goldSoft,
                  cardColor,
                ],
              )
            : isMe
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  if (isDark) KhatwaColors.darkSoft else KhatwaColors.lightSoft,
                  cardColor,
                ],
              )
            : null,
        color: isFirst || isMe ? null : cardColor,
        borderRadius: BorderRadius.circular(20),
        border: isFirst
            ? Border.all(color: _gold2, width: 1.5)
            : Border.all(
                color: isMe
                    ? (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald)
                    : line,
                width: isMe ? 1.5 : 1,
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          // NO decorative arc on the first-place card: the HTML
          // `.grank2.first::after` ring curved around the crown
          // and read as a circle containing it — the user asked
          // for the circle around the crown to be deleted, so the
          // arc is gone here (the crown sits on the plain
          // gradient). Other hero cards keep their arcs.
          // (This Container's Clip.antiAlias stays: it clips the
          // InkWell splash.)
          Padding(
            padding: EdgeInsets.symmetric(
              // 10px horizontal on the first-place card (16
              // elsewhere): the enlarged badge beside the name
              // needs the room so the name stays whole.
              horizontal: isFirst ? 10 : 16,
              vertical: isFirst ? 18 : 14,
            ),
            child: content,
          ),
        ],
      ),
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: body,
      ),
    );
  }
}

/// The rank number circle (HTML `.ranknum`): 38px, 15px number,
/// 145deg gradients for the top three — gold / silver / bronze.
/// Dark mode uses darker silver/bronze stops (HTML defines no
/// dark variants; these keep the same hue family readable on a
/// dark card).
class _RankCircle extends StatelessWidget {
  const _RankCircle({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final gradient = rank == 1
        ? const <Color>[Color(0xFFF2D98C), KhatwaColors.gold]
        : rank == 2
        ? isDark
              ? const <Color>[Color(0xFF5A6E62), Color(0xFF3D5047)]
              : const <Color>[Color(0xFFEDF2EF), Color(0xFFC7D5CD)]
        : rank == 3
        ? isDark
              ? const <Color>[Color(0xFF8A6A33), Color(0xFF6B4E24)]
              : const <Color>[Color(0xFFF3D9B4), Color(0xFFDCA96E)]
        : null;
    final textColor = rank == 1
        ? const Color(0xFF3D2C05)
        : rank == 2
        ? (isDark ? const Color(0xFFD7E2DB) : const Color(0xFF3E544A))
        : rank == 3
        ? (isDark ? const Color(0xFFF3D9B4) : const Color(0xFF5F3D14))
        : (isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted);
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        gradient: gradient == null
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              ),
        color: gradient == null
            ? (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft)
            : null,
        shape: BoxShape.circle,
        border: rank == 1
            ? Border.all(
                color: const Color(0xFFE7C26E).withValues(alpha: 0.35),
                width: 3,
              )
            : null,
      ),
      alignment: Alignment.center,
      child: Text(
        '$rank',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: textColor,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

enum _GrankChipVariant { ok, wait, streak }

/// One meta chip in a group ranking row (HTML `.grank-chip`):
/// 11.5px, radius 999, 13px icon.
class _GrankChip extends StatelessWidget {
  const _GrankChip({
    required this.icon,
    required this.label,
    required this.variant,
    required this.onFirst,
  });

  final IconData icon;
  final String label;
  final _GrankChipVariant variant;
  final bool onFirst;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    late final Color background;
    late final Color foreground;
    BoxBorder? border;
    switch (variant) {
      case _GrankChipVariant.ok:
        background = onFirst
            ? Colors.white.withValues(alpha: 0.14)
            : (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft);
        foreground = onFirst
            ? const Color(0xFFEAF5EF)
            : (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald);
      case _GrankChipVariant.wait:
        background = Colors.transparent;
        foreground = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
        // HTML `.grank-chip.wait`: 1px DASHED var(--line) border.
        // No BorderStyle on the painter: draw the chip inside a
        // CustomPaint with the shared dashed-border painter.
        return CustomPaint(
          painter: _DashedBorderPainter(
            color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
            radius: 999,
          ),
          child: _GrankChipContent(
            icon: icon,
            label: label,
            foreground: foreground,
          ),
        );
      case _GrankChipVariant.streak:
        background = onFirst
            ? const Color(0xFFE7C26E).withValues(alpha: 0.22)
            : (isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft);
        foreground = onFirst
            ? const Color(0xFFE7C26E)
            : (isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText);
    }
    return Container(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: border,
      ),
      child: _GrankChipContent(
        icon: icon,
        label: label,
        foreground: foreground,
      ),
    );
  }
}

/// Icon + label inside a ranking meta chip (shared by the solid
/// chips and the dashed "wait" chip, whose border is painted by
/// `_DashedBorderPainter` instead of a BoxDecoration).
class _GrankChipContent extends StatelessWidget {
  const _GrankChipContent({
    required this.icon,
    required this.label,
    required this.foreground,
  });

  final IconData icon;
  final String label;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: foreground,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pending-bid badge: gold text inside a dashed gold border.
/// (Also used by the share-code box.)
class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rect);
    const double dash = 5;
    const double gap = 3;
    double distance = 0;
    for (final metric in path.computeMetrics()) {
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
