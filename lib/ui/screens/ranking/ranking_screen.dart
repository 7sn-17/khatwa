import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/errors/report_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/data/models/ranking_board.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/ranking_provider.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/screens/member/member_profile_screen.dart';
import 'package:khatwa/ui/widgets/design/fit_name.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/horizontal_swipe_guard.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/ranking_help_dialog.dart';
import 'package:khatwa/ui/widgets/report_form_sheet.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

extension on RankingClassification {
  IconData get icon => switch (this) {
    RankingClassification.pages => LucideIcons.fileText,
    RankingClassification.points => LucideIcons.star,
    RankingClassification.khatmahs => LucideIcons.bookOpenCheck,
    RankingClassification.streak => LucideIcons.flame,
    RankingClassification.invitations => LucideIcons.userPlus,
  };

  String unitLabel(AppLocalizations l10n) => switch (this) {
    RankingClassification.pages => l10n.rankUnitPages,
    RankingClassification.points => l10n.rankUnitPoints,
    RankingClassification.khatmahs => l10n.rankUnitKhatmahs,
    RankingClassification.streak => l10n.rankUnitStreak,
    RankingClassification.invitations => l10n.rankUnitInvitations,
  };

  String emptyDetail(AppLocalizations l10n) => switch (this) {
    RankingClassification.pages => l10n.rankEmptyPages,
    RankingClassification.points => l10n.rankEmptyPoints,
    RankingClassification.khatmahs => l10n.rankEmptyKhatmahs,
    RankingClassification.streak => l10n.rankEmptyStreak,
    RankingClassification.invitations => l10n.rankEmptyInvitations,
  };
}

/// The new ranking tab: one app-wide board, five classifications, fixed
/// seasons, a podium, movement arrows and the in-flow «ترتيبك» card at the end.
class RankingScreen extends ConsumerStatefulWidget {
  const RankingScreen({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  ConsumerState<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends ConsumerState<RankingScreen> {
  RankingClassification _classification = RankingClassification.points;
  RankingPeriod _period = RankingPeriod.weekly;
  Timer? _ticker;
  Duration _serverOffset = Duration.zero;
  DateTime _serverNow = DateTime.now();
  String _clockKey = '';

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  RankingPeriod get _effectivePeriod =>
      _classification == RankingClassification.streak
      ? RankingPeriod.allTime
      : _period;

  Future<void> _refresh() async {
    final key = (classification: _classification, period: _effectivePeriod);
    ref.invalidate(rankingBoardProvider(key));
    try {
      await ref.read(rankingBoardProvider(key).future);
    } on Object {
      // The screen's own error state reports the failure.
    }
  }

  void _syncClock(RankingClock clock) {
    final key =
        '${clock.seasonStart?.toIso8601String()}|'
        '${clock.seasonEndAt?.toIso8601String()}|${clock.daysLeft}';
    if (key == _clockKey) return;
    _clockKey = key;
    _serverOffset = clock.serverNow.difference(DateTime.now());
    _serverNow = DateTime.now().add(_serverOffset);
    _ticker?.cancel();
    if (clock.daysLeft <= 0 && clock.seasonEndAt != null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _serverNow = DateTime.now().add(_serverOffset));
      });
    }
  }

