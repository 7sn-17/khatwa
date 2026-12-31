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
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/features/adhkar/application/adhkar_card_schedule.dart';
import 'package:khatwa/features/adhkar/application/adhkar_clock.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/open_mushaf_reader.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/avatar_cache.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/mazayada_provider.dart';
import 'package:khatwa/logic/providers/name_cache.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/logic/providers/suggestions_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/screens/adhkar/open_adhkar_category.dart';
// The bell badge's unread count is still the demo store (notifications are a
// separate B.1 item); the import is prefixed so the presentation models come
// from `ui_models.dart`, not its re-export.
import 'package:khatwa/ui/screens/create_group/create_group_screen.dart';
import 'package:khatwa/ui/screens/group/group_screen.dart';
import 'package:khatwa/ui/screens/groups/groups_screen.dart';
import 'package:khatwa/ui/widgets/adhkar_today_card.dart';
import 'package:khatwa/ui/widgets/code_input.dart';
import 'package:khatwa/ui/widgets/design/encourage_heart.dart';
import 'package:khatwa/ui/widgets/design/khatwa_celebration.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/offline_saved_label.dart';
import 'package:khatwa/ui/widgets/design/points_message.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/design/wird_message.dart';
import 'package:khatwa/ui/widgets/group_membership_dialogs.dart';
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
  GroupError.aheadOfGroup => l10n.errorAheadOfGroup,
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

  /// The last streak snapshot sent to the device's reminder service, so a
  /// rebuild does not re-arm the evening warning on every frame.
  String? _lastReminderStreak;

  /// The members whose two-a-day nudge limit the server has just told us is
  /// spent. The state itself is the server's (`UiMember.nudgesToday`); this
  /// only mirrors its own "0 left" answer so «شجّعته» appears at once.
  final Set<String> _nudgedOut = <String>{};

  Timer? _weakTimer;
  bool _weakShown = false;

  @override
  void dispose() {
    _weakTimer?.cancel();
    super.dispose();
  }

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
      personalStreakFrozen: base.personalStreakFrozen,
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
      hasLeadingReadPage: base.hasLeadingReadPage,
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
    final state = ref.read(mySanctionStateProvider).value;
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
      if (mounted) {
        KhatwaToast.show(
          context,
          title: AppLocalizations.of(context).wirdNotAvailable,
        );
      }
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
      await _finishBidIfPending(groupId);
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
      final result = await ref
          .read(offlineSyncProvider)
          .completeMazayada(assignmentId: assignmentId, groupId: groupId);
      if (result.queued) return;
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
    var queuedFinish = false;
    try {
      final result = await ref
          .read(offlineSyncProvider)
          .completeMazayada(assignmentId: assignmentId, groupId: groupId);
      if (result.queued) {
        queuedFinish = true;
      } else if ((result.serverValue ?? 0) == 0) {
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
    if (queuedFinish) {
      KhatwaToast.show(context, title: l10n.bidFinishSavedOffline);
      return;
    }
    _showFinishFx(
      title: l10n.fxFinishBidTitle,
      // A mazayada page is worth a point, and every page counts (2026-12-13):
      // the confirmed pages are the points, with no 10-per-page figure behind
      // them (that was the old economy's page reward, not this one's).
      detail: l10n.fxFinishBidSub(group.name, pending, pending),
      gold: true,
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

  void _openBidSheet() {
    final today = _today;
    final groupId = _currentId;
    if (today == null || groupId == null) return;
    // A bid hangs off today's assignment: with no assignment there is nothing
    // to bid on, and the server would refuse anyway.
    final assignment = ref.read(todayWirdProvider(groupId)).value?.assignment;
    if (assignment == null) {
      KhatwaToast.show(
        context,
        title: AppLocalizations.of(context).wirdNotAvailable,
      );
      return;
    }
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
            KhatwaCelebration.show(
              context,
              confetti: false,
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

  Future<void> _openAdhkarCard(
    AdhkarCardSlot slot,
    PrayerController prayer,
    AdhkarProgressService progress,
  ) async {
    final category = switch (slot.state) {
      AdhkarCardState.waking => AdhkarCategoryId.misc,
      AdhkarCardState.morning => AdhkarCategoryId.morning,
      AdhkarCardState.evening => AdhkarCategoryId.evening,
      AdhkarCardState.sleep => AdhkarCategoryId.sleep,
      AdhkarCardState.afterPrayer => AdhkarCategoryId.afterPrayer,
    };
    try {
      final content = await AdhkarContent.load();
      if (!mounted) return;
      await openAdhkarCategory(
        context,
        category,
        content: content,
        progress: progress,
        // Windows are resolved at tap/completion time from the prayer clock;
        // sleep/Isha keep their anchor across midnight and after-prayer follows
        // the current prayer.
        prayerKey: slot.prayerKey,
        windowClock: adhkarWindowClockFor(widget.controller),
      );
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: AppLocalizations.of(context).errorGeneric,
        type: ToastType.error,
      );
    }
  }

  void _scheduleWeakNotice() {
    if (_weakShown || _weakTimer != null) return;
    _weakTimer = Timer(const Duration(seconds: 2), () {
      _weakTimer = null;
      if (!mounted) return;
      final groups = ref.read(myGroupsProvider);
      final connectivity = ref.read(connectivityProvider);
      if (!groups.isLoading || groups.hasValue || connectivity == false) {
        return;
      }
      _weakShown = true;
      final l10n = AppLocalizations.of(context);
      KhatwaToast.show(
        context,
        title: l10n.offlineWeakTitle,
        detail: l10n.offlineWeakBody,
        icon: LucideIcons.clock,
        type: ToastType.warning,
        blocksBack: false,
      );
    });
  }

  /// Pull-to-refresh: re-reads what the screen is made of, then stops.
  ///
  /// The list is network-first everywhere it matters, so invalidating is the
  /// whole job — the spinner stays up until the fresh answers land. A failure
  /// is left to the providers, which state themselves with «إعادة المحاولة»
  /// rather than taking the screen down.
  Future<void> _refresh() async {
    final l10n = AppLocalizations.of(context);
    ref
      ..invalidate(unreadNotificationsProvider)
      ..invalidate(myFreezeProvider);
    final groupId = ref.read(currentGroupProvider).value?.id;
    KhatwaInvalidation.afterPoints(ref.invalidate);
    try {
      await Future.wait<Object?>(<Future<Object?>>[
        ref.read(myGroupsProvider.notifier).reload(),
        ref.read(groupsTodayProvider.notifier).reload(),
        ref.read(unreadNotificationsProvider.future),
        if (groupId != null) ...<Future<Object?>>[
          ref.read(todayWirdProvider(groupId).notifier).reload(),
          ref.read(groupDayProvider(groupId).notifier).reload(),
          ref.read(weekSummaryProvider(groupId).notifier).reload(),
          ref.read(groupBidsProvider(groupId).notifier).reload(),
          ref.read(myFreezeProvider.future),
        ],
      ]);
    } on Object {
      unawaited(ref.read(connectivityProvider.notifier).probe());
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.refreshFailed,
        type: ToastType.error,
      );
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
    final connectivity = ref.watch(connectivityProvider);
    final confirmedOffline = connectivity == false;
    if (!confirmedOffline && groupsAsync.isLoading && !groupsAsync.hasValue) {
      _scheduleWeakNotice();
    } else {
      _weakTimer?.cancel();
      _weakTimer = null;
      if (groupsAsync.hasValue || confirmedOffline) _weakShown = false;
    }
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
      for (final member in members) {
        if (member.userId != account?.id) continue;
        final snapshot =
            '${current.id}:${member.personalStreak}:'
            '${member.groupStreak}:${current.name}';
        if (snapshot != _lastReminderStreak) {
          _lastReminderStreak = snapshot;
          final groupId = current.id;
          final personal = member.personalStreak;
          final groupStreak = member.groupStreak;
          final groupName = current.name;
          final day = DamascusTime.dayKey(DateTime.now());
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            unawaited(
              ref
                  .read(reminderServiceProvider)
                  .updateStreakSnapshot(
                    groupId,
                    personalStreak: personal,
                    groupStreak: groupStreak,
                    groupName: groupName,
                    day: day,
                  ),
            );
          });
        }
        break;
      }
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
    final prayerController = display == null
        ? null
        : ref.watch(prayerControllerProvider);
    final adhkarProgress = display == null
        ? null
        : ref.watch(adhkarProgressProvider);
    final adhkarStats = display == null
        ? null
        : ref.watch(myAdhkarStatsProvider).value;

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
                  // The megaphone's own badge: the board's unseen count, which
                  // the board itself answers when it opens.
                  suggestionCount:
                      ref.watch(suggestionsUnseenProvider).value ?? 0,
                  greeting: l10n.greeting,
                  userId: myAccount?.id,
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
                  savedOffline: confirmedOffline,
                  finished: display.finished,
                  undoing: _undoing,
                  finishKey: _finishKey,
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
                if (prayerController != null && adhkarProgress != null)
                  _TodayAdhkarCard(
                    controller: prayerController,
                    progress: adhkarProgress,
                    stats: adhkarStats,
                    onOpen: (state) => unawaited(
                      _openAdhkarCard(state, prayerController, adhkarProgress),
                    ),
                  ),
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
          KhatwaCelebration(
            key: const ValueKey<String>('finishFx'),
            title: _fxTitle,
            detail: _fxDetail,
            icon: _fxGold ? LucideIcons.gavel : LucideIcons.check,
            tone: _fxGold ? FxTone.gold : FxTone.success,
            // The finish card is the celebration one, exactly as it was: it
            // always played the confetti burst.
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
  final Set<String> _sending = <String>{};

  /// Returns whether the nudge was accepted, so the heart only flies on a real
  /// send. A member with a request in flight is locked immediately.
  Future<bool> _encourage(UiMember member) async {
    if (!_sending.add(member.id)) return false;
    if (mounted) setState(() {});
    try {
      final sent = await widget.onEncourage(member);
      if (sent && mounted) setState(() {});
      return sent;
    } finally {
      if (mounted) setState(() => _sending.remove(member.id));
    }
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
                              VerificationBadge(
                                userId: members[i].id,
                                size: 17,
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
                        builder: (buttonContext) {
                          final sending = _sending.contains(members[i].id);
                          return TextButton.icon(
                            key: const ValueKey<String>('encourage'),
                            onPressed: sending
                                ? null
                                : () {
                                    unawaited(
                                      KhatwaHeart.burst(
                                        buttonContext,
                                        sent: () => _encourage(members[i]),
                                      ),
                                    );
                                  },
                            icon: sending
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(LucideIcons.heart, size: 16),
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
                          );
                        },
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

/// Bid sheet: one calm state-aware sheet for never-bid, active, and completed
/// mazayada. Every mutation is guarded, shows its own spinner, and never
/// silently fails; offline changes are saved and optimistically applied.
class _BidSheet extends ConsumerStatefulWidget {
  const _BidSheet({
    required this.today,
    required this.assignmentId,
    required this.myBid,
    required this.onPlaced,
  });

  final TodayWirdView today;
  final String assignmentId;
  final MyBidView? myBid;
  final ValueChanged<int> onPlaced;

  @override
  ConsumerState<_BidSheet> createState() => _BidSheetState();
}

class _BidSheetState extends ConsumerState<_BidSheet> {
  late int _bid;
  bool _userChanged = false;
  bool _busy = false;
  String? _busyAction;
  String? _error;

  AppLocalizations get l10n => AppLocalizations.of(context);

  @override
  void initState() {
    super.initState();
    final active = widget.myBid?.activePages ?? 0;
    _bid = (active > 0 ? active : 3).clamp(1, 603);
  }

  MyBidView? _live(MyBidView? initial) {
    final rows =
        ref.watch(groupBidsProvider(widget.today.group.id)).value ?? const [];
    return uiMyBid(rows) ?? initial;
  }

  int _maxBidFor(MyBidView? live) {
    if (live != null && live.hasActive) {
      final start = live.activeStartPage ?? live.startPage;
      return (604 - start + 1).clamp(1, 603);
    }
    final next = _newStartFor(live);
    return (604 - next + 1).clamp(1, 603);
  }

  int _newStartFor(MyBidView? live) {
    final base = widget.today.toPage;
    final last = live?.endPage ?? base;
    final start = (base > last ? base : last) + 1;
    return start.clamp(1, 604);
  }

  void _setBid(int value, int maxBid, {required bool active}) {
    if (_busy) return;
    setState(() {
      _userChanged = true;
      _bid = value.clamp(1, maxBid);
      _error = null;
    });
  }

  Future<void> _refreshGroupBids() async {
    final groupId = widget.today.group.id;
    ref.invalidate(groupBidsProvider(groupId));
    try {
      await ref
          .read(groupBidsProvider(groupId).future)
          .timeout(const Duration(seconds: 4));
    } on Object {
      // The cache/overlay already paints the result; a slow network cannot
      // keep the sheet blocked.
    }
  }

  Future<void> _submit(MyBidView? live, int displayBid, int maxBid) async {
    if (_busy) return;
    final active = live?.hasActive ?? false;
    if (active && displayBid == live!.activePages) {
      setState(() => _error = l10n.bidNoChange);
      return;
    }
    final start = active
        ? (live!.activeStartPage ?? live.startPage)
        : _newStartFor(live);
    final end = (start + displayBid - 1).clamp(1, 604);
    setState(() {
      _busy = true;
      _busyAction = 'confirm';
      _error = null;
    });
    try {
      final result = await ref
          .read(offlineSyncProvider)
          .placeBid(
            assignmentId: widget.assignmentId,
            groupId: widget.today.group.id,
            extraPages: displayBid.clamp(1, maxBid),
            startPage: start,
            endPage: end,
          );
      if (!mounted) return;
      await _refreshGroupBids();
      if (!mounted) return;
      final totalPages = active
          ? (live!.counted + displayBid)
          : ((live?.pages ?? 0) + displayBid);
      if (result.queued) {
        KhatwaToast.show(context, title: l10n.bidSavedOffline);
      }
      Navigator.of(context).pop();
      widget.onPlaced(totalPages);
    } on PointsException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyAction = null;
        _error = pointsErrorMessage(l10n, error.error, widget.today.group.name);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyAction = null;
        _error = l10n.errorGeneric;
      });
    }
  }

  Future<void> _cancel(MyBidView? live) async {
    if (_busy || live == null || !live.hasActive) return;
    setState(() {
      _busy = true;
      _busyAction = 'cancel';
      _error = null;
    });
    try {
      final result = await ref
          .read(offlineSyncProvider)
          .cancelBid(
            bidId: live.activeBidId ?? live.id,
            groupId: widget.today.group.id,
            assignmentId: widget.assignmentId,
          );
      if (!mounted) return;
      await _refreshGroupBids();
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: result.queued ? l10n.bidCancelSavedOffline : l10n.bidCancelled,
      );
      Navigator.of(context).pop();
    } on PointsException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyAction = null;
        _error = pointsErrorMessage(l10n, error.error, widget.today.group.name);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyAction = null;
        _error = l10n.errorGeneric;
      });
    }
  }

  Future<void> _finish(MyBidView? live) async {
    if (_busy || live == null || !live.hasActive) return;
    setState(() {
      _busy = true;
      _busyAction = 'finish';
      _error = null;
    });
    try {
      final result = await ref
          .read(offlineSyncProvider)
          .completeMazayada(
            assignmentId: widget.assignmentId,
            groupId: widget.today.group.id,
          );
      if (!mounted) return;
      await _refreshGroupBids();
      if (!mounted) return;
      if (result.queued) {
        KhatwaToast.show(context, title: l10n.bidFinishSavedOffline);
      } else if ((result.serverValue ?? 0) > 0) {
        KhatwaToast.show(
          context,
          title: l10n.fxFinishBidTitle,
          icon: LucideIcons.gavel,
          type: ToastType.success,
        );
      }
      Navigator.of(context).pop();
    } on PointsException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyAction = null;
        _error = pointsErrorMessage(l10n, error.error, widget.today.group.name);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _busyAction = null;
        _error = l10n.errorGeneric;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final live = _live(widget.myBid);
    final active = live?.hasActive ?? false;
    final completed = live?.hasCompleted ?? false;
    final maxBid = _maxBidFor(live);
    final displayBid = active && !_userChanged
        ? live!.activePages.clamp(1, maxBid)
        : _bid.clamp(1, maxBid);
    final activeStart = active
        ? (live!.activeStartPage ?? live.startPage)
        : _newStartFor(live);
    final activeEnd = active
        ? (live!.activeEndPage ?? activeStart + live.activePages - 1)
        : activeStart + displayBid - 1;
    final newEnd = (activeStart + displayBid - 1).clamp(1, 604);
    final oldActive = live?.activePages ?? 0;
    final delta = active ? displayBid - oldActive : 0;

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
              color: t.ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            active
                ? l10n.bidActiveSummary(
                    live!.activePages,
                    activeStart,
                    activeEnd,
                  )
                : completed
                ? l10n.bidCompletedSummary(live!.counted)
                : l10n.bidSheetSub,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.75,
              color: t.muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          if (completed && !active) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: t.gold.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(LucideIcons.gavel, size: 17, color: t.gold),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      l10n.bidNewSession,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: t.soft.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              children: <Widget>[
                _BidRoundButton(
                  icon: LucideIcons.minus,
                  enabled: !_busy && displayBid > 1,
                  onPressed: () =>
                      _setBid(displayBid - 1, maxBid, active: active),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      TweenAnimationBuilder<double>(
                        key: ValueKey<int>(displayBid),
                        tween: Tween<double>(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        builder: (context, value, child) => Transform.scale(
                          scale: 0.88 + 0.12 * value,
                          child: child,
                        ),
                        child: Text(
                          '$displayBid',
                          style: TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w700,
                            color: t.ink,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                      Text(
                        l10n.extraPagesLabel,
                        style: TextStyle(
                          fontSize: 13,
                          color: t.muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ),
                ),
                _BidRoundButton(
                  icon: LucideIcons.plus,
                  enabled: !_busy && displayBid < maxBid,
                  onPressed: () =>
                      _setBid(displayBid + 1, maxBid, active: active),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.line),
            ),
            child: Column(
              children: <Widget>[
                if (active) ...<Widget>[
                  if (delta != 0) ...<Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          l10n.bidCurrent(oldActive),
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 12.5,
                            color: t.muted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(LucideIcons.arrowLeft, size: 14, color: t.muted),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            l10n.bidAfter(displayBid),
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: t.pri,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      delta > 0
                          ? l10n.bidDeltaIncrease(delta)
                          : l10n.bidDeltaDecrease(-delta),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: delta > 0 ? t.pri : t.gold,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      l10n.bidRangeFromTo(
                        activeStart,
                        (activeStart + displayBid - 1).clamp(1, 604),
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                  ] else
                    Text(
                      l10n.bidRangeFromTo(activeStart, activeEnd),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                ] else ...<Widget>[
                  Text(
                    l10n.bidRangeFromTo(activeStart, newEnd),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  RichText(
                    textAlign: TextAlign.center,
                    text: TextSpan(
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.7,
                        color: t.muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                      children: <TextSpan>[
                        TextSpan(text: '${l10n.bidSummaryStartFrom} '),
                        TextSpan(
                          text: '${(newEnd + 1).clamp(1, 604)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: t.gold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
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
                color: t.danger,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          if (active) ...<Widget>[
            const SizedBox(height: 10),
            KhatwaButton(
              key: const ValueKey('bid-read-now'),
              label: l10n.readNow,
              icon: LucideIcons.bookOpen,
              kind: KhatwaButtonKind.soft,
              expand: true,
              height: 44,
              onPressed: _busy
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      unawaited(
                        openMushafReader(context, initialPage: activeStart),
                      );
                    },
            ),
            if (widget.today.finished) ...<Widget>[
              const SizedBox(height: 8),
              KhatwaGoldButton(
                key: const ValueKey('bid-finish'),
                label: l10n.finishBidNow,
                busy: _busy && _busyAction == 'finish',
                busyLabel: l10n.bidFinishing,
                height: 46,
                onPressed: _busy ? null : () => unawaited(_finish(live)),
              ),
            ],
            const SizedBox(height: 6),
            KhatwaButton(
              key: const ValueKey('bid-cancel'),
              label: l10n.bidCancel,
              kind: KhatwaButtonKind.ghost,
              expand: true,
              height: 44,
              busy: _busy && _busyAction == 'cancel',
              busyLabel: l10n.bidCancelling,
              onPressed: _busy ? null : () => unawaited(_cancel(live)),
            ),
          ],
          const SizedBox(height: 10),
          KhatwaGoldButton(
            key: const ValueKey('bid-confirm'),
            height: 54,
            label: active
                ? displayBid == oldActive
                      ? l10n.bidNoChange
                      : displayBid > oldActive
                      ? l10n.bidIncreaseTo(displayBid)
                      : l10n.bidDecreaseTo(displayBid)
                : l10n.bidConfirmLabel(displayBid),
            busy: _busy && _busyAction == 'confirm',
            busyLabel: l10n.bidPlacingBusy,
            onPressed: _busy || (active && displayBid == oldActive)
                ? null
                : () => unawaited(_submit(live, displayBid, maxBid)),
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
  required MyBidView? myBid,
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

/// Bid stepper round button: 54px circle, card bg + line border,
/// pri icon 24.
class _BidRoundButton extends StatelessWidget {
  const _BidRoundButton({
    required this.icon,
    required this.onPressed,
    this.enabled = true,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Opacity(
      opacity: enabled && onPressed != null ? 1 : 0.38,
      child: Material(
        color: cardColor,
        shape: CircleBorder(side: BorderSide(color: line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 54,
            height: 54,
            child: Icon(icon, size: 24, color: pri),
          ),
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
    required this.savedOffline,
    required this.finished,
    required this.undoing,
    required this.finishKey,
    required this.onFinish,
    required this.onUndo,
    required this.onReadNow,
    required this.onBid,
    required this.onFinishBid,
    required this.finishingBid,
  });

  final TodayWirdView today;

  /// Confirmed offline: show the single centred saved-data marker.
  final bool savedOffline;
  final bool finished;

  /// The done box is playing its undo-out animation.
  final bool undoing;

  /// Bumped on every undo so the finish button springs back in.
  final int finishKey;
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
          padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // Decorative arc, sized for the shorter card after the group
              // selector pill was removed.
              const HeroArc(
                diameter: 160,
                top: -40,
                left: -40,
                strokeWidth: 22,
                padTop: 12,
                padLeft: 15,
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (savedOffline) ...<Widget>[
                    const OfflineSavedLabel(),
                    const SizedBox(height: 4),
                  ],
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
                  const SizedBox(height: 4),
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
                  RichText(
                    text: TextSpan(
                      style: _white15.copyWith(
                        color: Colors.white.withValues(alpha: 0.85),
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
      ],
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
                  top: Icon(
                    today.personalStreakFrozen
                        ? LucideIcons.snowflake
                        : LucideIcons.flame,
                    size: 24,
                    color: today.personalStreakFrozen
                        ? KhatwaColors.freezeBlue
                        : KhatwaColors.gold,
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

/// The emerald Adhkar card on Today, following the prayer clock and saved
/// per-day progress. It rebuilds only when the category, day or progress
/// changes, and refreshes the prayer clock on resume.
class _TodayAdhkarCard extends StatefulWidget {
  const _TodayAdhkarCard({
    required this.controller,
    required this.progress,
    required this.onOpen,
    this.stats,
  });

  final PrayerController controller;
  final AdhkarProgressService progress;
  final AdhkarStats? stats;
  final ValueChanged<AdhkarCardSlot> onOpen;

  @override
  State<_TodayAdhkarCard> createState() => _TodayAdhkarCardState();
}

class _TodayAdhkarCardState extends State<_TodayAdhkarCard>
    with WidgetsBindingObserver {
  String? _signature;
  String? _lastKey;
  bool? _lastDone;
  String? _celebratingKey;
  Timer? _celebrateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onChanged);
    widget.progress.addListener(_onChanged);
    _signature = _readSignature();
    final slot = _slotFor(widget.controller.now);
    _lastKey = slot.progressKey;
    _lastDone = _done(slot.progressKey, widget.controller.now);
  }

  @override
  void didUpdateWidget(covariant _TodayAdhkarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
    if (oldWidget.progress != widget.progress) {
      oldWidget.progress.removeListener(_onChanged);
      widget.progress.addListener(_onChanged);
    }
    if (oldWidget.stats != widget.stats) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onChanged();
      });
    }
  }

  @override
  void dispose() {
    _celebrateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onChanged);
    widget.progress.removeListener(_onChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.resumeTicker();
      if (mounted) setState(() {});
      unawaited(_refreshPrayerTimes());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      widget.controller.pauseTicker();
    }
  }

  Future<void> _refreshPrayerTimes() async {
    try {
      await widget.controller.ready;
      if (!mounted) return;
      await widget.controller.onAppOpen();
    } on Object {
      // The default or last-known prayer times keep the card working.
    }
    if (mounted) setState(() {});
  }

  bool _serverCompleted(String key) {
    final stats = widget.stats;
    if (stats == null) return false;
    return switch (key) {
      'waking' => stats.wakingToday,
      'morning' => stats.morningToday,
      'evening' => stats.eveningToday,
      'sleep' => stats.sleepToday,
      'after_prayer:fajr' => stats.afterPrayerFajrToday,
      'after_prayer:dhuhr' => stats.afterPrayerDhuhrToday,
      'after_prayer:asr' => stats.afterPrayerAsrToday,
      'after_prayer:maghrib' => stats.afterPrayerMaghribToday,
      'after_prayer:isha' => stats.afterPrayerIshaToday,
      _ => false,
    };
  }

  AdhkarWindow? _window(String key, DateTime wallNow) =>
      activeAdhkarWindowForProgressKey(
        progressKey: key,
        at: wallNow,
        timesFor: adhkarWindowClockFor(widget.controller).timesFor,
      );

  bool _localDone(String key, DateTime wallNow) {
    final window = _window(key, wallNow);
    if (window == null) return false;
    return widget.progress.progressForWindow(window).isCompleted;
  }

  bool _done(String key, DateTime wallNow) =>
      _localDone(key, wallNow) || _serverCompleted(key);

  AdhkarCardSlot _slotFor(DateTime now) {
    final today = widget.controller.today;
    return adhkarCardSlotFor(
      now: now,
      fajr: today[Prayer.fajr],
      sunrise: today[Prayer.sunrise],
      dhuhr: today[Prayer.dhuhr],
      asr: today[Prayer.asr],
      maghrib: today[Prayer.maghrib],
      isha: today[Prayer.isha],
      isCompleted: (key) => _done(key, now),
    );
  }

  AdhkarCardSlot _slotForKey(String key) {
    if (key.startsWith('after_prayer:')) {
      return AdhkarCardSlot(
        state: AdhkarCardState.afterPrayer,
        progressKey: key,
        prayerKey: key.substring('after_prayer:'.length),
      );
    }
    final state = switch (key) {
      'waking' => AdhkarCardState.waking,
      'evening' => AdhkarCardState.evening,
      'sleep' => AdhkarCardState.sleep,
      _ => AdhkarCardState.morning,
    };
    return AdhkarCardSlot(state: state, progressKey: key);
  }

  int _canonicalTotal(AdhkarCardState state) => switch (state) {
    AdhkarCardState.waking => 3,
    AdhkarCardState.morning => 29,
    AdhkarCardState.evening => 30,
    AdhkarCardState.sleep => 15,
    AdhkarCardState.afterPrayer => 13,
  };

  String _readSignature() {
    final nowWall = widget.controller.now;
    var slot = _slotFor(nowWall);
    if (_celebratingKey != null) slot = _slotForKey(_celebratingKey!);
    final window = _window(slot.progressKey, nowWall);
    final progress = window == null
        ? AdhkarCategoryProgress.empty
        : widget.progress.progressForWindow(window);
    final serverDone = _serverCompleted(slot.progressKey);
    return '${slot.progressKey}|${window?.windowKey ?? ''}|'
        '${progress.completedCount}|${progress.totalCount}|'
        '${progress.isCompleted}|$serverDone|${_celebratingKey ?? ''}';
  }

  void _onChanged() {
    if (!mounted) return;
    final slot = _slotFor(widget.controller.now);
    final done = _done(slot.progressKey, widget.controller.now);
    if (_celebratingKey == null &&
        _lastKey == slot.progressKey &&
        _lastDone == false &&
        done) {
      _celebratingKey = slot.progressKey;
      _celebrateTimer?.cancel();
      _celebrateTimer = Timer(const Duration(milliseconds: 2200), () {
        if (!mounted) return;
        final next = _slotFor(widget.controller.now);
        setState(() {
          _celebratingKey = null;
          _lastKey = next.progressKey;
          _lastDone = _done(next.progressKey, widget.controller.now);
          _signature = _readSignature();
        });
      });
    }
    _lastKey = slot.progressKey;
    _lastDone = done;
    final nextSignature = _readSignature();
    if (nextSignature == _signature) return;
    setState(() => _signature = nextSignature);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final nowWall = c.now;
    var slot = _slotFor(nowWall);
    if (_celebratingKey != null) slot = _slotForKey(_celebratingKey!);
    final window = _window(slot.progressKey, nowWall);
    final progress = window == null
        ? AdhkarCategoryProgress.empty
        : widget.progress.progressForWindow(window);
    final serverDone = _serverCompleted(slot.progressKey);
    final total = progress.totalCount > 0
        ? progress.totalCount
        : _canonicalTotal(slot.state);
    final done = serverDone && !progress.isCompleted
        ? total
        : progress.completedCount;
    _signature = _readSignature();
    return AdhkarTodayCard(
      state: slot.state,
      now: nowWall,
      fajr: c.today[Prayer.fajr],
      asr: c.today[Prayer.asr],
      completedCount: done,
      totalCount: total,
      isCompleted: progress.isCompleted || serverDone,
      afterPrayerName: slot.prayerKey == null
          ? null
          : kAdhkarPrayerNames[slot.prayerKey],
      onTap: (_) => widget.onOpen(slot),
    );
  }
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
  const _GroupRow({required this.group, required this.onTap});

  final UiGroup group;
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
        KhatwaCelebration.show(
          context,
          confetti: false,
          title: l10n.joinedGroup,
          detail: l10n.logJoinedByCodeDetail(result.name ?? code, code),
        );
      }
      Navigator.of(context).pop();
    } on GroupException catch (error) {
      if (!mounted) return;
      if (error.error == GroupError.aheadOfGroup) {
        setState(() => _busy = false);
        await showAheadBlockedDialog(
          context,
          userPage: error.userPage ?? 0,
          groupPage: error.groupPage ?? 0,
        );
        return;
      }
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
/// and the emerald Adhkar card's 26 radius and compact height.
///
/// The stats row and the Adhkar card are drawn at their exact heights; the
/// wird card is content-driven, so its block keeps the card's radius and the
/// 150 ms fade covers the few pixels the content itself decides.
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
        KhatwaSkeleton(width: width, height: 286, radius: 24),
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
        KhatwaSkeleton(width: width, height: 92, radius: 26),
      ],
    );
  }
}
