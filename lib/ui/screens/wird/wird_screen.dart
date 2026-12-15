import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/errors/points_exception.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/open_mushaf_reader.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/avatar_cache.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/mazayada_provider.dart';
import 'package:khatwa/logic/providers/name_cache.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
// The bell badge's unread count is still the demo store (notifications are a
// separate B.1 item); the import is prefixed so the presentation models come
// from `ui_models.dart`, not its re-export.
import 'package:khatwa/ui/screens/create_group/create_group_screen.dart';
import 'package:khatwa/ui/screens/group/group_screen.dart';
import 'package:khatwa/ui/screens/groups/groups_screen.dart';
import 'package:khatwa/ui/widgets/code_input.dart';
import 'package:khatwa/ui/widgets/design/encourage_heart.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/points_message.dart';
import 'package:khatwa/ui/widgets/design/wird_message.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/no_group_empty_state.dart';
import 'package:khatwa/ui/widgets/suspension_notice.dart';
import 'package:khatwa/ui/widgets/wird_actions.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One clean sentence for a refused join (the join-by-code sheet owns the call,
/// so this sits next to it rather than inside the screen's state).
String _joinError(AppLocalizations l10n, GroupError error) => switch (error) {
  GroupError.invalidCode => l10n.errorInvalidCode,
  GroupError.groupFull => l10n.errorGroupFull,
  GroupError.tooManyGroups => l10n.errorTooManyGroups,
  GroupError.tooManyAdminGroups => l10n.errorTooManyAdminGroups,
  _ => l10n.errorGeneric,
};

/// Today screen — the approved design, wired to the real providers.
///
/// The layout, colours, radii and sizes are the prototype's; only the data
/// behind them changes. Today's wird, the group chooser, the personal and group
/// streaks, the «لم يُنهوا بعد» list with «شجّعه» and the week strip all follow
/// `currentGroupProvider`, so switching groups re-reads every value from the
/// server. Bidding and freezes follow their real reads and the shown group's
/// own switches.
///
/// Measured from the prototype at 390px (light theme):
/// view padding 14/16/122; header 48px with a 42px solid emerald
/// avatar, greeting 13px muted + name 20px bold, 48px bell with a
/// 21px red badge; wird card gradient 160deg #0E4F45→#0A3A33,
/// radius 24, padding 13/15; group pill 44px on white 14%;
/// "293 ← 297" 31px bold; gold finish button 46px radius 14
/// solid #C08A2E with #1B1405 text; two soft buttons 42px;
/// countdown 12.5px; three stat cards 80px radius 16; week card
/// radius 18 with 26px day dots; groups card radius 18 with
/// 34px gradient tiles and gold "5/8 أنهوا" tags.
class WirdScreen extends ConsumerStatefulWidget {
  const WirdScreen({
    super.key,
    required this.scrollController,
    required this.onOpenProfile,
    required this.onOpenNotifications,
    required this.onOpenSuggestions,
    this.initialGroups,
    this.onSwitchToGroups,
  });

  final ScrollController scrollController;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenNotifications;

  /// Opens «رأيك مسموع» from the megaphone beside the bell.
  final VoidCallback onOpenSuggestions;

  /// Preview override: groups to show instead of the provider list. Pass an
  /// empty list to render the new-user empty state inside the shell (with
  /// bottom nav) — the router passes `const []` for the no-group state and
  /// tests rely on it; when null the real `myGroupsProvider` is used.
  final List<UiGroup>? initialGroups;

  /// Called when the empty state asks to discover groups: the
  /// shell switches to the Groups tab (nav stays visible) instead
  /// of pushing a route that would cover it.
  final VoidCallback? onSwitchToGroups;

  @override
  ConsumerState<WirdScreen> createState() => _WirdScreenState();
}

class _WirdScreenState extends ConsumerState<WirdScreen> {
  /// The groups shown last build (the provider list, or the screen's
  /// `initialGroups` override).
  List<UiGroup> _groups = const <UiGroup>[];

  /// The wird built last build, for the sheets and the action handlers.
  TodayWirdView? _today;

  /// The id of the group built last; the writes need it.
  String? _currentId;

  /// The id the transient state below belongs to. When the shown group changes
  /// from *outside* this screen (a notification tap, a join, the code sheet),
  /// a finish or a nudge from the previous group must not be painted on the new
  /// one — the optimistic state is per group, not per screen (owner's report,
  /// 2026-12-15; only the pill chooser used to reset it).
  String? _lastGroupId;

  /// The members whose two-a-day nudge limit the server has just told us is
  /// spent. The state itself is the server's (`UiMember.nudgesToday`); this
  /// only mirrors its own "0 left" answer so «شجّعته» appears at once.
  final Set<String> _nudgedOut = <String>{};

  /// Optimistic finish: the done box appears the instant it is pressed, then
  /// the provider's real (or queued-offline) state takes over.
  bool _finished = false;

  /// The bid pages are being confirmed with the server («أنهيت المزايدة»): the
  /// button goes dead until it answers, so it can never be sent twice.
  bool _finishingBid = false;

  /// A copy of [base] with the given fields changed, including the
  /// derived week strip / pending list when the wird is finished:
  /// today becomes a green check and the current user leaves the
  /// pending list.
  TodayWirdView _copyTodayFrom(TodayWirdView base, {required bool finished}) {
    final done = finished;
    final weekStates = List<WeekDayState>.of(base.weekStates);
    if (done && weekStates.isNotEmpty) {
      weekStates[weekStates.length - 1] = WeekDayState.done;
    } else if (!done && weekStates.isNotEmpty) {
      weekStates[weekStates.length - 1] = WeekDayState.today;
    }
    final notFinished = done
        ? base.notFinished.where((m) => !m.isCurrentUser).toList()
        : base.notFinished;
    return TodayWirdView(
      group: base.group,
      fromPage: base.fromPage,
      toPage: base.toPage,
      surahName: base.surahName,
      personalStreak: base.personalStreak,
      groupStreak: base.groupStreak,
      finished: done,
      weekDays: base.weekDays,
      weekStates: weekStates,
      notFinished: notFinished,
      bidders: base.bidders,
      countdown: base.countdown,
      freezeCount: base.freezeCount,
      freezePoints: base.freezePoints,
      bidPages: base.bidPages,
      bidAwarded: base.bidAwarded,
      pointsEarned: base.pointsEarned,
      freezeUsed: base.freezeUsed,
      dueStartPage: base.dueStartPage,
      dueEndPage: base.dueEndPage,
    );
  }

  /// The finish success overlay (HTML `.fx`) is showing.
  bool _showFx = false;

  /// FX text for the overlay now showing (finish = green check,
  /// finishing a bid = gold gavel).
  String _fxTitle = '';
  String _fxDetail = '';
  bool _fxGold = false;

  /// The done box is playing its undo-out animation.
  bool _undoing = false;

  /// Bumped on every undo so the finish button springs back in
  /// (HTML `rewind-in`) exactly once per undo.
  int _finishKey = 0;

  void _showFinishFx({
    required String title,
    required String detail,
    bool gold = false,
  }) {
    setState(() {
      _fxTitle = title;
      _fxDetail = detail;
      _fxGold = gold;
      _showFx = true;
    });
    Future<void>.delayed(const Duration(milliseconds: 1750), () {
      if (mounted) setState(() => _showFx = false);
    });
  }

  /// Shows a `WirdException` as one clean sentence (wrong day, not yours,
  /// undo after midnight).
  void _showWirdError(WirdException error) {
    final l10n = AppLocalizations.of(context);
    final state = ref.read(mySanctionStateProvider).valueOrNull;
    final message = error.error == WirdError.suspended
        ? suspensionMessage(l10n, endsAt: state?.endsAt, clock: state?.clock)
        : wirdErrorMessage(l10n, error.error);
    // A suspension the app had not seen yet becomes visible at once.
    if (error.error == WirdError.suspended) {
      ref.invalidate(mySanctionStateProvider);
    }
    KhatwaToast.show(context, title: message, type: ToastType.error);
  }

  /// Finish the wird: the done box appears at once and the success overlay
  /// (drawn ring, popping check, confetti) plays over it, exactly like the HTML
  /// `showFx`; the provider writes it and, offline, queues it. The week strip,
  /// the pending count, the groups card and the red dot all follow that.
  Future<void> _finishWird() async {
    final today = _today;
    final groupId = _currentId;
    if (today == null || groupId == null) return;
    if (_finished || today.finished) return;
    // Nothing to finish before today's 06:00 distribution: the card shows the
    // group's pointer, but there is no assignment row to complete yet.
    final view = ref.read(todayWirdProvider(groupId)).value;
    if (view == null || (view.assignment == null && view.pending == null)) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final gained = today.pointsEarned;
    // Finishing marks the member's own portion done. A bid placed today is NOT
    // claimed by this: the bid pages are pages they still have to read, so the
    // done box asks «أنهيت المزايدة» separately.
    setState(() => _finished = true);
    _showFinishFx(
      title: l10n.wirdFinishedTitle,
      detail: l10n.fxFinishSub(today.group.name, gained),
    );
    try {
      await ref.read(todayWirdProvider(groupId).notifier).complete();
    } on WirdException catch (error) {
      if (!mounted) return;
      setState(() => _finished = false);
      _showWirdError(error);
      return;
    }
    // A network failure is not an error: the provider queued the finish. Say
    // so instead of pretending the server confirmed it.
    if (!mounted) return;
    final queued =
        ref.read(todayWirdProvider(groupId)).value?.pendingSync ?? false;
    if (queued) {
      KhatwaToast.show(context, title: l10n.wirdPendingSync);
      return;
    }
    // The wird's write is on the server already. A bid placed before it was
    // finished is finished by the same press (the button reads «أنهيت وردي
    // ومزايدتي»), so the member lands in the all-done state without having to
    // remember a second tap.
    await _finishBidIfPending(groupId);
  }

  /// Confirms the member's own pending bid, if there is one, now that the wird
  /// has been finished.
  ///
  /// Best effort on purpose: the wird is credited either way, and the bid's own
  /// «أنهيت مزايدتي» button stays on screen if this does not stick — a failed
  /// second step must never turn a successful finish into an error.
  Future<void> _finishBidIfPending(String groupId) async {
    final mine = uiMyBid(
      ref.read(groupBidsProvider(groupId)).value ?? const [],
    );
    if (mine == null || mine.pending == 0) return;
    final assignmentId = ref
        .read(todayWirdProvider(groupId))
        .value
        ?.assignment
        ?.id;
    if (assignmentId == null) return;
    try {
      await ref.read(pointsRepositoryProvider).completeMazayada(assignmentId);
      // The bid's points are in the ledger now: today's total, the boards and
      // the member's own totals all move (this is the «0 points» report —
      // nothing re-read them until the app restarted).
      KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
    } on Object {
      // Left for the button.
    }
  }