  String _periodLabel(AppLocalizations l10n, RankingPeriod period) =>
      switch (period) {
        RankingPeriod.weekly => l10n.rankWeekly,
        RankingPeriod.monthly => l10n.rankMonthly,
        RankingPeriod.allTime => l10n.rankAllTime,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final period = _effectivePeriod;
    final key = (classification: _classification, period: period);
    final async = ref.watch(rankingBoardProvider(key));
    final snapshot = async.value;
    if (snapshot?.clock != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyClock(snapshot!.clock!);
      });
    }
    final profile = ref.watch(profileControllerProvider).value;
    final account = ref.watch(accountUserProvider);
    final myName = (profile?.displayName.isNotEmpty ?? false)
        ? profile!.displayName
        : (account?.name ?? '');
    final myAvatar = profile?.avatarUrl ?? account?.avatarUrl;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 122),
            children: [
              _Header(onHelp: () => unawaited(showRankingHelpDialog(context))),
              const SizedBox(height: 10),
              _ClassificationChips(
                selected: _classification,
                onChanged: (value) => setState(() {
                  _classification = value;
                  _clockKey = '';
                  _ticker?.cancel();
                }),
              ),
              if (_classification != RankingClassification.streak) ...[
                const SizedBox(height: 10),
                _SlidingPeriodSwitch(
                  period: _period,
                  onChanged: (value) => setState(() {
                    _period = value;
                    _clockKey = '';
                    _ticker?.cancel();
                  }),
                ),
              ],
              const SizedBox(height: 14),
              if (async.isLoading && !async.hasValue)
                const _RankingSkeleton()
              else if (async.hasError && !async.hasValue)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: KhatwaEmptyState(
                    icon: LucideIcons.trophy,
                    title: l10n.errorGeneric,
                    detail: l10n.rankReadFailed,
                    actionLabel: l10n.retry,
                    onAction: () => ref.invalidate(rankingBoardProvider(key)),
                  ),
                )
              else if (snapshot == null || snapshot.rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: KhatwaEmptyState(
                    icon: _classification.icon,
                    title: l10n.ranking,
                    detail: _classification.emptyDetail(l10n),
                  ),
                )
              else
                _Board(
                  snapshot: snapshot,
                  classification: _classification,
                  period: period,
                  serverNow: _serverNow,
                  onEntryTap: _openRow,
                ),
              if (!async.isLoading &&
                  !(async.hasError && !async.hasValue) &&
                  snapshot != null &&
                  snapshot.rows.isNotEmpty) ...[
                const SizedBox(height: 14),
                _MyRankCard(
                  name: myName,
                  avatarUrl: myAvatar,
                  userId: account?.id ?? '',
                  rank: snapshot.position?.place ?? 1,
                  total: (() {
                    final p = snapshot.position?.participants ?? 0;
                    final place = snapshot.position?.place ?? 1;
                    return place > p ? place : p;
                  })(),
                  scopeLabel: l10n.generalRanking,
                  periodLabel: _periodLabel(l10n, period),
                  value: snapshot.position?.value ?? 0,
                  valueIcon: _classification.icon,
                  onTap: () => _openMyProfile(
                    name: myName,
                    avatarUrl: myAvatar,
                    userId: account?.id ?? '',
                    place: snapshot.position?.place ?? 1,
                    value: snapshot.position?.value ?? 0,
                  ),
                ),
              ],
              // The static board only needs the refresh indicator to have a
              // scrollable child; the active state is reported above.
              if (async.isLoading && async.hasValue)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: t.pri,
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

  void _applyClock(RankingClock clock) {
    _syncClock(clock);
  }

  void _openRow(RankingBoardRow row) => _openProfile(
    userId: row.userId,
    name: row.displayName,
    avatarUrl: row.avatarUrl,
    place: row.place,
    value: row.value,
    isPoints: _classification == RankingClassification.points,
  );

  void _openMyProfile({
    required String name,
    required String? avatarUrl,
    required String userId,
    required int place,
    required int value,
  }) {
    if (userId.isEmpty) return;
    _openProfile(
      userId: userId,
      name: name,
      avatarUrl: avatarUrl,
      place: place,
      value: value,
      isPoints: _classification == RankingClassification.points,
    );
  }

  void _openProfile({
    required String userId,
    required String name,
    required String? avatarUrl,
    required int place,
    required int value,
    required bool isPoints,
  }) {
    final isMe = ref.read(accountUserProvider)?.id == userId;
    unawaited(
      openMemberProfile(
        context,
        userId: userId,
        extras: MemberProfileExtras(
          place: place,
          boardPoints: isPoints ? value : null,
        ),
        onReportAnywhere: (!isMe && userId.isNotEmpty)
            ? () => _reportAnywhere(
                userId: userId,
                name: name,
                avatarUrl: avatarUrl,
              )
            : null,
      ),
    );
  }

  Future<void> _reportAnywhere({
    required String userId,
    required String name,
    String? avatarUrl,
  }) => showReportFormSheet(
    context,
    userId: userId,
    memberName: name,
    avatarUrl: avatarUrl,
    onSubmit: (category, reason, details) async {
      final l10n = AppLocalizations.of(context);
      try {
        await ref
            .read(reportsRepositoryProvider)
            .reportUser(
              userId: userId,
              category: category,
              reason: reason,
              details: details.trim().isEmpty ? null : details.trim(),
            );
        return true;
      } on ReportException catch (error) {
        if (!mounted) return false;
        KhatwaToast.show(
          context,
          title: switch (error.error) {
            ReportError.limit => l10n.reportLimitMessage,
            ReportError.suspended => l10n.accountSuspended,
            ReportError.targetMissing => l10n.errorGeneric,
            ReportError.notSignedIn => l10n.errorGeneric,
            ReportError.unknown => l10n.errorGeneric,
          },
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
    },
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.onHelp});

  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.ranking,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: t.ink,
              fontFamily: AppTheme.fontFamily,
              height: 1.2,
            ),
          ),
        ),
        Semantics(
          button: true,
          label: l10n.rankingHelpTitle,
          child: Material(
            color: t.card,
            shape: CircleBorder(side: BorderSide(color: t.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onHelp,
              child: SizedBox(
                width: 42,
                height: 42,
                child: Icon(LucideIcons.circleHelp, size: 19, color: t.ink),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ClassificationChips extends StatelessWidget {
  const _ClassificationChips({required this.selected, required this.onChanged});

  final RankingClassification selected;
  final ValueChanged<RankingClassification> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final chips = <(RankingClassification, String, IconData)>[
      (RankingClassification.points, l10n.rankPoints, LucideIcons.star),
      (RankingClassification.pages, l10n.rankPages, LucideIcons.fileText),
      (
        RankingClassification.khatmahs,
        l10n.rankKhatmahs,
        LucideIcons.bookOpenCheck,
      ),
      (RankingClassification.streak, l10n.streak, LucideIcons.flame),
      (
        RankingClassification.invitations,
        l10n.globalSortInvitations,
        LucideIcons.userPlus,
      ),
    ];
    return KhatwaHorizontalSwipeGuard(
      // A few pixels of extra hit area above and below the chips; a drag
      // starting here belongs to the chips row, never to the tab pager.
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // Always claim horizontal drags even when the chips happen to fit,
        // so the surrounding tab pager can never take the gesture.
        physics: const AlwaysScrollableScrollPhysics(),
        child: Row(
          children: [
            for (final chip in chips) ...[
              Semantics(
                button: true,
                selected: chip.$1 == selected,
                child: GestureDetector(
                  onTap: () => onChanged(chip.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: chip.$1 == selected ? t.pri : t.card,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: chip.$1 == selected ? t.pri : t.line,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          chip.$3,
                          size: 15,
                          color: chip.$1 == selected ? Colors.white : t.muted,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          chip.$2,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: chip.$1 == selected
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: chip.$1 == selected ? Colors.white : t.muted,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 7),
            ],
          ],
        ),
      ),
    );
  }
}

/// Sliding period pill, ~380ms, RTL index 0 on the right.
class _SlidingPeriodSwitch extends StatelessWidget {
  const _SlidingPeriodSwitch({required this.period, required this.onChanged});

  final RankingPeriod period;
  final ValueChanged<RankingPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final labels = [l10n.rankWeekly, l10n.rankMonthly, l10n.rankAllTime];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(30),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segment = constraints.maxWidth / 3;
          final right = segment * period.index;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedPositioned(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 380),
                curve: const Cubic(0.3, 0.9, 0.3, 1),
                right: right,
                width: segment,
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(30),
                    // A flat selected pill: the old blur spilled past the
                    // track padding and got clipped on the edge segment.
                    border: Border.all(color: t.line.withValues(alpha: 0.55)),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (i, label) in labels.indexed)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == period.index,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(RankingPeriod.values[i]),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 8,
                            ),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: i == period.index
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: i == period.index ? t.pri : t.ink,
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({
    required this.snapshot,
    required this.classification,
    required this.period,
    required this.serverNow,
    required this.onEntryTap,
  });

  final RankingBoardSnapshot snapshot;
  final RankingClassification classification;
  final RankingPeriod period;
  final DateTime serverNow;
  final ValueChanged<RankingBoardRow> onEntryTap;

  String _topLine(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (classification == RankingClassification.streak) {
      return l10n.rankStreakScope;
    }
    if (period == RankingPeriod.allTime) return l10n.rankAllTimeScope;
    final clock = snapshot.clock;
    if (clock == null) return '';
    if (clock.daysLeft <= 0 && clock.seasonEndAt != null) {
      final left = clock.seasonEndAt!.difference(serverNow);
      final safe = left.isNegative ? Duration.zero : left;
      return '${l10n.rankLastDay} ${DamascusTime.clock(safe)}';
    }
    return period == RankingPeriod.weekly
        ? l10n.rankCountdownWeek(clock.daysLeft)
        : l10n.rankCountdownMonth(clock.daysLeft);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rows = snapshot.rows;
    final podium = <int, List<RankingBoardRow>>{
      1: <RankingBoardRow>[],
      2: <RankingBoardRow>[],
      3: <RankingBoardRow>[],
    };
    final rest = <RankingBoardRow>[];
    for (final row in rows) {
      if (row.place >= 1 && row.place <= 3) {
        podium[row.place]!.add(row);
      } else if (row.place > 3) {
        rest.add(row);
      }
    }
    final hasPodium = podium.values.any((entries) => entries.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasPodium)
          _Podium(
            first: podium[1]!,
            second: podium[2]!,
            third: podium[3]!,
            topLine: _topLine(context),
            valueIcon: classification.icon,
            unitLabel: classification.unitLabel(l10n),
            onTap: onEntryTap,
          ),
        if (rest.isNotEmpty) ...[
          if (hasPodium) const SizedBox(height: 10),
          _RowsCard(
            rows: rest,
            valueIcon: classification.icon,
            onTap: onEntryTap,
          ),
        ],
      ],
    );
  }
}

class _Podium extends StatefulWidget {
  const _Podium({
    required this.first,
    required this.second,
    required this.third,
    required this.topLine,
    required this.valueIcon,
    required this.unitLabel,
    required this.onTap,
  });

  final List<RankingBoardRow> first;
  final List<RankingBoardRow> second;
  final List<RankingBoardRow> third;
  final String topLine;
  final IconData valueIcon;
  final String unitLabel;
  final ValueChanged<RankingBoardRow> onTap;

  @override
  State<_Podium> createState() => _PodiumState();
}

class _PodiumState extends State<_Podium> with TickerProviderStateMixin {
  late final AnimationController _entrance;
  late final AnimationController _twinkle;
  late final List<Animation<double>> _rises;
  var _started = false;
  var _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    // A slow, continuous ambient twinkle; only the few star glyphs repaint,
    // and only their painted opacity/offset change.
    _twinkle = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    _rises = [
      for (var order = 0; order < 3; order++)
        CurvedAnimation(
          parent: _entrance,
          curve: Interval(
            0.12 * order,
            (0.70 + 0.12 * order).clamp(0.0, 1.0),
            curve: Curves.easeOutCubic,
          ),
        ),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!_started) {
      _started = true;
      if (_reduceMotion) {
        _entrance.value = 1;
      } else {
        _entrance.forward();
      }
    }
    if (_reduceMotion) {
      _twinkle
        ..stop()
        ..value = 0;
    } else if (!_twinkle.isAnimating) {
      _twinkle.repeat();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    _twinkle.dispose();
    super.dispose();
  }

  Widget _slot({
    required int order,
    required double height,
    required bool first,
    required List<RankingBoardRow> entries,
  }) {
    final flex = first ? 115 : 100;
    if (entries.isEmpty) {
      return Expanded(
        flex: flex,
        child: SizedBox(height: height),
      );
    }
    final rise = _rises[order];
    return Expanded(
      flex: flex,
      child: FadeTransition(
        opacity: rise,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.20),
            end: Offset.zero,
          ).animate(rise),
          child: _Pod(
            entries: entries,
            height: height,
            valueIcon: widget.valueIcon,
            unitLabel: widget.unitLabel,
            first: first,
            onTap: widget.onTap,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.fromLTRB(10, 16, 10, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF146353), Color(0xFF0C463B), Color(0xFF08332B)],
          stops: [0, 0.6, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: KhatwaColors.hero.withValues(alpha: 0.5),
            blurRadius: 30,
            offset: const Offset(0, 14),
            spreadRadius: -12,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PodiumStarsPainter(
                animation: _twinkle,
                reduceMotion: _reduceMotion,
              ),
            ),
          ),
          Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    LucideIcons.hourglass,
                    size: 14,
                    color: Color(0xFFCFE6DA),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      widget.topLine,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFFCFE6DA),
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _slot(
                    order: 1,
                    entries: widget.second,
                    height: 96,
                    first: false,
                  ),
                  const SizedBox(width: 6),
                  _slot(
                    order: 0,
                    entries: widget.first,
                    height: 118,
                    first: true,
                  ),
                  const SizedBox(width: 6),
                  _slot(
                    order: 2,
                    entries: widget.third,
                    height: 84,
                    first: false,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pod extends StatelessWidget {
  const _Pod({
    required this.entries,
    required this.height,
    required this.valueIcon,
    required this.unitLabel,
    required this.onTap,
    this.first = false,
  });

  final List<RankingBoardRow> entries;
  final double height;
  final IconData valueIcon;
  final String unitLabel;
  final ValueChanged<RankingBoardRow> onTap;
  final bool first;

  static const _metals = {
    1: [Color(0xFFFFD878), Color(0xFFA86F17)],
    2: [Color(0xFFD5E2EA), Color(0xFF66788A)],
    3: [Color(0xFFEEAC7C), Color(0xFF8A4B24)],
  };

  RankingBoardRow get entry => entries.first;

  bool get _tied => entries.length > 1;

  bool get _opensSheet => entries.length >= 3;

  Future<void> _openSheet(BuildContext context) async {
    final picked = await showTiedPodiumSheet(
      context,
      entries: entries,
      place: entry.place,
      valueIcon: valueIcon,
      unitLabel: unitLabel,
    );
    if (picked != null) onTap(picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final metal = _metals[entry.place] ?? _metals[3]!;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (first)
          const Icon(LucideIcons.crown, size: 30, color: Color(0xFFFFD878)),
        _avatars(metal),
        const SizedBox(height: 10),
        _names(context),
        if (entries.any((e) => e.isMe))
          Container(
            margin: const EdgeInsets.only(top: 3),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xFFC08A2E),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              l10n.rankingYouBadge,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        const SizedBox(height: 8),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tied
              ? (_opensSheet ? () => _openSheet(context) : () => onTap(entry))
              : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.18),
                    Colors.white.withValues(alpha: 0.02),
                  ],
                ),
                border: Border(top: BorderSide(color: metal[0], width: 3)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${entry.value}',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        color: metal[0],
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          unitLabel,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD8EBE3),
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          valueIcon,
                          size: 11,
                          color: const Color(0xFFD8EBE3),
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
    );
    if (!_tied) {
      return Semantics(
        button: true,
        label: entry.displayName,
        child: GestureDetector(onTap: () => onTap(entry), child: content),
      );
    }
    if (_opensSheet) {
      return Semantics(
        button: true,
        label: l10n.rankTiedTitle(entry.place),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openSheet(context),
          child: content,
        ),
      );
    }
    return content;
  }

  Widget _avatars(List<Color> metal) {
    final visible = entries.length <= 3 ? entries : entries.take(2).toList();
    final bubbleCount = entries.length > 3 ? entries.length - 2 : 0;
    final slotCount = visible.length + (bubbleCount > 0 ? 1 : 0);
    final avatarSize = !_tied
        ? (first ? 74.0 : 54.0)
        : slotCount >= 3
        ? (first ? 50.0 : 40.0)
        : (first ? 62.0 : 46.0);
    final outer = avatarSize + 10;
    final step = avatarSize * 0.5;
    final totalWidth = outer + (slotCount - 1) * step;
    final circles = <Widget>[];
    for (var i = 0; i < visible.length; i++) {
      final item = visible[i];
      final color = GroupLook.colorsFor(null, item.userId).$1;
      Widget circle = Container(
        width: outer,
        height: outer,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: metal),
        ),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: KhatwaColors.hero, width: 2),
          ),
          child: KhatwaAvatar(
            name: item.displayName,
            backgroundColor: color,
            imageUrl: item.avatarUrl,
            size: avatarSize,
          ),
        ),
      );
      if (!_opensSheet) {
        circle = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(item),
          child: circle,
        );
      }
      circles.add(Positioned(left: i * step, top: 0, child: circle));
    }
    if (bubbleCount > 0) {
      circles.add(
        Positioned(
          left: visible.length * step,
          top: 0,
          child: Container(
            width: outer,
            height: outer,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: metal),
            ),
            child: Container(
              width: avatarSize,
              height: avatarSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: KhatwaColors.hero,
                border: Border.all(color: metal[0], width: 1.5),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '+$bubbleCount',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: totalWidth,
      height: outer + 10,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final circle in circles) circle,
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: metal),
                ),
                child: Text(
                  '${entry.place}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1D1503),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _names(BuildContext context) {
    final style = TextStyle(
      fontSize: _tied ? 14.5 : 16,
      fontWeight: FontWeight.w700,
      color: Colors.white,
      fontFamily: AppTheme.fontFamily,
      height: 1.25,
    );
    if (!_tied) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(child: KhatwaFitName(entry.displayName, style: style)),
          VerificationBadge(userId: entry.userId, size: 16),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        var total = 0.0;
        for (final item in entries) {
          final painter = TextPainter(
            text: TextSpan(text: item.displayName, style: style),
            textDirection: TextDirection.rtl,
            maxLines: 1,
            textScaler: scaler,
          )..layout();
          total += painter.width + 24;
        }
        total += (entries.length - 1) * 4;
        final fitsOneLine = total <= constraints.maxWidth;
        Widget itemWidget(RankingBoardRow item, {required bool flexible}) {
          final name = flexible
              ? Flexible(
                  child: KhatwaFitName(
                    item.displayName,
                    textAlign: TextAlign.center,
                    minEffectiveFontSize: 10,
                    style: style,
                  ),
                )
              : Text(item.displayName, maxLines: 1, style: style);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _opensSheet ? () => _openSheet(context) : () => onTap(item),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                name,
                VerificationBadge(userId: item.userId, size: 16),
              ],
            ),
          );
        }

        if (fitsOneLine) {
          return Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 2,
            children: <Widget>[
              for (final item in entries) itemWidget(item, flexible: false),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final item in entries)
              SizedBox(
                width: double.infinity,
                child: itemWidget(item, flexible: true),
              ),
          ],
        );
      },
    );
  }
}

Future<RankingBoardRow?> showTiedPodiumSheet(
  BuildContext context, {
  required List<RankingBoardRow> entries,
  required int place,
  required IconData valueIcon,
  required String unitLabel,
}) {
  return showKhatwaModalBottomSheet<RankingBoardRow>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final t = KhatwaTokens.of(sheetContext);
      final l10n = AppLocalizations.of(sheetContext);
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: t.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: t.muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.rankTiedTitle(place),
                    textAlign: TextAlign.center,
                    style: KhatwaText.dialogTitle(t.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.rankTiedHint,
                    textAlign: TextAlign.center,
                    style: KhatwaText.body(t.muted),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: <Widget>[
                          for (final item in entries)
                            _TiedPodiumRow(
                              key: ValueKey<String>('tied_${item.userId}'),
                              entry: item,
                              valueIcon: valueIcon,
                              onTap: () => Navigator.of(sheetContext).pop(item),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _TiedPodiumRow extends StatelessWidget {
  const _TiedPodiumRow({
    required this.entry,
    required this.valueIcon,
    required this.onTap,
    super.key,
  });

  final RankingBoardRow entry;
  final IconData valueIcon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final color = GroupLook.colorsFor(null, entry.userId).$1;
    return Semantics(
      button: true,
      label: entry.displayName,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 26,
                child: Text(
                  '${entry.place}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              KhatwaAvatar(
                name: entry.displayName,
                backgroundColor: color,
                imageUrl: entry.avatarUrl,
                size: 44,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: KhatwaFitName(
                        entry.displayName,
                        textAlign: TextAlign.start,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                          fontFamily: AppTheme.fontFamily,
                          height: 1.25,
                        ),
                      ),
                    ),
                    VerificationBadge(userId: entry.userId, size: 17),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _MetricValue(
                value: entry.value,
                icon: valueIcon,
                iconColor: t.gold,
                valueColor: t.pri,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StarSpec {
  const _StarSpec(this.x, this.y, this.size, this.delay, this.alpha);

  final double x;
  final double y;
  final double size;
  final double delay;
  final double alpha;
}

class _PodiumStarsPainter extends CustomPainter {
  _PodiumStarsPainter({required this.animation, required this.reduceMotion})
    : super(repaint: animation);

  final Animation<double> animation;
  final bool reduceMotion;

  // A handful of small, quiet stars: enough to decorate the green field
  // without competing with the names and numbers in front of them.
  static const _stars = <_StarSpec>[
    _StarSpec(0.10, 0.18, 4.2, 0.04, 0.34),
    _StarSpec(0.27, 0.43, 2.8, 0.31, 0.26),
    _StarSpec(0.45, 0.14, 3.4, 0.55, 0.30),
    _StarSpec(0.66, 0.26, 3, 0.18, 0.28),
    _StarSpec(0.86, 0.14, 4, 0.72, 0.32),
    _StarSpec(0.92, 0.50, 2.7, 0.44, 0.24),
    _StarSpec(0.16, 0.66, 2.6, 0.82, 0.22),
  ];

  void _drawStar(
    Canvas canvas, {
    required double x,
    required double y,
    required double radius,
    required double alpha,
  }) {
    final inner = radius * 0.28;
    final path = Path()
      ..moveTo(x, y - radius)
      ..lineTo(x + inner, y - inner)
      ..lineTo(x + radius, y)
      ..lineTo(x + inner, y + inner)
      ..lineTo(x, y + radius)
      ..lineTo(x - inner, y + inner)
      ..lineTo(x - radius, y)
      ..lineTo(x - inner, y - inner)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = const Color(0xFFFFD878).withValues(alpha: alpha),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (reduceMotion) {
      for (final star in _stars.take(5)) {
        _drawStar(
          canvas,
          x: size.width * star.x,
          y: size.height * star.y,
          radius: star.size * 0.72,
          alpha: star.alpha * 0.55,
        );
      }
      return;
    }
    final t = animation.value;
    for (final star in _stars) {
      // Each star has its own phase: it fades in, drifts a couple of pixels,
      // fades out, and reappears — never jumping or flashing.
      final phase = (t + star.delay) % 1.0;
      final appear = math.sin(phase * math.pi).clamp(0.0, 1.0);
      final alpha = star.alpha * (0.22 + 0.78 * appear);
      final radius = star.size * (0.58 + 0.42 * appear);
      final angle = phase * 2 * math.pi;
      final dx = math.sin(angle + star.delay * 6.0) * 2.2;
      final dy = math.cos(angle + star.delay * 4.0) * 1.6;
      _drawStar(
        canvas,
        x: size.width * star.x + dx,
        y: size.height * star.y + dy,
        radius: radius,
        alpha: alpha,
      );
    }
  }

  @override
  bool shouldRepaint(_PodiumStarsPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.reduceMotion != reduceMotion;
}

class _RowsCard extends StatelessWidget {
  const _RowsCard({
    required this.rows,
    required this.valueIcon,
    required this.onTap,
  });

  final List<RankingBoardRow> rows;
  final IconData valueIcon;
  final ValueChanged<RankingBoardRow> onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: t.line),
      ),
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            _RankRow(entry: row, valueIcon: valueIcon, onTap: () => onTap(row)),
            if (i < rows.length - 1) Divider(height: 1, color: t.line),
          ],
        ],
      ),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.entry,
    required this.valueIcon,
    required this.onTap,
  });

  final RankingBoardRow entry;
  final IconData valueIcon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final movement = entry.movement;
    final moveColor = movement > 0
        ? (t.isDark ? KhatwaColors.successBright : KhatwaColors.success)
        : movement < 0
        ? t.danger
        : t.muted;
    final moveLabel = switch (movement.abs()) {
      0 => l10n.rankMoveStable,
      1 => l10n.rankMoveOne,
      2 => l10n.rankMoveTwo,
      final n => l10n.rankMoveMany(n),
    };
    final color = GroupLook.colorsFor(null, entry.userId).$1;
    return Semantics(
      button: true,
      label: entry.displayName,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  '${entry.place}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: t.muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              KhatwaAvatar(
                name: entry.displayName,
                backgroundColor: color,
                imageUrl: entry.avatarUrl,
                size: 44,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: KhatwaFitName(
                            entry.displayName,
                            textAlign: TextAlign.start,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: t.ink,
                              fontFamily: AppTheme.fontFamily,
                              height: 1.25,
                            ),
                          ),
                        ),
                        VerificationBadge(userId: entry.userId, size: 17),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Row(
                      children: [
                        Icon(
                          movement > 0
                              ? LucideIcons.arrowUp
                              : movement < 0
                              ? LucideIcons.arrowDown
                              : LucideIcons.minus,
                          size: 12,
                          color: moveColor,
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: Text(
                            moveLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: moveColor,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _MetricValue(
                value: entry.value,
                icon: valueIcon,
                iconColor: t.gold,
                valueColor: t.pri,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricValue extends StatelessWidget {
  const _MetricValue({
    super.key,
    required this.value,
    required this.icon,
    required this.iconColor,
    required this.valueColor,
  });

  final int value;
  final IconData icon;
  final Color iconColor;
  final Color valueColor;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: iconColor),
      const SizedBox(width: 5),
      Text(
        '$value',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: valueColor,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    ],
  );
}

class _MyRankCard extends StatelessWidget {
  const _MyRankCard({
    required this.name,
    required this.avatarUrl,
    required this.userId,
    required this.rank,
    required this.total,
    required this.scopeLabel,
    required this.periodLabel,
    required this.value,
    required this.valueIcon,
    required this.onTap,
  });

  final String name;
  final String? avatarUrl;
  final String userId;
  final int rank;
  final int total;
  final String scopeLabel;
  final String periodLabel;
  final int value;
  final IconData valueIcon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final color = GroupLook.colorsFor(null, userId).$1;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment(-0.34, -1),
            end: Alignment(0.34, 1),
            colors: [KhatwaColors.hero, KhatwaColors.heroDeep],
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            KhatwaAvatar(
              name: name,
              backgroundColor: color,
              imageUrl: avatarUrl,
              size: 44,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.6),
                width: 2,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          l10n.rankingMyRankLine(rank, total),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFC08A2E),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          l10n.rankingYouBadge,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: KhatwaFitName(
                          name,
                          textAlign: TextAlign.start,
                          minEffectiveFontSize: 10.5,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFE8F5EE),
                            fontFamily: AppTheme.fontFamily,
                            height: 1.25,
                          ),
                        ),
                      ),
                      VerificationBadge(userId: userId, size: 15),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '$scopeLabel • $periodLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFCFE6DA),
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 96),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _MetricValue(
                  key: const ValueKey('my-rank-value'),
                  value: value,
                  icon: valueIcon,
                  iconColor: const Color(0xFFF3D07A),
                  valueColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankingSkeleton extends StatelessWidget {
  const _RankingSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const KhatwaSkeleton(width: double.infinity, height: 250, radius: 30),
        const SizedBox(height: 14),
        for (var i = 0; i < 5; i++) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 7),
            child: KhatwaSkeleton(
              width: double.infinity,
              height: 44,
              radius: 16,
            ),
          ),
        ],
      ],
    );
  }
}