  /// Undo: the undo icon spins, the done box rewinds out, then the finish
  /// button springs back in (HTML `undoSpin` + `doneOut` + `rewindIn`) while
  /// the provider cancels today's finish. An undo after midnight is refused by
  /// the server and shown as one clean sentence.
  Future<void> _undoFinish() async {
    if (_undoing) return;
    final groupId = _currentId;
    if (groupId == null) return;
    setState(() => _undoing = true);
    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted) return;
    try {
      await ref.read(todayWirdProvider(groupId).notifier).undo();
    } on WirdException catch (error) {
      if (!mounted) return;
      setState(() => _undoing = false);
      _showWirdError(error);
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
    // Undoing releases the bid too (server-side), and it gives the points and
    // the streak back: every surface that moved with the finish moves back.
    KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
    if (!mounted) return;
    setState(() {
      _finished = false;
      _undoing = false;
      _finishKey++;
    });
  }

  /// Confirms the bid pages the member has read — the second step of a bid
  /// (PRD §6.4). The server makes them count, moves the member's own pointer
  /// past them and recomputes the day.
  ///
  /// The button goes dead while it waits, and the gold overlay plays only once
  /// the server has answered: nothing is claimed early.
  Future<void> _finishBid() async {
    if (_finishingBid) return;
    final today = _today;
    final groupId = _currentId;
    if (today == null || groupId == null) return;
    final pending = today.bidPages - today.bidAwarded;
    if (pending <= 0) return;
    final assignmentId = ref
        .read(todayWirdProvider(groupId))
        .value
        ?.assignment
        ?.id;
    if (assignmentId == null) return;
    final l10n = AppLocalizations.of(context);
    final group = today.group;
    setState(() => _finishingBid = true);
    try {
      final confirmed = await ref
          .read(pointsRepositoryProvider)
          .completeMazayada(assignmentId);
      if (confirmed == 0) {
        // Nothing was open after all (a stale read): refresh, and claim
        // nothing. The card's own state follows the fresh numbers.
        KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
        if (!mounted) return;
        setState(() => _finishingBid = false);
        return;
      }
    } on PointsException catch (error) {
      if (!mounted) return;
      setState(() => _finishingBid = false);
      KhatwaToast.show(
        context,
        title: pointsErrorMessage(l10n, error.error, group.name),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _finishingBid = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    // The bid's points are in the ledger now (see KhatwaInvalidation).
    KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
    if (!mounted) return;
    setState(() => _finishingBid = false);
    _showFinishFx(
      title: l10n.fxFinishBidTitle,
      // A mazayada page is worth a point, and every page counts (2026-12-13):
      // the confirmed pages are the points, with no 10-per-page figure behind
      // them (that was the old economy's page reward, not this one's).
      detail: l10n.fxFinishBidSub(group.name, pending, pending),
      gold: true,
    );
  }

  /// Switches the shown group: the choice is persisted, and every provider
  /// keyed by the group id follows it automatically.
  void _switchGroup(UiGroup group) {
    setState(() {
      _finished = false;
      _finishingBid = false;
      _nudgedOut.clear();
      _showFx = false;
    });
    unawaited(ref.read(selectedGroupIdProvider.notifier).select(group.id));
  }

  void _openGroupChooser() {
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (context) {
          final l10n = AppLocalizations.of(context);
          final scheme = Theme.of(context).colorScheme;
          final isDark = scheme.brightness == Brightness.dark;
          final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
          final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
          final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
          final muted = isDark
              ? KhatwaColors.darkMuted
              : KhatwaColors.lightMuted;
          return _SheetShell(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.chooseGroup,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.chooseGroupSub,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.85,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 14),
                // HTML #switchList: the rows inside a groups-card.
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: line),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (int i = 0; i < _groups.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(height: 1, thickness: 1, color: line),
                        _GroupRow(
                          group: _groups[i],
                          selected: _groups[i].id == _today?.group.id,
                          selectedLabel: l10n.selected,
                          onTap: () {
                            Navigator.of(context).pop();
                            _switchGroup(_groups[i]);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openNotFinishedSheet() {
    final today = _today;
    if (today == null) return;
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (context) => _NotFinishedSheet(
          group: today.group,
          members: today.notFinished,
          nudgedOut: _nudgedOut,
          onEncourage: _encourage,
        ),
      ),
    );
  }

  /// Encourages [member] (PRD §8.4): true when the server accepted it. The
  /// server owns every rule, so a refusal is shown as one clean sentence.
  Future<bool> _encourage(UiMember member) async {
    final groupId = _currentId;
    if (groupId == null) return false;
    final l10n = AppLocalizations.of(context);
    var groupName = '';
    for (final group in _groups) {
      if (group.id == groupId) {
        groupName = group.name;
        break;
      }
    }
    try {
      final remaining = await ref
          .read(groupDayProvider(groupId).notifier)
          .nudge(member.id);
      if (!mounted) return true;
      // The server's own answer says how many nudges are left; when none are,
      // settle the button on «شجّعته» now rather than on the next roster read.
      if (remaining <= 0) {
        setState(() => _nudgedOut.add(member.id));
      }
      KhatwaToast.show(
        context,
        title: l10n.encouragementSent,
        type: ToastType.success,
        icon: LucideIcons.heart,
      );
      return true;
    } on GroupException catch (error) {
      if (!mounted) return false;
      // Every refusal is one clean sentence, including the group's own rule:
      // when the admin switched encouragement off, the member is told that —
      // not something vague about the network.
      final (title, detail) = switch (error.error) {
        GroupError.recipientMuted => (l10n.nudgeRecipientMuted, null),
        GroupError.alreadyNudgedToday => (l10n.nudgeAlreadyToday, null),
        GroupError.recipientDailyLimit => (l10n.nudgeRecipientDailyLimit, null),
        GroupError.alreadyFinished => (l10n.nudgeAlreadyFinished, null),
        GroupError.encourageOff => (
          l10n.encourageOffInGroup,
          l10n.encourageOffDetail(groupName),
        ),
        _ => (l10n.errorGeneric, null),
      };
      KhatwaToast.show(
        context,
        title: title,
        detail: detail,
        type: ToastType.error,
      );
      return false;
    } on Object {
      if (!mounted) return false;
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return false;
    }
  }

  /// Who has not finished yet: one row per pending member, exactly
  /// like the HTML `#pendingSheet` — avatar with a waiting clock
  /// badge, name + streak line, and a gold "شجّعه" button that
  /// settles on a green "شجّعته" once the server's two-a-day limit
  /// is spent. The current user gets an "أنت" pill instead of a button.
  // (Sheet widget below, after _WirdScreenState.)

  void _openFreezeSheet() {
    final today = _today;
    final groupId = _currentId;
    if (today == null || groupId == null) return;
    unawaited(
      showKhatwaFreezeSheet(
        context: context,
        today: today,
        groupId: groupId,
        onActivate: () async {
          // The freeze sheet closed itself before this ran, so the confirm
          // appears over the screen — and the wait that follows has no control
          // left on screen, which is what the busy card is for.
          final l10n = AppLocalizations.of(context);
          final confirmed = await showKhatwaConfirm(
            context,
            icon: LucideIcons.shield,
            title: l10n.freezeActivateTitle,
            message: l10n.freezeActivateMessage(today.group.name),
            confirmLabel: l10n.freezeActivateConfirm,
            cancelLabel: l10n.cancel,
          );
          if (confirmed != true || !mounted) return;
          final closeBusy = showKhatwaBusy(context, l10n.freezeBusy);
          try {
            await ref.read(pointsRepositoryProvider).useFreeze(groupId);
          } on PointsException catch (error) {
            closeBusy();
            if (!mounted) return;
            KhatwaToast.show(
              context,
              title: pointsErrorMessage(l10n, error.error, today.group.name),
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
          // A freeze protects the streak: the day view, the totals and the
          // freeze balance all changed.
          KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
          KhatwaSuccessFx.show(
            context,
            icon: LucideIcons.snowflake,
            title: l10n.freezeActivatedTitle,
            detail: l10n.freezeActivatedSub(today.group.name),
            tone: FxTone.ice,
          );
        },
      ),
    );
  }

  void _openBidSheet() {
    final today = _today;
    final groupId = _currentId;
    if (today == null || groupId == null) return;
    // A bid hangs off today's assignment: with no assignment there is nothing
    // to bid on, and the server would refuse anyway.
    final assignment = ref.read(todayWirdProvider(groupId)).value?.assignment;
    if (assignment == null) return;
    final myBid = uiMyBid(
      ref.read(groupBidsProvider(groupId)).value ?? const [],
    );
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheetContext) => _BidSheet(
          today: today,
          assignmentId: assignment.id,
          myBid: myBid,
          onPlaced: (bidPages) {
            if (!mounted) return;
            KhatwaSuccessFx.show(
              context,
              icon: LucideIcons.gavel,
              title: AppLocalizations.of(context).bidPlacedTitle(bidPages),
              detail: AppLocalizations.of(context)
                  .bidPlacedSub(today.group.name),
              tone: FxTone.gold,
            );
          },
        ),
      ),
    );
  }

  /// Join by code.
  ///
  /// The sheet owns the call: it keeps the typed code, disables its button and
  /// counts until the server answers, and shows a refusal inside itself. A
  /// group that needs the moderator's approval shows the
  /// «بانتظار موافقة المشرف» state, and a real join refreshes the list and
  /// selects the new group.
  void _openJoinSheet() {
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (context) => const _JoinByCodeSheet(),
      ),
    );
  }

  void _openGroup(UiGroup group) {
    Navigator.of(context)
        .push(KhatwaSubRoute<void>(builder: (_) => GroupScreen(group: group)));
  }

  /// Pull-to-refresh: re-reads what the screen is made of, then stops.
  ///
  /// The list is network-first everywhere it matters, so invalidating is the
  /// whole job — the spinner stays up until the fresh answers land. A failure
  /// is left to the providers, which state themselves with «إعادة المحاولة»
  /// rather than taking the screen down.
  Future<void> _refresh() async {
    ref
      ..invalidate(myGroupsProvider)
      ..invalidate(groupsTodayProvider)
      ..invalidate(unreadNotificationsProvider);
    final groupId = ref.read(currentGroupProvider).value?.id;
    if (groupId != null) {
      ref
        ..invalidate(todayWirdProvider(groupId))
        ..invalidate(groupDayProvider(groupId))
        ..invalidate(weekSummaryProvider(groupId))
        ..invalidate(groupBidsProvider(groupId))
        ..invalidate(myFreezeProvider);
    }
    try {
      await Future.wait<Object?>(<Future<Object?>>[
        ref.read(myGroupsProvider.future),
        ref.read(groupsTodayProvider.future),
        ref.read(unreadNotificationsProvider.future),
        if (groupId != null) ...<Future<Object?>>[
          ref.read(todayWirdProvider(groupId).future),
          ref.read(groupDayProvider(groupId).future),
          ref.read(weekSummaryProvider(groupId).future),
          ref.read(myFreezeProvider.future),
        ],
      ]);
    } on Object {
      // The screen already shows the provider's own error state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;

    // The real groups plus every tile's counts, in one small call for the
    // whole card; the counts are joined by group id (a group with no row yet
    // reads 0/0, never a demo number).
    final groupsAsync = ref.watch(myGroupsProvider);
    final countsToday = ref.watch(groupsTodayProvider).value ?? const [];
    final countsById = {
      for (final counts in countsToday) counts.groupId: counts,
    };
    final realGroups = groupsAsync.value ?? const [];
    final mapped = <UiGroup>[
      for (final group in realGroups)
        uiGroup(
          group: group,
          memberCount: countsById[group.id]?.memberCount ?? 0,
          doneCount: countsById[group.id]?.doneCount ?? 0,
        ),
    ];
    _groups = widget.initialGroups ?? mapped;
    final groupsKnown = widget.initialGroups != null || groupsAsync.hasValue;

    // The shown group; every provider below is keyed by it, so switching the
    // group re-reads the wird, the streaks and the week strip automatically.
    final current = ref.watch(currentGroupProvider).value;
    TodayWirdView? built;
    if (current != null) {
      final wird = ref.watch(todayWirdProvider(current.id));
      final members = ref.watch(groupDayProvider(current.id)).value ?? const [];
      final week = ref.watch(weekSummaryProvider(current.id)).value ?? const [];
      final account = ref.watch(accountUserProvider);
      final counts = countsById[current.id];
      // Today's bids and the member's own freeze: two small reads, and the only
      // source for the bid row, every badge and the freeze chip.
      final bids = ref.watch(groupBidsProvider(current.id)).value ?? const [];
      // Best effort, and only while a session is waiting: it is what makes a
      // mazayada read offline land (see the provider).
      ref.watch(pendingMazayadaProvider);
      built = uiTodayWird(
        group: current,
        wird: wird.value,
        members: members,
        week: week,
        surahNames: mushafSurahNames(l10n),
        currentUserId: account?.id,
        memberCount: counts?.memberCount ?? 0,
        doneCount: counts?.doneCount ?? 0,
        freeze: ref.watch(myFreezeProvider).value,
        bids: bids,
      );
      _currentId = current.id;
    } else if (widget.initialGroups != null && _groups.isNotEmpty) {
      built = uiPreviewToday(_groups.first, mushafSurahNames(l10n));
      _currentId = null;
    } else {
      _currentId = null;
    }

    // A different group under the same (kept-alive) screen: drop the previous
    // group's optimistic finish and nudged-out set, whichever path changed it.
    if (_currentId != _lastGroupId) {
      _lastGroupId = _currentId;
      _finished = false;
      _finishingBid = false;
      _nudgedOut.clear();
      _showFx = false;
    }

    // Only the finish is optimistic — deliberately, because it is queued
    // offline (PRD §15.4). The bid and the freeze are exactly what the server
    // reported: nothing is celebrated before it answers.
    if (built != null) {
      final providerFinished = built.finished;
      final finished = providerFinished || _finished;
      if (finished != providerFinished) {
        built = _copyTodayFrom(built, finished: finished);
      }
    }
    final display = built;
    _today = display;

    // The member's own identity, resolved exactly as the profile card
    // resolves it — the loaded profile first, then the name and photo kept for
    // a cold start, then Google's — so the header and the card can never
    // disagree, and the header is never a made-up name.
    final myAccount = ref.watch(accountUserProvider);
    final myProfile = ref.watch(profileControllerProvider).value;
    final myName =
        myProfile?.displayName ??
        ref.watch(nameCacheProvider) ??
        myAccount?.name ??
        '';
    final myAvatar =
        myProfile?.avatarUrl ??
        ref.watch(avatarCacheProvider) ??
        myAccount?.avatarUrl;

    return Stack(
      children: <Widget>[
        RefreshIndicator(
          // The design's own emerald, so the spinner is the app's, not the
          // framework's blue.
          color: KhatwaTokens.of(context).pri,
          onRefresh: _refresh,
          child: ListView(
            key: const ValueKey<String>('today'),
            controller: widget.scrollController,
            // A short day still pulls: without this the gesture would be
            // refused whenever the content fits the screen.
            physics: const AlwaysScrollableScrollPhysics(),
            // HTML .view padding: 14px top, 16px sides, 122px bottom
            // (room for the floating nav bar), plus the status-bar inset
            // so the header never sits under the system bar.
            padding: EdgeInsets.fromLTRB(
              16,
              14 + MediaQuery.paddingOf(context).top,
              16,
              122,
            ),
            children: <Widget>[
              // .apphead padding-top 9px.
              Padding(
                padding: const EdgeInsets.only(top: 9),
                // The bell's badge is the server's unread count, re-read
                // whenever the notifications sheet marks something read.
                child: KhatwaTopBar(
                  unreadCount:
                      ref.watch(unreadNotificationsProvider).value ?? 0,
                  greeting: l10n.greeting,
                  userName: myName,
                  avatarUrl: myAvatar,
                  onAvatarTap: widget.onOpenProfile,
                  onBellTap: widget.onOpenNotifications,
                  onMegaphoneTap: widget.onOpenSuggestions,
                ),
              ),
              const SizedBox(height: 9),
              if (!groupsKnown)
                // Nothing at all for the first 300 ms, then the skeleton: a
                // quick read shows no loading UI, and a failed one says so with
                // a Retry instead of leaving the page blank.
                KhatwaLoadingPlaceholder(
                  failed: groupsAsync.hasError && !groupsAsync.hasValue,
                  skeleton: const _TodaySkeleton(),
                  onRetry: () => ref.invalidate(myGroupsProvider),
                )
              else if (_groups.isEmpty)
                // The shared empty state, rendered inside the shell so
                // the bottom nav stays visible — never a bare card.
                // Centred vertically in the middle of the screen:
                // the box fills the viewport between the top bar
                // (ListView top padding 14 + top padding 9 + 48px
                // bar + 9px gap = 80px) and the floating bottom
                // nav (~100px), so the card's centre lands on the
                // screen's middle.
                SizedBox(
                  height: MediaQuery.sizeOf(context).height - 180,
                  child: Center(
                    child: NoGroupEmptyState(
                      onCreate: () {
                        Navigator.of(context).push(
                          KhatwaSubRoute<void>(
                            builder: (_) => CreateGroupScreen(
                              // DOUBLE-POP FIX: CreateGroupScreen
                              // already pops itself after onCreated
                              // (create_group_screen.dart `_create`
                              // calls onCreated then maybePop), so
                              // this callback must NOT pop again —
                              // the old pop() here popped the Today
                              // screen underneath. The group is
                              // created on the server first, then
                              // opened once the create route has
                              // popped itself.
                              onCreated: (group) {
                                // CreateGroupScreen owns the server create —
                                // its button waits for the answer — so open the
                                // new group on the next frame, after the create
                                // route has popped itself.
                                Future<void>.delayed(Duration.zero, () {
                                  if (mounted) _openGroup(group);
                                });
                              },
                            ),
                          ),
                        );
                      },
                      onJoin: _openJoinSheet,
                      onDiscover: () {
                        // Switch to the Groups tab so the bottom nav stays
                        // visible; fall back to a pushed route only when no
                        // shell callback was given.
                        if (widget.onSwitchToGroups != null) {
                          widget.onSwitchToGroups!();
                        } else {
                          Navigator.of(context).push(
                            KhatwaSubRoute<void>(
                              builder: (_) => GroupsScreen(
                                scrollController: ScrollController(),
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                )
              else if (display != null) ...<Widget>[
                // A suspension is said plainly, above the card, with the time
                // left: the server refuses the buttons below, so the member is
                // told why before they are pressed.
                const SuspensionNotice(),
                _WirdCard(
                  today: display,
                  finished: display.finished,
                  undoing: _undoing,
                  finishKey: _finishKey,
                  onGroupTap: _openGroupChooser,
                  onFreezeTap: _openFreezeSheet,
                  onFinish: _finishWird,
                  onUndo: _undoFinish,
                  onReadNow: () {
                    final assignmentId = ref
                        .read(todayWirdProvider(display.group.id))
                        .value
                        ?.assignment
                        ?.id;
                    // One rule for where the page opens: the member's own
                    // position, whichever way they last read (the wird, a
                    // mazayada session, plain navigation). The wird's first
                    // page is only the fallback for someone who never turned
                    // one — and an open session needs nothing special, because
                    // its pages are navigations and its last one is the
                    // position.
                    unawaited(
                      openMushafReader(
                        context,
                        initialPage: display.fromPage,
                        wirdPages: <int>[
                          for (
                            var page = display.fromPage;
                            page <= display.endPage;
                            page++
                          )
                            page,
                        ],
                        // The wird's own start, from the server's row — the
                        // run is never seeded from the account position.
                        wirdStart: display.fromPage,
                        onFinishWird: _finishWird,
                        assignmentId: assignmentId,
                        groupId: display.group.id,
                      ),
                    );
                  },
                  onBid: _openBidSheet,
                  onFinishBid: _finishBid,
                  finishingBid: _finishingBid,
                ),
                const SizedBox(height: 8),
                _StatsRow(
                  today: display,
                  onNotFinishedTap: _openNotFinishedSheet,
                ),
                const SizedBox(height: 8),
                _WeekCard(today: display),
                const SizedBox(height: 9),
                SizedBox(
                  height: 44,
                  child: Row(
                    children: <Widget>[
                      Text(
                        l10n.myGroups,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          // "عرض الكل" switches to the Groups TAB
                          // (bottom nav stays visible) — it must not
                          // push a Groups sub-route that covers the
                          // nav. The shell wires onSwitchToGroups to
                          // its tab switch; the pushed route is only
                          // a fallback when there is no shell.
                          if (widget.onSwitchToGroups != null) {
                            widget.onSwitchToGroups!();
                          } else {
                            Navigator.of(context).push(
                              KhatwaSubRoute<void>(
                                builder: (_) => GroupsScreen(
                                  scrollController: ScrollController(),
                                ),
                              ),
                            );
                          }
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          minimumSize: const Size(0, 44),
                        ),
                        child: Text(
                          l10n.showAll,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            // Dark theme: the light emerald, like the
                            // HTML `--pri` in dark mode.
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
                const SizedBox(height: 7),
                _GroupsCard(groups: _groups, onTap: _openGroup),
              ],
            ],
          ),
        ),
        if (_showFx)
          _FinishFx(
            key: const ValueKey<String>('finishFx'),
            title: _fxTitle,
            detail: _fxDetail,
            gold: _fxGold,
          ),
      ],
    );
  }
}

class _NotFinishedSheet extends StatefulWidget {
  const _NotFinishedSheet({
    required this.group,
    required this.members,
    required this.nudgedOut,
    required this.onEncourage,
  });

  final UiGroup group;
  final List<UiMember> members;

  /// The members whose two-a-day nudge limit the server has just said is spent,
  /// shared with the screen so the «شجّعته» state survives closing and
  /// reopening the sheet. The member's own server count is read too.
  final Set<String> nudgedOut;

  /// Sends the nudge to the server; true when it was accepted.
  final Future<bool> Function(UiMember member) onEncourage;

  @override
  State<_NotFinishedSheet> createState() => _NotFinishedSheetState();
}

class _NotFinishedSheetState extends State<_NotFinishedSheet> {
  /// Returns whether the nudge was accepted, so the heart only flies on a real
  /// send (the caller passes this as its `sent`). The screen records the
  /// server's "no nudges left" answer in `nudgedOut`; rebuilding draws it.
  Future<bool> _encourage(UiMember member) async {
    final sent = await widget.onEncourage(member);
    if (sent && mounted) setState(() {});
    return sent;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final members = widget.members;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return _SheetShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(LucideIcons.clock, size: 22, color: pri),
              const SizedBox(width: 8),
              Text(
                members.isEmpty ? l10n.allFinished : l10n.notFinishedYet,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            members.isEmpty
                ? l10n.pendingSheetSubAllDone(widget.group.name)
                : l10n.pendingSheetSub(members.length, widget.group.name),
            style: TextStyle(
              fontSize: 13,
              height: 1.85,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 12),
          if (members.isEmpty)
            // HTML empty: centred — badge-check 44 ok, "أحسنتم
            // جميعاً" 16 bold, "لا أحد متأخر اليوم."
            //
            // `stretch` is what actually centres it: a Column given loose
            // width shrinks to its widest line, so `textAlign: center` on
            // the texts did nothing and the block sat at the sheet's start
            // edge (the owner's "it is on the right, not in the middle").
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 8),
                Center(
                  child: Icon(
                    LucideIcons.badgeCheck,
                    size: 44,
                    color: isDark
                        ? KhatwaColors.successBright
                        : KhatwaColors.success,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.allDoneWell,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.noOneLate,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 8),
              ],
            )
          else
            for (int i = 0; i < members.length; i++) ...<Widget>[
              if (i > 0) Divider(height: 1, thickness: 1, color: line),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          KhatwaAvatar(
                            name: members[i].name,
                            backgroundColor: members[i].color,
                            imageUrl: members[i].avatarUrl,
                            size: 44,
                          ),
                          Positioned(
                            bottom: -2,
                            right: -2,
                            child: Container(
                              // HTML waiting badge: 21px, #9db0a6,
                              // clock 12 white, 2.5px card border.
                              width: 21,
                              height: 21,
                              decoration: BoxDecoration(
                                color: const Color(0xFF9DB0A6),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: cardColor,
                                  width: 2.5,
                                ),
                              ),
                              child: const Icon(
                                LucideIcons.clock,
                                size: 12,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  members[i].name,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: ink,
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                              ),
                              if (members[i].isCurrentUser)
                                Container(
                                  margin: const EdgeInsets.only(right: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? KhatwaColors.darkSoft
                                        : KhatwaColors.lightSoft,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    l10n.you,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? KhatwaColors.emeraldDark
                                          : KhatwaColors.emerald,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.pendingMemberStat(members[i].streak),
                            style: TextStyle(
                              fontSize: 12,
                              color: muted,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (members[i].isCurrentUser)
                      const SizedBox.shrink()
                    else if (members[i].nudgesToday >= 1 ||
                        widget.nudgedOut.contains(members[i].id))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color:
                              (isDark
                                      ? KhatwaColors.successBright
                                      : KhatwaColors.success)
                                  .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              LucideIcons.check,
                              size: 16,
                              color: isDark
                                  ? KhatwaColors.successBright
                                  : KhatwaColors.success,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              l10n.encouragedLabel,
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
                    else
                      Builder(
                        builder: (buttonContext) => TextButton.icon(
                          key: const ValueKey<String>('encourage'),
                          onPressed: () {
                            // The server sends the notification; the heart only
                            // flies once it has accepted, and the button then
                            // settles on «شجّعته» when no nudges are left.
                            unawaited(
                              KhatwaHeart.burst(
                                buttonContext,
                                sent: () => _encourage(members[i]),
                              ),
                            );
                          },
                          icon: const Icon(LucideIcons.heart, size: 16),
                          label: Text(l10n.encourage),
                          style: TextButton.styleFrom(
                            backgroundColor: isDark
                                ? KhatwaColors.goldSoftDark
                                : KhatwaColors.goldSoft,
                            foregroundColor: isDark
                                ? KhatwaColors.goldTextDark
                                : KhatwaColors.goldText,
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 9,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

/// Bottom-sheet shell, exactly as the HTML `.sheet`: radius 26
/// top, grab handle 44×5, padding 12/20/calc(22 + safe area).
class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        22 + media.padding.bottom + media.viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Freeze sheet (HTML `#freezeSheet`): hero banner with the
/// spinning snowflake and the available/protected status, the
/// action button (four states), and three accordions — how to
/// earn it, how to use it, this group's numbers.
class _FreezeSheet extends ConsumerStatefulWidget {
  const _FreezeSheet({
    required this.today,
    required this.groupId,
    required this.onActivate,
  });

  final TodayWirdView today;

  /// The group the freeze would protect today.
  final String groupId;

  /// Runs the confirm dialog, the real use, and the ice overlay — owned by the
  /// parent so the confirm runs on the screen's own context, the way the design
  /// closes this sheet first.
  final Future<void> Function() onActivate;

  @override
  ConsumerState<_FreezeSheet> createState() => _FreezeSheetState();
}

class _FreezeSheetState extends ConsumerState<_FreezeSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  )..repeat();

  /// Buying is with the server: the button counts, and a refusal stays here in
  /// one clean sentence instead of leaving the sheet.
  bool _busy = false;
  String? _error;

  AppLocalizations get l10n => AppLocalizations.of(context);

  /// Asks to use the stored freeze: the sheet closes first, the way the design
  /// opens the confirm over the screen and not over this sheet.
  Future<void> _use() async {
    if (_busy) return;
    Navigator.of(context).pop();
    await widget.onActivate();
  }

  /// Buys one freeze for 70 points (one a month, one stored). The counter is
  /// re-read afterwards, so what the sheet shows is the server's answer.
  Future<void> _buy() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(pointsRepositoryProvider).buyFreeze();
    } on PointsException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = pointsErrorMessage(l10n, error.error, widget.today.group.name);
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.errorGeneric;
      });
      return;
    }
    if (!mounted) return;
    // Buying spends points: the balance and the lifetime totals moved.
    KhatwaInvalidation.afterPoints(ref.invalidate);
    setState(() => _busy = false);
    KhatwaToast.show(
      context,
      title: l10n.freezeBuyDone,
      icon: LucideIcons.snowflake,
    );
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final today = widget.today;
    final used = today.freezeUsed;
    final done = today.finished;
    final count = today.freezeCount;
    final points = today.freezePoints;
    final left = AppConstants.freezeCostPoints - points;
    final statusText = used
        ? l10n.freezeProtectedToday
        : count == 0
        ? l10n.freezeNoneAvailable
        : count == 1
        ? l10n.freezeAvailableOne
        : count == 2
        ? l10n.freezeAvailableTwo
        : l10n.freezeAvailableMany(count);
    return _SheetShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Freeze hero: sky gradient, 58px spinning snowflake.
          Container(
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isDark
                    ? const <Color>[Color(0xFF082F49), Color(0xFF0C2436)]
                    : const <Color>[Color(0xFFE0F2FE), Color(0xFFF0F9FF)],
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
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[Color(0xFF38BDF8), Color(0xFF0369A1)],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: RotationTransition(
                    turns: Tween<double>(begin: 0, end: 1 / 6).animate(_spin),
                    child: const Icon(
                      LucideIcons.snowflake,
                      size: 30,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.freezeSheetTitle(today.group.name),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.75,
                          color: ink.withValues(alpha: 0.85),
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      if (!used)
                        Text(
                          l10n.freezeProtectsOneDay,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.75,
                            color: ink.withValues(alpha: 0.85),
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Action button: used → disabled "مفعّل اليوم";
          // done → disabled "لا حاجة للتجميد"; n>0 → primary
          // "استخدم التجميد اليوم" (56px); n=0 → disabled.
          if (used)
            _FreezeDisabledButton(
              label: l10n.freezeActivatedToday,
              icon: LucideIcons.check,
            )
          else if (done)
            _FreezeDisabledButton(label: l10n.freezeDoneNoNeed)
          else if (count > 0)
            SizedBox(
              height: 56,
              child: ElevatedButton(
                onPressed: _busy ? null : () => unawaited(_use()),
                style: ElevatedButton.styleFrom(
                  // HTML `.btn.primary` in dark mode: the bright
                  // pri fill with dark text.
                  backgroundColor: isDark
                      ? KhatwaColors.emeraldDark
                      : KhatwaColors.emerald,
                  foregroundColor: isDark
                      ? const Color(0xFF07332B)
                      : Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                child: Text(l10n.freezeUseToday),
              ),
            )
          else
            _FreezeDisabledButton(label: l10n.freezeNoneYet),
          const SizedBox(height: 16),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.7,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? const Color(0xFFFCA5A5)
                    : const Color(0xFFB91C1C),
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          // Buying is offered only when the server would accept it (70 points
          // and none bought this month), so the button is never a dead end.
          if (!used && (ref.watch(myFreezeProvider).value?.canBuy ?? false))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(
                height: 52,
                child: OutlinedButton(
                  onPressed: _busy ? null : () => unawaited(_buy()),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                    side: BorderSide(
                      color: isDark
                          ? KhatwaColors.emeraldDark
                          : KhatwaColors.emerald,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  child: _busy
                      ? KhatwaSpinner(
                          color: isDark
                              ? KhatwaColors.emeraldDark
                              : KhatwaColors.emerald,
                        )
                      : Text(
                          l10n.freezeBuy(
                            ref.watch(myFreezeProvider).value?.price ??
                                AppConstants.freezeCostPoints,
                          ),
                        ),
                ),
              ),
            ),
          const SizedBox(height: 14),
          _FreezeAccordion(
            icon: LucideIcons.sparkles,
            title: l10n.freezeHowToEarnHtml,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _FreezeStep(
                  icon: LucideIcons.badgeCheck,
                  text: l10n.freezeEarnStep1,
                  boldParts: <String>[l10n.freezeBoldPoints10],
                ),
                const SizedBox(height: 8),
                _FreezeStep(
                  icon: LucideIcons.snowflake,
                  text: l10n.freezeEarnStep2,
                  boldParts: <String>[
                    l10n.freezeBoldPrice,
                    l10n.freezeBoldOneFreeze,
                  ],
                ),
                const SizedBox(height: 12),
                _FreezeProgress(points: points, left: left),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _FreezeAccordion(
            icon: LucideIcons.clock,
            title: l10n.freezeHowToUse,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _FreezeStep(
                  icon: LucideIcons.timer,
                  text: l10n.freezeUseStep1,
                  boldParts: <String>[l10n.freezeBoldBeforeEndOfDay],
                ),
                const SizedBox(height: 8),
                _FreezeStep(
                  icon: LucideIcons.shieldCheck,
                  text: l10n.freezeUseStep2,
                  boldParts: <String>[l10n.freezeBoldStreakSafe],
                ),
                const SizedBox(height: 8),
                _FreezeStep(
                  icon: LucideIcons.users,
                  text: l10n.freezeUseStep3,
                  boldParts: <String>[l10n.freezeBoldEachGroupAlone],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _FreezeAccordion(
            icon: LucideIcons.users,
            title: l10n.freezeGroupDetails,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _FreezeCalcRow(
                  label: l10n.freezeGroupStreakLabel,
                  value: l10n.streakDays(today.groupStreak),
                ),
                _FreezeCalcRow(
                  label: l10n.freezeAvailableHere,
                  value: '$count',
                ),
                _FreezeCalcRow(
                  label: l10n.freezeTodayStatus,
                  value: used
                      ? l10n.freezeStatusProtected
                      : done
                      ? l10n.freezeStatusDone
                      : l10n.freezeStatusPending,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The freeze sheet's disabled action button (54px, soft bg).
class _FreezeDisabledButton extends StatelessWidget {
  const _FreezeDisabledButton({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(16),
      ),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 18, color: pri),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One freeze accordion (HTML `.freeze-acc`): header with a pri
/// icon and a chevron that rotates 180° (.28s); the panel
/// expands .32s.
class _FreezeAccordion extends StatefulWidget {
  const _FreezeAccordion({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  State<_FreezeAccordion> createState() => _FreezeAccordionState();
}

class _FreezeAccordionState extends State<_FreezeAccordion>
    with SingleTickerProviderStateMixin {
  bool _open = false;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          InkWell(
            onTap: _toggle,
            borderRadius: BorderRadius.circular(15),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: <Widget>[
                  Icon(widget.icon, size: 20, color: pri),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                  RotationTransition(
                    turns: Tween<double>(
                      begin: 0,
                      end: 0.5,
                    ).animate(_controller),
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: 20,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizeTransition(
            sizeFactor: _controller,
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

/// One freeze step row: soft bg, radius 15, 34px icon tile,
/// 13px muted text with the key parts in bold ink.
class _FreezeStep extends StatelessWidget {
  const _FreezeStep({
    required this.icon,
    required this.text,
    required this.boldParts,
  });

  final IconData icon;
  final String text;
  final List<String> boldParts;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Container(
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
            child: Icon(
              icon,
              size: 20,
              color: isDark ? const Color(0xFF7DD3FC) : KhatwaColors.freezeDeep,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                  fontSize: 13,
                  height: 1.75,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
                children: _boldPartsSpans(text, boldParts, ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Splits [text] on [boldParts], rendering those parts in bold
/// [ink]; anything not found stays plain.
List<TextSpan> _boldPartsSpans(String text, List<String> boldParts, Color ink) {
  final spans = <TextSpan>[];
  var rest = text;
  while (rest.isNotEmpty) {
    var earliest = -1;
    String? match;
    for (final part in boldParts) {
      final i = rest.indexOf(part);
      if (i >= 0 && (earliest < 0 || i < earliest)) {
        earliest = i;
        match = part;
      }
    }
    if (match == null) {
      spans.add(TextSpan(text: rest));
      break;
    }
    if (earliest > 0) {
      spans.add(TextSpan(text: rest.substring(0, earliest)));
    }
    spans.add(
      TextSpan(
        text: match,
        style: TextStyle(fontWeight: FontWeight.w700, color: ink),
      ),
    );
    rest = rest.substring(earliest + match.length);
  }
  return spans;
}

/// Freeze progress card: "points / 100" row, 9px gradient bar, one 5px
/// segment per full day (4), and the note about what is left.
class _FreezeProgress extends StatelessWidget {
  const _FreezeProgress({required this.points, required this.left});

  final int points;
  final int left;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final track = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final valueColor = isDark
        ? const Color(0xFF7DD3FC)
        : KhatwaColors.freezeDeep;
    final segmentOn = isDark
        ? KhatwaColors.emeraldDark
        : const Color(0xFF38BDF8);
    final filled = (points ~/ AppConstants.pointsPerDay).clamp(
      0,
      AppConstants.freezeProgressDays,
    );
    final note = left <= 0
        ? l10n.freezeProgressNoteReady
        : left <= AppConstants.pointsPerDay
        ? l10n.freezeProgressNoteLeftOne(left)
        : l10n.freezeProgressNoteLeftMany(
            left,
            (left / AppConstants.pointsPerDay).ceil(),
          );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                l10n.freezeProgressTitle,
                style: TextStyle(
                  fontSize: 12.5,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const Spacer(),
              Text(
                '$points / ${AppConstants.freezeCostPoints}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: valueColor,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: 9,
            decoration: BoxDecoration(
              color: line,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                widthFactor: (points / AppConstants.freezeCostPoints).clamp(
                  0.0,
                  1.0,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: isDark
                        ? null
                        : const LinearGradient(
                            colors: <Color>[
                              Color(0xFF38BDF8),
                              Color(0xFF0369A1),
                            ],
                          ),
                    color: isDark ? KhatwaColors.emeraldDark : null,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              for (
                int i = 0;
                i < AppConstants.freezeProgressDays;
                i++
              ) ...<Widget>[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: i < filled ? segmentOn : line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            note,
            style: TextStyle(
              fontSize: 12,
              height: 1.7,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// One "تفاصيل هذه المجموعة" row: label and value, 13.5px,
/// space-between.
class _FreezeCalcRow extends StatelessWidget {
  const _FreezeCalcRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            height: 2.05,
            color: muted,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            height: 2.05,
            fontWeight: FontWeight.w700,
            color: ink,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
  }
}

/// Bid sheet (HTML `#bidSheet`): centred title + sub, stepper
/// (54px round buttons, 44px number that pops on change),
/// summary with gold bold numbers, gold confirm 56px.
/// Clamps 1..20; starts at the current bid, or 3.
class _BidSheet extends ConsumerStatefulWidget {
  const _BidSheet({
    required this.today,
    required this.assignmentId,
    required this.myBid,
    required this.onPlaced,
  });

  final TodayWirdView today;

  /// Today's assignment: what the bid attaches to.
  final String assignmentId;

  /// The caller's existing mazayada today, if any — prefilled with what is
  /// still open, and offered for cancellation while it is still uncounted.
  final ({String id, int pages, int counted, int pending, int startPage})?
  myBid;

  /// Called after the server accepted the bid (the screen shows the overlay).
  final ValueChanged<int> onPlaced;

  @override
  ConsumerState<_BidSheet> createState() => _BidSheetState();
}

class _BidSheetState extends ConsumerState<_BidSheet> {
  late int _bid = (widget.myBid?.pending ?? 3).clamp(1, _maxBid);

  /// The write is with the server: the button goes dead, so it can never be
  /// sent twice, and a refusal keeps the sheet open with one clean sentence.
  bool _busy = false;
  String? _error;

  AppLocalizations get l10n => AppLocalizations.of(context);

  /// The most extra pages today can still hold: the khatmah ends at 604. The
  /// server clamps the same way; the stepper must not offer more than it pays
  /// (it used to stop at 20 for no reason the product had).
  int get _maxBid => (604 - widget.today.toPage).clamp(1, 603);

  void _setBid(int value) {
    if (_busy) return;
    setState(() => _bid = value.clamp(1, _maxBid));
  }

  /// Places (or changes) the bid. The server clamps the pages to what the
  /// khatmah still holds and refuses a bid on a finished wird.
  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(pointsRepositoryProvider)
          .placeBid(assignmentId: widget.assignmentId, extraPages: _bid);
    } on PointsException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = pointsErrorMessage(l10n, error.error, widget.today.group.name);
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.errorGeneric;
      });
      return;
    }
    if (!mounted) return;
    final pages = _bid;
    KhatwaInvalidation.afterPoints(
      ref.invalidate,
      groupId: widget.today.group.id,
    );
    Navigator.of(context).pop();
    widget.onPlaced(pages);
  }

  /// Removes the bid entirely. Only while it is still uncounted: a bid that
  /// counts can only be undone by undoing the wird first (the server says so).
  Future<void> _cancel() async {
    final myBid = widget.myBid;
    if (_busy || myBid == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(pointsRepositoryProvider).cancelBid(myBid.id);
    } on PointsException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = pointsErrorMessage(l10n, error.error, widget.today.group.name);
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.errorGeneric;
      });
      return;
    }
    if (!mounted) return;
    KhatwaInvalidation.afterPoints(
      ref.invalidate,
      groupId: widget.today.group.id,
    );
    KhatwaToast.show(context, title: l10n.bidCancelled);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold;
    final readTo = widget.today.toPage + _bid;
    final startFrom = readTo + 1;
    return _SheetShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.bidSheetTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.bidSheetSub,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.85,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: <Widget>[
                _BidRoundButton(
                  icon: LucideIcons.minus,
                  onPressed: () => _setBid(_bid - 1),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      TweenAnimationBuilder<double>(
                        key: ValueKey<int>(_bid),
                        tween: Tween<double>(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                        builder: (context, t, child) => Transform.scale(
                          scale: 0.85 + 0.15 * t,
                          child: child,
                        ),
                        child: Text(
                          '$_bid',
                          style: TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            fontFamily: AppTheme.fontFamily,
                          ),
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
                ),
                _BidRoundButton(
                  icon: LucideIcons.plus,
                  onPressed: () => _setBid(_bid + 1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: TextStyle(
                fontSize: 13.5,
                height: 1.9,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
              children: <TextSpan>[
                TextSpan(text: '${l10n.bidSummaryReadTo} '),
                TextSpan(
                  text: '$readTo',
                  style: TextStyle(fontWeight: FontWeight.w800, color: gold),
                ),
                const TextSpan(text: ' · '),
                TextSpan(text: '${l10n.bidSummaryStartFrom} '),
                TextSpan(
                  text: '$startFrom',
                  style: TextStyle(fontWeight: FontWeight.w800, color: gold),
                ),
              ],
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.7,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? const Color(0xFFFCA5A5)
                    : const Color(0xFFB91C1C),
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          if (widget.myBid != null) ...<Widget>[
            const SizedBox(height: 4),
            KhatwaGoldButton(
              label: l10n.readNow,
              icon: LucideIcons.bookOpen,
              onPressed: () {
                final bid = widget.myBid!;
                Navigator.of(context).pop();
                unawaited(
                  openMushafReader(context, initialPage: bid.startPage),
                );
              },
            ),
          ],
          if ((widget.myBid?.pending ?? 0) > 0) ...<Widget>[
            const SizedBox(height: 4),
            TextButton(
              onPressed: _busy ? null : () => unawaited(_cancel()),
              child: Text(
                l10n.bidCancel,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          KhatwaGoldButton(
            height: 56,
            label: l10n.bidConfirmLabel(_bid),
            busy: _busy,
            busyLabel: l10n.bidPlacingBusy,
            onPressed: () => unawaited(_submit()),
          ),
        ],
      ),
    );
  }
}

/// Opens the real bid sheet — shared by the Today screen and the group screen,
/// which show the same sheet for the same assignment.
///
/// The sheet owns the write: its controls go dead while it waits, a refusal
/// keeps the chosen pages and says one clean sentence in place, and [onPlaced]
/// runs only after the server accepted.
Future<void> showKhatwaBidSheet({
  required BuildContext context,
  required TodayWirdView today,
  required String assignmentId,
  required ({String id, int pages, int counted, int pending, int startPage})?
  myBid,
  required ValueChanged<int> onPlaced,
}) {
  return showKhatwaModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _BidSheet(
      today: today,
      assignmentId: assignmentId,
      myBid: myBid,
      onPlaced: onPlaced,
    ),
  );
}

/// Opens the real freeze sheet — shared the same way. [onActivate] belongs to
/// the screen, because the design closes the sheet before the confirm appears.
Future<void> showKhatwaFreezeSheet({
  required BuildContext context,
  required TodayWirdView today,
  required String groupId,
  required Future<void> Function() onActivate,
}) {
  return showKhatwaModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) =>
        _FreezeSheet(today: today, groupId: groupId, onActivate: onActivate),
  );
}

/// Bid stepper round button: 54px circle, card bg + line border,
/// pri icon 24.
class _BidRoundButton extends StatelessWidget {
  const _BidRoundButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Material(
      color: cardColor,
      shape: CircleBorder(side: BorderSide(color: line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 54,
          height: 54,
          child: Icon(icon, size: 24, color: pri),
        ),
      ),
    );
  }
}

/// The rich wird card, exactly as the prototype renders it.
///
/// Gradient 160deg #0E4F45 → #0A3A33, radius 24, padding 13/15,
/// decorative ring top-left, freeze button top-left (inline-end),
/// group pill, "ورد اليوم", big page range, sub-line, gold
/// finish button, two soft buttons, countdown line.
class _WirdCard extends StatelessWidget {
  const _WirdCard({
    required this.today,
    required this.finished,
    required this.undoing,
    required this.finishKey,
    required this.onGroupTap,
    required this.onFreezeTap,
    required this.onFinish,
    required this.onUndo,
    required this.onReadNow,
    required this.onBid,
    required this.onFinishBid,
    required this.finishingBid,
  });

  final TodayWirdView today;
  final bool finished;

  /// The done box is playing its undo-out animation.
  final bool undoing;

  /// Bumped on every undo so the finish button springs back in.
  final int finishKey;
  final VoidCallback onGroupTap;
  final VoidCallback onFreezeTap;
  final VoidCallback onFinish;
  final VoidCallback onUndo;
  final VoidCallback onReadNow;
  final VoidCallback onBid;
  final VoidCallback onFinishBid;

  /// The bid confirmation is in flight (the done box's button goes dead).
  final bool finishingBid;

  static const TextStyle _white15 = TextStyle(
    color: Colors.white,
    fontSize: 15,
    fontFamily: AppTheme.fontFamily,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final group = today.group;
    final totalPages = today.pageCount + today.bidPages;
    final pendingBid = today.bidPages - today.bidAwarded;
    final bidSuffix = today.bidPages > 0
        ? ' (${l10n.bidWord} +${today.bidPages} '
              '${pendingBid > 0 ? l10n.bidNotFinishedYet : l10n.bidDoneWord})'
        : '';
    final sub = '$totalPages ${l10n.pages}$bidSuffix';
    // The honest label above the range: the server's due range decides whether
    // today is the ordinary portion, a backlog, or pages read ahead.
    final portion = today.portion;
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
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // Decorative arc, BEHIND the card content — the HTML
              // `.today-card::after` ring, drawn as an arc ONLY
              // (see HeroArc): a 190px circle at top:-48px,
              // inset-inline-end:-48px (the LEFT edge in RTL),
              // border 26px rgba(255,255,255,.06). Larger and lower
              // than the HTML 150px so it reads clearly: the arc
              // enters through the top edge and exits through the
              // left edge, reaching 142px into the card. Nothing is
              // drawn outside the card, in light or dark mode — no
              // full circle, no clipping.
              const HeroArc(
                diameter: 190,
                top: -48,
                left: -48,
                strokeWidth: 26,
                padTop: 13,
                padLeft: 15,
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // Group pill: sized to its content, ending at the
                  // chevron arrow — it must NOT stretch across to the
                  // freeze button side. Flexible (loose) lets the pill
                  // shrink to its content; the 56px spacer still
                  // reserves room for the absolute freeze button.
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: InkWell(
                          onTap: onGroupTap,
                          borderRadius: BorderRadius.circular(99),
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const Icon(
                                  LucideIcons.users,
                                  size: 22,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '${group.name} · '
                                    '${l10n.membersCount(group.memberCount)}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  LucideIcons.chevronDown,
                                  size: 17,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 56),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (portion != null)
                    Text(
                      switch (portion) {
                        WirdPortion.today => l10n.wirdToday,
                        WirdPortion.backlog => l10n.wirdBacklog,
                        WirdPortion.ahead => l10n.wirdAhead,
                      },
                      style: _white15.copyWith(
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    '${today.fromPage} ← ${today.endPage}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 31,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    style: _white15.copyWith(
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                  // HTML: the gold button sits 9px below the
                  // sub-line; the done box sits 14px below it.
                  SizedBox(height: finished ? 14 : 9),
                  // The five states live in ONE widget, shared with a group's
                  // الورد tab, so the two screens can never drift apart.
                  if (!finished && finishKey > 0)
                    _RewindIn(
                      key: ValueKey<int>(finishKey),
                      child: WirdActionBlock(
                        view: today,
                        finished: finished,
                        undoing: undoing,
                        finishingBid: finishingBid,
                        biddingOn: today.group.biddingOn,
                        onFinish: onFinish,
                        onUndo: onUndo,
                        onBid: onBid,
                        onFinishBid: onFinishBid,
                        onReadNow: onReadNow,
                      ),
                    )
                  else
                    WirdActionBlock(
                      view: today,
                      finished: finished,
                      undoing: undoing,
                      finishingBid: finishingBid,
                      biddingOn: today.group.biddingOn,
                      onFinish: onFinish,
                      onUndo: onUndo,
                      onBid: onBid,
                      onFinishBid: onFinishBid,
                      onReadNow: onReadNow,
                    ),
                  const SizedBox(height: 7),
                  Row(
                    children: <Widget>[
                      const Icon(
                        LucideIcons.timer,
                        size: 24,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: _CountdownLine()),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        // Freeze button, absolute top-left (inline-end in RTL).
        // The count comes from `my_freeze()`, so the chip renders only
        // when there is something true to show (never an invented 0).
        if (today.freezeCount > 0 || today.freezeUsed)
          Positioned(
            top: 14,
            left: 14,
            child: _FreezeButton(
              count: today.freezeCount,
              used: today.freezeUsed,
              onTap: onFreezeTap,
            ),
          ),
      ],
    );
  }
}

/// Freeze button: 40px glassy blue circle with a 19px white
/// count badge at its bottom-right corner.
///
/// Flat, exactly like the HTML: no shadow, no elevation, no drop
/// shadow anywhere. The snowflake turns slowly, like the HTML's
/// 9s freezeSpin (0° → 60°, looping).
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
    // HTML `.freeze-btn`: used → a solid blue gradient
    // (#38bdf8→#0369a1) and the count badge becomes a check;
    // 0 available (`.none`) → opacity .55, grayscale.
    final none = !widget.used && widget.count == 0;
    final Widget button = SizedBox(
      width: 40,
      height: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          KhatwaPressScale(
            pressedScale: 0.9,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.onTap,
                customBorder: const CircleBorder(),
                child: Container(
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
                      color: widget.used
                          ? const Color(0xFF7DD3FC)
                          : solidOver(
                              const Color(0xA6BAE6FD),
                              KhatwaColors.hero,
                            ),
                    ),
                  ),
                  child: RotationTransition(
                    turns: Tween<double>(begin: 0, end: 1 / 6).animate(_spin),
                    child: const Icon(
                      LucideIcons.snowflake,
                      size: 21,
                      color: Color(0xFFDFF3FF),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -4,
            right: -4,
            child: widget.used
                // HTML `freezeCheckPop` (.5s): the badge pops in
                // as a 21px check once the freeze is used.
                ? TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 500),
                    curve: const Cubic(0.34, 1.56, 0.64, 1),
                    builder: (context, t, child) {
                      final scale = t < 0.6
                          ? 0.3 + 0.88 * (t / 0.6)
                          : 1.18 - 0.18 * ((t - 0.6) / 0.4);
                      return Transform.scale(scale: scale, child: child);
                    },
                    child: Container(
                      width: 21,
                      height: 21,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xCC7DD3FC),
                          width: 2,
                        ),
                      ),
                      child: const Icon(
                        LucideIcons.check,
                        size: 12,
                        color: KhatwaColors.freezeDeep,
                      ),
                    ),
                  )
                : Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xCC7DD3FC),
                        width: 2,
                      ),
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 19,
                      minHeight: 19,
                    ),
                    child: Text(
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
    );
    if (!none) return button;
    return Opacity(
      opacity: 0.55,
      child: ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.2126,
          0.7152,
          0.0722,
          0,
          0,
          0.2126,
          0.7152,
          0.0722,
          0,
          0,
          0.2126,
          0.7152,
          0.0722,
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

/// Rewind-in: the finish button springs back after an undo
/// (HTML `rewindIn`, .52s) — fades in from 14px below at .94
/// scale, overshooting to 1.02 before settling.
class _RewindIn extends StatelessWidget {
  const _RewindIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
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

/// Finish success overlay — the HTML `.fx` success popup, as
/// native Flutter motion:
///
/// * dimmed backdrop fading in (.25s);
/// * a centred card (300px, radius 28) springing in from scale
///   .85 / 18px down (.4s spring);
/// * a 96px ring whose green arc draws itself (.65s) around a
///   44px check that pops in at .25s;
/// * 28 gold/emerald/white confetti pieces falling for 1.5s;
/// * title 19px + detail 13.5px muted.
///
/// Auto-hides after 1.75s (the parent removes it).
class _FinishFx extends StatefulWidget {
  const _FinishFx({
    super.key,
    required this.title,
    required this.detail,
    this.gold = false,
  });

  final String title;
  final String detail;

  /// Gold FX (finishing a bid): gold ring + gavel instead of the
  /// green ring + check.
  final bool gold;

  @override
  State<_FinishFx> createState() => _FinishFxState();
}

class _FinishFxState extends State<_FinishFx>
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
  /// (like the HTML's independent Math.random calls) instead of
  /// lining up in a diagonal stream.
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
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final track = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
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
                      color: cardColor,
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
                                      _ConfettiPiece(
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
                              // Drawn ring + popping check.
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
                                          painter: _RingPainter(
                                            progress: progress,
                                            trackColor: track,
                                            progressColor: widget.gold
                                                ? KhatwaColors.gold
                                                : KhatwaColors.success,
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
                                        // HTML fxIconPop (.55s, .25s delay,
                                        // cubic-bezier(.34,1.56,.64,1)):
                                        // 0%: scale .3, rotate -14°, opacity 0;
                                        // 60%: scale 1.18, rotate 4°,
                                        // opacity 1;
                                        // 100%: scale 1, rotate 0°.
                                        final delayed = ((t * 800 - 250) / 550)
                                            .clamp(0.0, 1.0);
                                        final eased = const Cubic(
                                          0.34,
                                          1.56,
                                          0.64,
                                          1,
                                        ).transform(delayed);
                                        final double scale;
                                        final double rotation;
                                        final double opacity;
                                        if (eased <= 0.6) {
                                          final q = eased / 0.6;
                                          scale = 0.3 + 0.88 * q;
                                          rotation =
                                              (-14 + 18 * q) * 3.14159 / 180;
                                          opacity = q;
                                        } else {
                                          final q = (eased - 0.6) / 0.4;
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
                                        widget.gold
                                            ? LucideIcons.gavel
                                            : LucideIcons.check,
                                        size: 44,
                                        color: widget.gold
                                            ? KhatwaColors.gold
                                            : (isDark
                                                  ? KhatwaColors.successBright
                                                  : KhatwaColors.success),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                widget.title,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: ink,
                                  fontFamily: AppTheme.fontFamily,
                                  // Overlay content has no Material ancestor:
                                  // without this the fallback DefaultTextStyle
                                  // draws a double yellow underline.
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                widget.detail,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.8,
                                  color: muted,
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

/// One confetti piece — the HTML `showFx` burst, exactly:
/// 8×13px, radius 2, one of 5 colours, falling 340px in 1.5s
/// with cubic-bezier(.2,.7,.4,1) easing, rotating 0→560deg
/// and fading 1→0. [progress] is the linear 0..1 fall progress.
class _ConfettiPiece extends StatelessWidget {
  const _ConfettiPiece({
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

/// The success ring: a soft track circle with a green arc that
/// draws itself from the top as [progress] goes 0 → 1.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const double stroke = 6;
    canvas
      ..drawCircle(
        center,
        42,
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      )
      ..drawArc(
        Rect.fromCircle(center: center, radius: 42),
        -1.5708,
        6.28318 * progress,
        false,
        Paint()
          ..color = progressColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Live countdown to the end of the day, ticking every second:
/// "يتبقى على نهاية اليوم 09:59:23 (توقيت دمشق)".
class _CountdownLine extends StatefulWidget {
  @override
  State<_CountdownLine> createState() => _CountdownLineState();
}

class _CountdownLineState extends State<_CountdownLine> {
  Timer? _timer;
  Duration _left = Duration.zero;

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    // The one time authority does the arithmetic (see DamascusTime): the
    // countdown targets the coming **Damascus** midnight, so it reads correctly
    // whatever the phone's own timezone is.
    final left = DamascusTime.untilMidnight(DateTime.now());
    setState(() => _left = left);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final h = _left.inHours.toString().padLeft(2, '0');
    final m = (_left.inMinutes % 60).toString().padLeft(2, '0');
    final s = (_left.inSeconds % 60).toString().padLeft(2, '0');
    return RichText(
      text: TextSpan(
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.85),
          fontSize: 12.5,
          fontFamily: AppTheme.fontFamily,
        ),
        children: <TextSpan>[
          TextSpan(text: '${l10n.countdownPrefix} '),
          TextSpan(
            text: '$h:$m:$s',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: ' ${l10n.damascusTime}'),
        ],
      ),
    );
  }
}

/// The three stat cards under the wird card: personal streak,
/// group streak, and who has not finished yet (tappable, with
/// overlapping member avatars instead of an icon).
class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.today, required this.onNotFinishedTap});

  final TodayWirdView today;
  final VoidCallback onNotFinishedTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    Widget card({required Widget child, VoidCallback? onTap}) {
      final Widget body = Container(
        // 80px is a **floor**, not a cap. A label that needs a second line —
        // «سلسلة المجموعة» on a narrow phone, or any label at a large system
        // text scale — grows the card instead of being clipped, and the row
        // below measures the tallest card so all three stay equal (owner's
        // report, 2026-12-12).
        constraints: const BoxConstraints(minHeight: 80),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: line),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[child],
        ),
      );
      if (onTap == null) return Expanded(child: body);
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: body,
        ),
      );
    }

    Widget stat({
      required Widget top,
      required int value,
      required String label,
    }) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          top,
          const SizedBox(height: 2),
          _CountUp(
            value: value,
            style: TextStyle(
              // HTML final block ("today fits above the flush
              // nav"): .stat b is 17px — the 19px seen in an
              // earlier block was overridden. 19px also overflowed
              // the 80px card by 1px in the golden test.
              fontSize: 17,
              fontWeight: FontWeight.w700,
              height: 1.2,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // The card's inner width, handed to the avatar stack so it can pick how
        // many circles fit. It could measure itself, but a `LayoutBuilder`
        // cannot report an intrinsic size — and the row below sizes its cards
        // exactly that way, so a nested one would throw.
        final innerWidth = (constraints.maxWidth - 20) / 3 - 18;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              card(
                child: stat(
                  top: const Icon(
                    LucideIcons.flame,
                    size: 24,
                    color: KhatwaColors.gold,
                  ),
                  value: today.personalStreak,
                  label: l10n.personalStreak,
                ),
              ),
              const SizedBox(width: 10),
              card(
                child: stat(
                  top: const Icon(
                    LucideIcons.usersRound,
                    size: 24,
                    color: KhatwaColors.gold,
                  ),
                  value: today.groupStreak,
                  label: l10n.groupStreak,
                ),
              ),
              const SizedBox(width: 10),
              card(
                onTap: onNotFinishedTap,
                child: stat(
                  top: today.notFinished.isEmpty
                      ? Icon(
                          LucideIcons.badgeCheck,
                          size: 24,
                          color: isDark
                              ? KhatwaColors.successBright
                              : KhatwaColors.success,
                        )
                      : _PendingAvatars(
                          members: today.notFinished,
                          maxWidth: innerWidth,
                        ),
                  value: today.notFinished.length,
                  label: today.notFinished.isEmpty
                      ? l10n.allFinished
                      : l10n.notFinishedYet,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Count-up number, like the HTML prototype's `animateCounts`:
/// the value ticks up from the previous value (or from 0 on first
/// build) over 550ms with ease-out cubic whenever it changes —
/// e.g. when the group switches and the group streak changes.
class _CountUp extends StatefulWidget {
  const _CountUp({required this.value, required this.style});

  final int value;
  final TextStyle style;

  @override
  State<_CountUp> createState() => _CountUpState();
}

class _CountUpState extends State<_CountUp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );
  late Animation<int> _animation = IntTween(
    begin: 0,
    end: widget.value,
  ).animate(_controller);

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void didUpdateWidget(_CountUp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _animation = IntTween(begin: oldWidget.value, end: widget.value).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
      );
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) =>
          Text('${_animation.value}', style: widget.style),
    );
  }
}

/// Overlapping 26px member avatars (the member's photo, or their first letter
/// on the member colour, 2px card-coloured border, -8px overlap) for the third
/// stat.
///
/// Exactly like the HTML `.pending-avas`: at most 3 avatars, then
/// a "+N" chip for the rest — and never wider than the card: the
/// row is capped to the avatars that actually fit in the stat
/// card, so it can never overflow past the card edge on a narrow
/// screen. At 390px the card fits 3 avatars + the chip, like HTML.
class _PendingAvatars extends StatelessWidget {
  const _PendingAvatars({required this.members, required this.maxWidth});

  final List<UiMember> members;

  /// The stat card's inner width, handed in by the caller: this widget used to
  /// measure itself with a `LayoutBuilder`, which cannot report an intrinsic
  /// size — and the row above sizes its three cards exactly that way.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final borderColor = isDark ? KhatwaColors.darkCard : Colors.white;
    // Slots: one 26px circle, then 18px per extra circle (26px overlapping by
    // 8px). The row is capped to the avatars the card actually holds, so it can
    // never overflow past the card edge on a narrow screen.
    final maxSlots = ((maxWidth - 26) / 18).floor() + 1;
    final total = members.length;
    int avatarCount;
    bool showMore;
    if (total <= 3) {
      if (total <= maxSlots) {
        avatarCount = total;
        showMore = false;
      } else {
        avatarCount = maxSlots - 1;
        showMore = true;
      }
    } else if (maxSlots >= 4) {
      avatarCount = 3;
      showMore = true;
    } else {
      avatarCount = maxSlots - 1;
      showMore = true;
    }
    if (avatarCount < 0) avatarCount = 0;
    final slots = avatarCount + (showMore ? 1 : 0);
    // HTML: 26px circles with -8px overlap. Flutter forbids
    // negative margins, so the overlap is done with a Stack.
    final width = slots <= 1 ? 26.0 : 26.0 + (slots - 1) * 18.0;
    final shown = members.take(avatarCount).toList();
    return SizedBox(
      width: width,
      height: 26,
      child: Stack(
        children: <Widget>[
          for (int i = 0; i < shown.length; i++)
            Positioned(
              // In RTL the first avatar sits at the physical right.
              right: i * 18.0,
              top: 0,
              child: KhatwaAvatar(
                name: shown[i].name,
                backgroundColor: shown[i].color,
                imageUrl: shown[i].avatarUrl,
                size: 26,
                border: Border.all(color: borderColor, width: 2),
              ),
            ),
          if (showMore)
            Positioned(
              right: shown.length * 18.0,
              top: 0,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: isDark
                      ? KhatwaColors.darkSoft
                      : KhatwaColors.lightSoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: borderColor, width: 2),
                ),
                alignment: Alignment.center,
                child: Text(
                  '+${total - avatarCount}',
                  style: TextStyle(
                    color: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "هذا الأسبوع" card: 26px day dots (green check / blue
/// snowflake / red x / dashed today) with 12px muted labels.
class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.today});

  final TodayWirdView today;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final labels = <String>[
      l10n.sunday,
      l10n.monday,
      l10n.tuesday,
      l10n.wednesday,
      l10n.thursday,
      l10n.friday,
      l10n.today,
    ];
    return Container(
      // No bottom margin: the 9px gap below comes from the
      // SizedBox between the week card and the groups section.
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: line),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                l10n.thisWeek,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const Spacer(),
              Text(
                today.finished ? l10n.wellDone : l10n.weekNotDone,
                style: TextStyle(
                  fontSize: 13,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (int i = 0; i < today.weekStates.length; i++)
                _WeekDayCell(
                  label: labels[i],
                  state: today.weekStates[i],
                  muted: muted,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WeekDayCell extends StatelessWidget {
  const _WeekDayCell({
    required this.label,
    required this.state,
    required this.muted,
  });

  final String label;
  final WeekDayState state;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    Widget dot;
    switch (state) {
      case WeekDayState.done:
        dot = Container(
          width: 26,
          height: 26,
          decoration: const BoxDecoration(
            color: KhatwaColors.success,
            shape: BoxShape.circle,
          ),
          child: const Icon(LucideIcons.check, size: 19, color: Colors.white),
        );
      case WeekDayState.frozen:
        dot = Container(
          width: 26,
          height: 26,
          decoration: const BoxDecoration(
            color: KhatwaColors.freezeBlue,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            LucideIcons.snowflake,
            size: 19,
            color: Colors.white,
          ),
        );
      case WeekDayState.missed:
        dot = Container(
          width: 26,
          height: 26,
          decoration: const BoxDecoration(
            color: KhatwaColors.danger,
            shape: BoxShape.circle,
          ),
          child: const Icon(LucideIcons.x, size: 19, color: Colors.white),
        );
      case WeekDayState.none:
        dot = Opacity(
          opacity: 0.6,
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(LucideIcons.minus, size: 19, color: muted),
          ),
        );
      case WeekDayState.today:
        dot = CustomPaint(
          size: const Size(26, 26),
          painter: _DashedCirclePainter(
            color: isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
          ),
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            child: Icon(
              LucideIcons.clock,
              size: 19,
              color: isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
            ),
          ),
        );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        dot,
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: muted,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
  }
}

/// 2px dashed circle (the "today" dot in the week strip).
class _DashedCirclePainter extends CustomPainter {
  _DashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const double dash = 4;
    const double gap = 3;
    final circumference = 3.14159 * size.width;
    double drawn = 0;
    while (drawn < circumference) {
      final start = drawn / circumference * 6.28318 - 1.5708;
      final end = (drawn + dash) / circumference * 6.28318 - 1.5708;
      canvas.drawArc(
        Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
        start,
        end - start,
        false,
        paint,
      );
      drawn += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Wraps a tappable child with the standard press-scale feedback
/// ([KhatwaMotion.pressScaleStrip]) so a tap is felt at once.
///
/// It only tracks the press and never owns the tap: the child keeps
/// its own gesture handling (the row's `onTap`), so navigation is
/// untouched. The wrapper's own tap recogniser loses the gesture
/// arena to the child and merely resets its scale on release or on
/// cancel — including when a scroll drag wins, so it never sticks.
class _PressableCard extends StatefulWidget {
  const _PressableCard({required this.child});

  /// The tappable content whose press is animated.
  final Widget child;

  @override
  State<_PressableCard> createState() => _PressableCardState();
}

class _PressableCardState extends State<_PressableCard> {
  /// The child is currently held down.
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? KhatwaMotion.pressScaleStrip : 1,
        duration: KhatwaMotion.press,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// "مجموعاتي" card: white card, 34px gradient tiles, name +
/// meta, gold "5/8 أنهوا" tag (soft emerald when all done),
/// hairline dividers, light-fade press only.
class _GroupsCard extends StatelessWidget {
  const _GroupsCard({required this.groups, required this.onTap});

  final List<UiGroup> groups;
  final ValueChanged<UiGroup> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return Container(
      // HTML `.groups-card`: padding 4px top/bottom, 14px sides;
      // no bottom margin (the view's 122px bottom padding is
      // the space below it).
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: line),
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < groups.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, thickness: 1, color: line),
            _PressableCard(
              child: _GroupRow(group: groups[i], onTap: () => onTap(groups[i])),
            ),
          ],
        ],
      ),
    );
  }
}

/// One group row, as in the prototype's .gi: 34px gradient tile
/// with a 23px white icon, name 15px w600, meta 13px muted,
/// trailing tag. Press = light fade only (opacity .7).
class _GroupRow extends StatefulWidget {
  const _GroupRow({
    required this.group,
    required this.onTap,
    this.selected = false,
    this.selectedLabel,
  });

  final UiGroup group;
  final bool selected;
  final String? selectedLabel;
  final VoidCallback onTap;

  @override
  State<_GroupRow> createState() => _GroupRowState();
}

class _GroupRowState extends State<_GroupRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final group = widget.group;
    final allDone = group.doneCount >= group.memberCount;
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: Opacity(
        opacity: _pressed ? 0.7 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: <Widget>[
              GroupTile(
                color: group.color,
                colorEnd: group.colorEnd,
                iconName: group.iconName,
                pictureUrl: group.pictureUrl,
                // 46 rather than the 34 default: the group's picture is the
                // one thing that tells the rows apart, so it reads at a glance.
                size: 46,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            group.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: ink,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ),
                        if (widget.selected && widget.selectedLabel != null)
                          Container(
                            margin: const EdgeInsets.only(right: 4),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? KhatwaColors.darkSoft
                                  : KhatwaColors.lightSoft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              widget.selectedLabel!,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? KhatwaColors.emeraldDark
                                    : KhatwaColors.emerald,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      <String>[
                        l10n.pagesPerDayShort(group.pagesPerDay),
                        // The group's own streak, read with the group row.
                        // When the server did not send it the line stops at
                        // the pages instead of printing a 0 nobody measured.
                        if (group.streak case final streak?)
                          l10n.streakDays(streak),
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 13,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: allDone
                      ? (isDark
                            ? KhatwaColors.darkSoft
                            : KhatwaColors.lightSoft)
                      : (isDark
                            ? KhatwaColors.goldSoftDark
                            : KhatwaColors.goldSoft),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  l10n.doneOfTotal(group.doneCount, group.memberCount),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: allDone
                        ? (isDark
                              ? KhatwaColors.emeraldDark
                              : KhatwaColors.emerald)
                        : (isDark
                              ? KhatwaColors.goldTextDark
                              : KhatwaColors.goldText),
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

/// Empty state (no groups yet): gradient card with the dashed
/// ring art, gold create button and two soft buttons.
/// Join-by-code sheet: 6-digit code field + join button.
class _JoinByCodeSheet extends ConsumerStatefulWidget {
  const _JoinByCodeSheet();

  @override
  ConsumerState<_JoinByCodeSheet> createState() => _JoinByCodeSheetState();
}

class _JoinByCodeSheetState extends ConsumerState<_JoinByCodeSheet> {
  /// Localizations for this sheet's methods (build declares its own `l10n`,
  /// which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  final TextEditingController _codeController = TextEditingController();
  bool _invalid = false;

  /// The join is with the server: the button counts, so it cannot be pressed
  /// twice.
  bool _busy = false;

  /// The server's refusal, in one clean sentence inside the sheet.
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  /// Joins with the typed code. The sheet stays open on a refusal, so the code
  /// is never lost and the user can fix it.
  Future<void> _submit() async {
    if (_busy) return;
    final code = _codeController.text.trim();
    if (code.length != AppConstants.inviteCodeLength) {
      setState(() => _invalid = true);
      return;
    }
    // Already in it? Say so instead of asking the server to join twice.
    final normalized = code.toUpperCase();
    final mine = ref.read(myGroupsProvider).value ?? const [];
    for (final group in mine) {
      if (group.inviteCode.toUpperCase() != normalized) continue;
      // HTML `addJoinedGroup`: error toast, users icon.
      KhatwaToast.show(
        context,
        title: l10n.alreadyMember,
        detail: l10n.alreadyMemberDetail(group.name),
        type: ToastType.error,
        icon: LucideIcons.users,
      );
      return;
    }
    setState(() {
      _invalid = false;
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(myGroupsProvider.notifier).join(code);
      if (!mounted) return;
      if (result.pending) {
        // Known seam: the code opened a request, not a membership.
        KhatwaToast.show(
          context,
          title: l10n.groupJoinTitle,
          detail: l10n.privacyByApprovalTitle,
          icon: LucideIcons.clock,
        );
      } else if (result.groupId != null) {
        await ref.read(selectedGroupIdProvider.notifier).select(result.groupId);
        if (!mounted) return;
        KhatwaSuccessFx.show(
          context,
          icon: LucideIcons.users,
          title: l10n.joinedGroup,
          detail: l10n.logJoinedByCodeDetail(result.name ?? code, code),
        );
      }
      Navigator.of(context).pop();
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _joinError(l10n, error.error);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.errorGeneric;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    return _SheetShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.joinByCode,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.joinByCodeHint,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.85,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 18),
          // HTML .code-input: radius 13, 17px, letter-spacing 3,
          // centred, LTR, min-height 56. The code itself is four uppercase
          // letters/digits (AppConstants), and the field does the normalising:
          // uppercase, no spaces, alphanumeric only.
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              height: 56,
              child: TextField(
                controller: _codeController,
                keyboardType: TextInputType.text,
                textCapitalization: TextCapitalization.characters,
                // Typing again clears the last refusal.
                onChanged: (_) {
                  if (_invalid || _error != null) {
                    setState(() {
                      _invalid = false;
                      _error = null;
                    });
                  }
                },
                maxLength: AppConstants.inviteCodeLength,
                inputFormatters: <TextInputFormatter>[
                  CodeTextInputFormatter(length: AppConstants.inviteCodeLength),
                ],
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  letterSpacing: 3,
                  fontFamily: AppTheme.fontFamily,
                ),
                decoration: InputDecoration(
                  hintText: l10n.joinCodeFieldHint,
                  filled: true,
                  fillColor: soft,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide.none,
                  ),
                  counterText: '',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 18,
                  ),
                ),
              ),
            ),
          ),
          if (_invalid || _error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _invalid ? l10n.errorTitle : _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: KhatwaColors.danger),
            ),
          ],
          const SizedBox(height: 16),
          // HTML .btn.primary: emerald, 54px — in dark mode the
          // bright pri fill with dark text.
          SizedBox(
            height: 54,
            child: ElevatedButton(
              onPressed: _busy ? null : () => unawaited(_submit()),
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark
                    ? KhatwaColors.emeraldDark
                    : KhatwaColors.emerald,
                foregroundColor: isDark
                    ? const Color(0xFF07332B)
                    : Colors.white,
                disabledBackgroundColor:
                    (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald)
                        .withValues(alpha: 0.6),
                disabledForegroundColor: isDark
                    ? const Color(0xFF07332B)
                    : Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                textStyle: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              child: _busy
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        KhatwaSpinner(
                          size: 16,
                          color: isDark
                              ? const Color(0xFF07332B)
                              : Colors.white,
                        ),
                        const SizedBox(width: 8),
                        Text(l10n.joining),
                      ],
                    )
                  : Text(l10n.join),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Today screen's placeholder, at the geometry of the real blocks below it:
/// the wird card's 24 radius, the stats row's three 80px cards with 8px gaps,
/// and the week card's 18 radius with its 9px paddings.
///
/// The stats row and the week card are drawn at their exact heights (80, and
/// the week card's own paddings around its two rows); the wird card is
/// content-driven, so its block keeps the card's radius and the 150 ms fade
/// covers the few pixels the content itself decides.
class _TodaySkeleton extends StatelessWidget {
  const _TodaySkeleton();

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final width = MediaQuery.sizeOf(context).width - 32;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        KhatwaSkeleton(width: width, height: 330, radius: 24),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            for (int i = 0; i < 3; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Container(
                  height: 80,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: t.line),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      KhatwaSkeleton.line(width: 26, height: 17),
                      SizedBox(height: 6),
                      KhatwaSkeleton.line(width: 46, height: 10),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const KhatwaSkeleton.line(width: 84, height: 15),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  for (int i = 0; i < 7; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 6),
                    const Expanded(
                      child: Column(
                        children: <Widget>[
                          KhatwaSkeleton.line(width: 18, height: 11),
                          SizedBox(height: 6),
                          KhatwaSkeleton.circle(size: 22),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
