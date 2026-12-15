import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/errors/report_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/global_rank_row.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/ranking_help_dialog.dart';
import 'package:khatwa/ui/widgets/report_form_sheet.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Ranking tab: one single unified ranking, exactly as the HTML
/// prototype's `view-rank` renders it.
///
/// * Header: the title, and a filter icon button ONLY, top-left
///   opposite the title (no long filter rectangle, no trophy).
/// * Podium: the top three in one soft card — second, first,
///   third (RTL: right, centre, left) — with a gold crown over
///   the first place, big avatars, streak line, bid badge, and
///   the gold / white / cream step blocks numbered 1 / 2 / 3.
/// * Rows: places 4 and below in one card — rank circle, avatar,
///   name + bid badge, "أنهى ورد اليوم • سلسلة N" line. No
///   points shown, no explanation of how the ranking is
///   calculated, no progress bar.
/// * "ترتيبك" card under the list: your rank out of the total,
///   in the general ranking or in the group.
/// * The filter sheet (sliders icon) picks the scope (general /
///   my groups + which group) and the period (day / week /
///   month); the ranking updates at once. The general ranking is
///   visible even to a user in no group.
///
/// A group's ranking is real: the period (day / week / month) goes to
/// `group_leaderboard`, which answers with every member's place and points, so
/// this screen neither scores nor sorts. The **general** ranking has no server
/// source yet (it needs a cross-group read and a privacy decision), so it says
/// so instead of showing invented people.
class RankingScreen extends ConsumerStatefulWidget {
  const RankingScreen({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  ConsumerState<RankingScreen> createState() => _RankingScreenState();
}

class _RankingScreenState extends ConsumerState<RankingScreen> {
  // 0 = daily, 1 = weekly, 2 = monthly.
  int _periodIndex = 0;

  /// Whether the board is the app-wide one (every group) or a group's.
  ///
  /// The app-wide board is the default: a ranking tab is for the whole app, and
  /// it is the one board that exists even for a member with no group. The
  /// filter sheet switches to a group's board; the choice is not persisted, so
  /// every visit starts general (owner's decision, 2026-12-12).
  bool _generalScope = true;

  /// The app-wide board's sort, in the order its chips appear: all-time
  /// points, all-time khatmahs, periodic activity, the streak, and the
  /// invitations that turned into readers.
  int _globalSortIndex = 0;

  static const List<String> _globalSorts = <String>[
    'total_points',
    'khatmahs',
    'periodic_points',
    'streak',
    'invitations',
  ];

  /// The group picked in the filter sheet; null follows the app's own choice.
  String? _pickedGroupId;

  static const List<String> _periods = <String>['day', 'week', 'month'];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    // The scope and the period are the server's inputs; the app never scores
    // or sorts. The app-wide board is the default (see `_generalScope`).
    final groups = ref.watch(myGroupsProvider).value ?? const [];
    final chosen = ref.watch(currentGroupProvider).value;
    final groupId =
        _pickedGroupId ??
        chosen?.id ??
        (groups.isEmpty ? null : groups.first.id);
    final board = _generalScope || groupId == null
        ? null
        : ref.watch(groupLeaderboardProvider(groupId, _periods[_periodIndex]));
    // The app-wide board: three sorts, and a period that only the third one
    // reads. All of it is precomputed server-side (§ tiers), so switching a
    // chip is one small read, never a scan.
    final globalSort = _globalSorts[_globalSortIndex];
    final globalPeriod = _periods[_periodIndex];
    final globalBoard = _generalScope
        ? ref.watch(globalLeaderboardProvider(globalSort, globalPeriod))
        : null;
    final myGlobal = _generalScope
        ? ref.watch(myGlobalRankProvider(globalSort, globalPeriod)).value
        : null;
    final globalRows = globalBoard?.value ?? const <GlobalRankRow>[];
    // The real roster behind the ranking: the same day view and bids the Group
    // screen reads, so every row carries the member's real personal streak and
    // today's bid badge. Without it the mapper would fall back to a 0 streak.
    // Only the group board needs it — the app-wide board carries its own rows,
    // so the default tab makes no extra request.
    final rawMembers = _generalScope || groupId == null
        ? const <UiMember>[]
        : uiRoster(
            ref.watch(groupDayProvider(groupId)).value ?? const [],
            ref.watch(groupBidsProvider(groupId)).value ?? const [],
            currentUserId: ref.watch(accountUserProvider)?.id,
          );
    final entries = board == null
        ? const <UiRankingEntry>[]
        : uiLeaderboard(board.value ?? const [], rawMembers).entries;
    final boardLoading = board != null && board.isLoading && !board.hasValue;
    final boardFailed = board != null && board.hasError && !board.hasValue;

    final podium = entries.length > 3 ? entries.sublist(0, 3) : entries;
    final rest = entries.length > 3 ? entries.sublist(3) : <UiRankingEntry>[];
    final myIndex = entries.indexWhere((e) => e.isCurrentUser);
    final periodLabel = <String>[
      l10n.today,
      l10n.periodWeek,
      l10n.periodMonth,
    ][_periodIndex];

    return Scaffold(
      body: SafeArea(
        // Manual refresh is the only refresh: a group above 30 members carries
        // no Realtime stream (its tier), so nothing here is pushed.
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            // HTML .view padding: 14px top, 122px bottom (room
            // for the floating nav bar).
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 122),
            children: <Widget>[
              // .subhead: title 24px, then the two round controls at the far
              // inline-end (top-left in RTL): the «؟» that explains the five
              // boards, and the filter. Both belong to the screen, so they are
              // here — not beside one board's chips (owner, 2026-12-13).
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l10n.ranking,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                    _HeaderButton(
                      keyId: 'rankHelp',
                      icon: LucideIcons.helpCircle,
                      onTap: () => unawaited(showRankingHelpDialog(context)),
                    ),
                    const SizedBox(width: 8),
                    _HeaderButton(
                      keyId: 'rankFilter',
                      icon: LucideIcons.slidersHorizontal,
                      onTap: _openFilterSheet,
                    ),
                  ],
                ),
              ),
              if (boardLoading)
                KhatwaLoadingPlaceholder(
                  failed: false,
                  skeleton: const _RankingSkeleton(),
                  onRetry: () {
                    if (groupId != null) {
                      ref.invalidate(
                        groupLeaderboardProvider(
                          groupId,
                          _periods[_periodIndex],
                        ),
                      );
                    }
                  },
                )
              else if (boardFailed)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: KhatwaEmptyState(
                    icon: LucideIcons.trophy,
                    title: l10n.errorGeneric,
                    detail: l10n.rankReadFailed,
                    actionLabel: l10n.retry,
                    onAction: () {
                      if (groupId != null) {
                        ref.invalidate(
                          groupLeaderboardProvider(
                            groupId,
                            _periods[_periodIndex],
                          ),
                        );
                      }
                    },
                  ),
                )
              else if (_generalScope) ...<Widget>[
                const SizedBox(height: 6),
                // The primary control: what is being ranked — five boards,
                // and the «؟» that explains invitations beside them.
                _GlobalSortTabs(
                  index: _globalSortIndex,
                  onChanged: (i) => setState(() => _globalSortIndex = i),
                ),
                // The sub-filter appears only for periodic activity.
                if (globalSort == 'periodic_points') ...<Widget>[
                  const SizedBox(height: 8),
                  SegTabs(
                    labels: <String>[
                      l10n.today,
                      l10n.periodWeek,
                      l10n.periodMonth,
                    ],
                    index: _periodIndex,
                    onChanged: (i) => setState(() => _periodIndex = i),
                    minHeight: 40,
                    thumbColor: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                  ),
                ],
                const SizedBox(height: 12),
                if (globalBoard!.isLoading && !globalBoard.hasValue)
                  KhatwaLoadingPlaceholder(
                    failed: false,
                    skeleton: const _RankingSkeleton(),
                    onRetry: () => ref.invalidate(
                      globalLeaderboardProvider(globalSort, globalPeriod),
                    ),
                  )
                else if (globalBoard.hasError && !globalBoard.hasValue)
                  KhatwaEmptyState(
                    icon: LucideIcons.trophy,
                    title: l10n.errorGeneric,
                    detail: l10n.rankReadFailed,
                    actionLabel: l10n.retry,
                    onAction: () => ref.invalidate(
                      globalLeaderboardProvider(globalSort, globalPeriod),
                    ),
                  )
                else if (globalRows.isEmpty)
                  KhatwaEmptyState(
                    icon: LucideIcons.trophy,
                    title: l10n.generalRanking,
                    detail: l10n.globalRankingEmpty,
                  )
                else ...<Widget>[
                  // A tab change is a different board, so it cross-fades
                  // instead of snapping: the podium and the list move together.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: _GlobalBoard(
                      key: ValueKey<String>(globalSort + globalPeriod),
                      rows: globalRows,
                      sort: globalSort,
                      onTap: (row) => _openProfile(
                        userId: row.userId,
                        name: row.displayName,
                        avatarUrl: row.avatarUrl,
                        place: row.place,
                        points: row.points,
                        khatmahs: row.khatmahs,
                      ),
                    ),
                  ),
                  if (myGlobal != null && !globalRows.any((r) => r.isMe))
                    _GlobalMyCard(
                      place: myGlobal.place,
                      participants: myGlobal.participants,
                      value: _metricFor(
                        context,
                        globalSort,
                        points: myGlobal.points,
                        khatmahs: myGlobal.khatmahs,
                        streak: myGlobal.streak,
                        invitations: myGlobal.invitations,
                      ).value,
                      label: _sortLabel(l10n, globalSort),
                      periodLabel: globalSort == 'periodic_points'
                          ? periodLabel
                          : l10n.allTime,
                      // Tapping your own line opens your own profile — no
                      // nudge here: the app-wide board has no group to nudge
                      // through. The numbers are this card's own; the identity
                      // is the caller's, resolved the way the app resolves it
                      // everywhere (profile first, then the account).
                      onTap: () {
                        final me = ref.read(accountUserProvider);
                        if (me == null) return;
                        final profile = ref
                            .read(profileControllerProvider)
                            .value;
                        _openProfile(
                          userId: me.id,
                          name: profile?.displayName ?? me.name,
                          avatarUrl: profile?.avatarUrl ?? me.avatarUrl,
                          place: myGlobal.place,
                          points: myGlobal.points,
                          khatmahs: myGlobal.khatmahs,
                        );
                      },
                    ),
                ],
              ] else if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: KhatwaEmptyState(
                    icon: LucideIcons.trophy,
                    title: l10n.ranking,
                    detail: l10n.noGroupYetDetail,
                  ),
                )
              else ...<Widget>[
                _Podium(entries: podium, onTap: _openFromEntry),
                _RowsCard(entries: rest, onTap: _openFromEntry),
                if (myIndex >= 0)
                  _MyRankCard(
                    entry: entries[myIndex],
                    rank: myIndex + 1,
                    total: entries.length,
                    scopeLabel: _generalScope
                        ? l10n.inGeneralRanking
                        : l10n.inGroupRanking,
                    periodLabel: periodLabel,
                    onTap: () => _openFromEntry(entries[myIndex]),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String? _resolvedGroupId() {
    final groups = ref.read(myGroupsProvider).value ?? const [];
    final chosen = ref.read(currentGroupProvider).value;
    return _pickedGroupId ??
        chosen?.id ??
        (groups.isEmpty ? null : groups.first.id);
  }

  /// Re-reads whatever board is on screen. The only refresh there is.
  Future<void> _refresh() async {
    if (_generalScope) {
      ref
        ..invalidate(
          globalLeaderboardProvider(
            _globalSorts[_globalSortIndex],
            _periods[_periodIndex],
          ),
        )
        ..invalidate(
          myGlobalRankProvider(
            _globalSorts[_globalSortIndex],
            _periods[_periodIndex],
          ),
        );
      return;
    }
    final groupId = _resolvedGroupId();
    if (groupId == null) return;
    ref
      ..invalidate(groupLeaderboardProvider(groupId, _periods[_periodIndex]))
      ..invalidate(groupDayProvider(groupId));
  }

  /// Opens a row's read-only profile. [groupId] is what decides whether the
  /// nudge is even offered.
  void _openProfile({
    required String userId,
    required String name,
    required int place,
    required int points,
    required int khatmahs,
    String? avatarUrl,
    String? groupId,
  }) => _openRankProfile(
    context,
    userId: userId,
    name: name,
    avatarUrl: avatarUrl,
    place: place,
    points: points,
    khatmahs: khatmahs,
    groupId: groupId,
  );

  /// A group-board row: the member is in the caller's group, so the nudge is
  /// offered.
  void _openFromEntry(UiRankingEntry entry) => _openProfile(
    userId: entry.member.id,
    name: entry.member.name,
    avatarUrl: entry.member.avatarUrl,
    place: entry.rank,
    points: entry.points,
    khatmahs: 0,
    groupId: _resolvedGroupId(),
  );

  Future<void> _openFilterSheet() async {
    final l10n = AppLocalizations.of(context);
    final groups = ref.read(myGroupsProvider).value ?? const [];
    final chosen = ref.read(currentGroupProvider).value;
    final activeId =
        _pickedGroupId ??
        chosen?.id ??
        (groups.isEmpty ? null : groups.first.id);
    // The shared showKhatwaSheet owns the sizing (content-sized
    // up to 86% of the screen, then scrolling inside — the group
    // chips can make this sheet taller than the screen), the grab
    // handle, the padding and the .34s HTML entrance, so the
    // builder returns the plain content Column directly.
    await showKhatwaSheet<void>(
      context,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            // Dark theme: the light emerald (HTML `--pri` in dark
            // mode) — the dark emerald is unreadable on a dark sheet.
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final emerald = isDark
                ? KhatwaColors.emeraldDark
                : KhatwaColors.emerald;
            final muted = isDark
                ? KhatwaColors.darkMuted
                : KhatwaColors.lightMuted;
            final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
            void update(void Function() change) {
              setSheetState(change);
              setState(change);
            }

            // Content Column (the showKhatwaSheet shell owns the
            // grab handle, padding and scrolling).
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      LucideIcons.slidersHorizontal,
                      size: 22,
                      color: emerald,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      l10n.rankFilter,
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
                  l10n.rankFilterHint,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.85,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 16),
                _FilterSection(
                  icon: LucideIcons.users,
                  title: l10n.rankScope,
                  hint: l10n.rankScopeHint,
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _FilterChip(
                          label: l10n.generalRanking,
                          selected: _generalScope,
                          onTap: () => update(() => _generalScope = true),
                        ),
                      ),
                      // No groups at all: there is nothing to
                      // rank within, so the "my groups" scope
                      // chip is hidden entirely (not disabled).
                      if (groups.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 8),
                        Expanded(
                          child: _FilterChip(
                            label: l10n.myGroupsRanking,
                            selected: !_generalScope,
                            onTap: () => update(() => _generalScope = false),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!_generalScope) ...<Widget>[
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final group in groups)
                        _FilterChip(
                          label: group.name,
                          selected: activeId == group.id,
                          onTap: () => update(() {
                            _pickedGroupId = group.id;
                            _generalScope = false;
                          }),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                _FilterSection(
                  icon: LucideIcons.clock,
                  title: l10n.rankPeriod,
                  hint: l10n.rankPeriodHint,
                  child: SegTabs(
                    labels: <String>[
                      l10n.today,
                      l10n.periodWeek,
                      l10n.periodMonth,
                    ],
                    index: _periodIndex,
                    onChanged: (i) => update(() => _periodIndex = i),
                    // The period chips sit straight on the sheet (no
                    // track), each an Expanded pill with an 8px gap; the
                    // selected one is now a single sliding emerald thumb
                    // behind the labels instead of an instant fill.
                    trackColor: Colors.transparent,
                    padding: 0,
                    gap: 8,
                    minHeight: 44,
                    thumbColor: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                    thumbRadius: 14,
                    thumbShadow: const <BoxShadow>[],
                    segmentColor: isDark
                        ? KhatwaColors.darkSoft
                        : KhatwaColors.lightSoft,
                    selectedColor: isDark
                        ? const Color(0xFF07332B)
                        : Colors.white,
                    unselectedColor: emerald,
                    labelStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                // HTML #rankFilterDone: .btn.primary (emerald),
                // min-height 54px — in dark mode the bright pri
                // fill with dark text.
                SizedBox(
                  height: 54,
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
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
                    child: Text(l10n.done),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _FilterSection extends StatelessWidget {
  const _FilterSection({
    required this.icon,
    required this.title,
    required this.hint,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(icon, size: 18, color: emerald),
            const SizedBox(width: 6),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(hint, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 9),
        child,
      ],
    );
  }
}

/// One filter chip (HTML `.filter-sec .chip`): soft background,
/// emerald text, radius 14, min-height 44; selected is a solid
/// emerald chip with white text.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Material(
      // Selected chip: HTML `.chip.on` in dark mode is the bright
      // pri fill (#4CC5A5) with dark text (#07332B) — the dark
      // emerald fill made the dark text unreadable.
      color: selected
          ? (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald)
          : (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
          alignment: Alignment.center,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? (isDark ? const Color(0xFF07332B) : Colors.white)
                  : (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald),
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ),
      ),
    );
  }
}

/// Podium for the top three: second, first, third.
///
/// One soft card with the three people above their step blocks.
/// First place gets the gold crown over a 72px gold-ringed
/// avatar and the tall gold block; second a white block, third a
/// cream block.
class _Podium extends StatelessWidget {
  const _Podium({required this.entries, this.onTap});

  final List<UiRankingEntry> entries;

  /// Opens one pod's read-only profile. Every row on this screen opens one,
  /// including a podium place — a tap that does nothing is the bug this fixes.
  final ValueChanged<UiRankingEntry>? onTap;

  UiRankingEntry? _byRank(int rank) {
    for (final entry in entries) {
      if (entry.rank == rank) return entry;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final first = _byRank(1);
    final second = _byRank(2);
    final third = _byRank(3);
    return Container(
      margin: const EdgeInsets.only(top: 16, bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 34, 14, 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            if (isDark) KhatwaColors.darkSoft else KhatwaColors.lightSoft,
            if (isDark) KhatwaColors.darkCard else Colors.white,
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          // In RTL the first DOM child sits at the physical right:
          // second place right, first centre, third left.
          if (second != null)
            Expanded(
              child: _Pod(entry: second, place: 2, onTap: onTap),
            )
          else
            const Expanded(child: SizedBox.shrink()),
          const SizedBox(width: 10),
          if (first != null)
            Expanded(
              child: _Pod(entry: first, place: 1, onTap: onTap),
            )
          else
            const Expanded(child: SizedBox.shrink()),
          const SizedBox(width: 10),
          if (third != null)
            Expanded(
              child: _Pod(entry: third, place: 3, onTap: onTap),
            )
          else
            const Expanded(child: SizedBox.shrink()),
        ],
      ),
    );
  }
}

class _Pod extends StatelessWidget {
  const _Pod({required this.entry, required this.place, this.onTap});

  final UiRankingEntry entry;
  final int place;

  /// Opens this pod's read-only profile.
  final ValueChanged<UiRankingEntry>? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final isFirst = place == 1;
    final avatarSize = isFirst ? 72.0 : 58.0;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap == null ? null : () => onTap!(entry),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 104),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: avatarSize,
                height: avatarSize,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Container(
                      width: avatarSize,
                      height: avatarSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: <BoxShadow>[
                          // HTML `.pod .mava`: box-shadow: var(--shadow)
                          // — just 0 1px 2px, almost flat. No soft glow.
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 2,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: KhatwaAvatar(
                        name: entry.member.name,
                        backgroundColor: entry.member.color,
                        imageUrl: entry.member.avatarUrl,
                        size: avatarSize,
                        border: Border.all(
                          color: isFirst ? KhatwaColors.gold : cardColor,
                          width: 3,
                        ),
                      ),
                    ),
                    if (isFirst)
                      Positioned(
                        top: -22,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Transform.rotate(
                            angle: -0.14,
                            child: const Icon(
                              LucideIcons.crown,
                              size: 26,
                              color: KhatwaColors.gold,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              Text(
                entry.member.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              if (entry.isCurrentUser) ...<Widget>[
                const SizedBox(height: 3),
                const _YouPill(),
              ],
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    LucideIcons.flame,
                    size: 12,
                    color: KhatwaColors.gold,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    l10n.streakCount(entry.member.streak),
                    style: TextStyle(
                      fontSize: 11,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
              if ((entry.member.bidPages ?? 0) > 0) ...<Widget>[
                const SizedBox(height: 4),
                KhatwaBidBadge(entry: entry, compact: true),
              ],
              const SizedBox(height: 12),
              Container(
                height: place == 1
                    ? 96
                    : place == 2
                    ? 68
                    : 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: place == 1
                      ? const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[Color(0xFFD9AC4E), KhatwaColors.gold],
                        )
                      : null,
                  color: place == 1
                      ? null
                      : place == 2
                      ? cardColor
                      : (isDark
                            ? KhatwaColors.goldSoftDark
                            : KhatwaColors.goldSoft),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(15),
                  ),
                  border: place == 2
                      ? Border(
                          top: BorderSide(
                            color: isDark
                                ? KhatwaColors.darkLine
                                : KhatwaColors.lightLine,
                          ),
                          left: BorderSide(
                            color: isDark
                                ? KhatwaColors.darkLine
                                : KhatwaColors.lightLine,
                          ),
                          right: BorderSide(
                            color: isDark
                                ? KhatwaColors.darkLine
                                : KhatwaColors.lightLine,
                          ),
                        )
                      : null,
                ),
                child: Text(
                  '$place',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    // HTML: the first-place number is dark
                    // (#1b1405) on the gold block — not white.
                    color: place == 1
                        ? const Color(0xFF1B1405)
                        : place == 2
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

/// Places 4 and below, in one card: rank circle, avatar, name +
/// bid badge, "أنهى ورد اليوم • سلسلة N". The current user's
/// row is tinted emerald-soft.
class _RowsCard extends StatelessWidget {
  const _RowsCard({required this.entries, this.onTap});

  final List<UiRankingEntry> entries;
  final ValueChanged<UiRankingEntry>? onTap;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < entries.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, thickness: 1, color: line),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap == null ? null : () => onTap!(entries[i]),
              child: _RankRow(entry: entries[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({required this.entry});

  final UiRankingEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final done = entry.member.status == MemberStatus.finished;
    return Container(
      color: entry.isCurrentUser
          ? (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft)
          : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              '${entry.rank}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                // Dark: rank numbers in muted (#93A8A0) on dark-soft
                // read as dim grey — use a brighter ink-tinted tone.
                color: isDark ? const Color(0xFFC7D5CD) : muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
          const SizedBox(width: 12),
          KhatwaAvatar(
            name: entry.member.name,
            backgroundColor: entry.member.color,
            imageUrl: entry.member.avatarUrl,
            size: 44,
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
                        entry.member.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                    if (entry.isCurrentUser) ...<Widget>[
                      const SizedBox(width: 6),
                      const _YouPill(compact: true),
                    ],
                    if ((entry.member.bidPages ?? 0) > 0) ...<Widget>[
                      const SizedBox(width: 6),
                      KhatwaBidBadge(entry: entry, compact: true),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${done ? l10n.finishedToday : l10n.notFinishedToday} • '
                  '${l10n.streakCount(entry.member.streak)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "ترتيبك" card under the list: emerald gradient, your rank
/// out of the total, and where (general / this group) + period.
class _MyRankCard extends StatelessWidget {
  const _MyRankCard({
    required this.entry,
    required this.rank,
    required this.total,
    required this.scopeLabel,
    required this.periodLabel,
    this.onTap,
  });

  final UiRankingEntry entry;
  final int rank;
  final int total;
  final String scopeLabel;
  final String periodLabel;

  /// Opens the caller's own read-only profile — the same sheet every other row
  /// opens. A tap that does nothing was the bug.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          // HTML `.myrank`: the same hero gradient as the wird
          // card (#0E4F45→#0A3A33), radius 18, no shadow.
          gradient: const LinearGradient(
            begin: Alignment(-0.34, -1),
            end: Alignment(0.34, 1),
            colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
          ),
          borderRadius: BorderRadius.circular(18),
          // HTML `.myrank`: box-shadow:none — flat, no shadow.
        ),
        child: Row(
          children: <Widget>[
            KhatwaAvatar(
              name: entry.member.name,
              backgroundColor: entry.member.color,
              imageUrl: entry.member.avatarUrl,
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
                children: <Widget>[
                  Text(
                    l10n.myRankLine(rank, total),
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$scopeLabel • $periodLabel',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFCFE6DA),
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens one member's read-only profile from the ranking.
///
/// [groupId] decides the nudge: inside a group the caller belongs to the button
/// is offered (the server still owns every rule), and on the app-wide board it
/// is **not drawn at all** — a member there may share no group with the caller,
/// and a button that cannot work is exactly the dead control the design
/// forbids.
void _openRankProfile(
  BuildContext context, {
  required String userId,
  required String name,
  required int place,
  required int points,
  required int khatmahs,
  String? avatarUrl,
  String? groupId,
}) {
  unawaited(
    showKhatwaModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _RankProfileSheet(
        userId: userId,
        name: name,
        avatarUrl: avatarUrl,
        place: place,
        points: points,
        firstKhatmahs: khatmahs,
        groupId: groupId,
      ),
    ),
  );
}

/// The leaderboard's placeholder: the podium card, then six rows at the exact
/// geometry [_Podium] and [_RankRow] use (podium radius 24 with its 16/12
/// margins; rows 14/12 padding with a 32px rank circle and a 44px avatar), so
/// the real board lands without shifting the page.
class _RankingSkeleton extends StatelessWidget {
  const _RankingSkeleton();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // The podium, drawn as the podium: the same card, the same three pods
        // (second, first, third), each with its avatar, its two lines and its
        // step block at the real height. A single 252px block stood in for all
        // of that, which is what made the placeholder look like a grey slab
        // (owner's report, 2026-12-14).
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 12),
          child: Container(
            height: 252,
            padding: const EdgeInsets.fromLTRB(14, 34, 14, 0),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  if (isDark) KhatwaColors.darkSoft else KhatwaColors.lightSoft,
                  if (isDark) KhatwaColors.darkCard else Colors.white,
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: line),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(child: _PodSkeleton(avatar: 58, block: 68)),
                SizedBox(width: 10),
                Expanded(child: _PodSkeleton(avatar: 72, block: 96)),
                SizedBox(width: 10),
                Expanded(child: _PodSkeleton(avatar: 58, block: 50)),
              ],
            ),
          ),
        ),
        for (int i = 0; i < 6; i++)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: <Widget>[
                KhatwaSkeleton.circle(size: 32),
                SizedBox(width: 12),
                KhatwaSkeleton.circle(size: 44),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      KhatwaSkeleton.line(width: 140, height: 14),
                      SizedBox(height: 7),
                      KhatwaSkeleton.line(width: 100, height: 11),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One podium step in the placeholder: the avatar, the member's two lines, and
/// the numbered block — at [_Pod]'s own heights, so the real board lands in the
/// same frame.
class _PodSkeleton extends StatelessWidget {
  const _PodSkeleton({required this.avatar, required this.block});

  final double avatar;
  final double block;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      KhatwaSkeleton.circle(size: avatar),
      const SizedBox(height: 9),
      const KhatwaSkeleton.line(width: 58),
      const SizedBox(height: 5),
      const KhatwaSkeleton.line(width: 36, height: 10),
      const SizedBox(height: 12),
      KhatwaSkeleton(width: double.infinity, height: block, radius: 15),
    ],
  );
}

/// One member's read-only profile: the numbers the board already showed, plus
/// the achievement a scoreboard cannot express.
class _RankProfileSheet extends ConsumerStatefulWidget {
  const _RankProfileSheet({
    required this.userId,
    required this.name,
    required this.place,
    required this.points,
    required this.firstKhatmahs,
    this.avatarUrl,
    this.groupId,
  });

  final String userId;
  final String name;
  final String? avatarUrl;
  final int place;
  final int points;
  final int firstKhatmahs;
  final String? groupId;

  @override
  ConsumerState<_RankProfileSheet> createState() => _RankProfileSheetState();
}

class _RankProfileSheetState extends ConsumerState<_RankProfileSheet> {
  bool _busy = false;
  bool _sent = false;

  /// The nudge is offered only when this is someone else in a group the caller
  /// belongs to.
  bool get _isMe => ref.watch(accountUserProvider)?.id == widget.userId;

  Future<void> _nudge() async {
    final groupId = widget.groupId;
    if (groupId == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(groupDayProvider(groupId).notifier).nudge(widget.userId);
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      KhatwaToast.show(
        context,
        title: AppLocalizations.of(context).errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = true;
    });
    KhatwaToast.show(
      context,
      title: AppLocalizations.of(context).nudgeSentToast,
      type: ToastType.success,
    );
  }

  /// Files an app-wide report against this member.
  ///
  /// Offered only where the board is app-wide (no group context) and only for
  /// someone else: inside a group the member sheet already carries the group's
  /// own report, and the server refuses a report against oneself. The result is
  /// the server's — one sentence per refusal, and the form keeps what was typed
  /// when it says no.
  Future<void> _report() async {
    final l10n = AppLocalizations.of(context);
    await showReportFormSheet(
      context,
      userId: widget.userId,
      memberName: widget.name,
      avatarUrl: widget.avatarUrl,
      onSubmit: (category, reason, details) async {
        try {
          await ref
              .read(reportsRepositoryProvider)
              .reportUser(
                userId: widget.userId,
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final khatmahs =
        ref.watch(completedKhatmahsProvider(widget.userId)).value ??
        widget.firstKhatmahs;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 14),
            KhatwaAvatar(
              name: widget.name,
              backgroundColor: uiMemberColor(widget.userId),
              imageUrl: widget.avatarUrl,
              size: 56,
            ),
            const SizedBox(height: 8),
            Text(
              widget.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                _SheetStat(value: '${widget.place}', label: l10n.ranking),
                _SheetStat(value: '${widget.points}', label: l10n.points),
                _SheetStat(
                  value: '$khatmahs',
                  label: l10n.completedKhatmahsLabel,
                ),
              ],
            ),
            const SizedBox(height: 10),
            // No group → no nudge button at all. Never a dead one. And never
            // for yourself: the server refuses «cannot nudge yourself», and a
            // button that cannot work is the dead control the design forbids.
            if (widget.groupId != null && !_isMe) ...<Widget>[
              const SizedBox(height: 16),
              KhatwaButton(
                label: _sent ? l10n.encouragedLabel : l10n.encourage,
                icon: _sent ? LucideIcons.check : LucideIcons.heart,
                expand: true,
                onPressed: _busy || _sent ? null : _nudge,
              ),
            ],
            // An app-wide board shows members the caller may share no group
            // with — and a report must still be possible there. Inside a group
            // the member sheet carries the group's own report, so this is the
            // app-wide path only, never a second button beside it.
            if (widget.groupId == null && !_isMe) ...<Widget>[
              const SizedBox(height: 14),
              ReportMemberAction(
                onPressed: _busy ? null : () => unawaited(_report()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SheetStat extends StatelessWidget {
  const _SheetStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Expanded(
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.3,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// The app-wide list: one row per member, with the metric the current sort
/// ranks by.
/// The metric of a board, drawn: which glyph, which colour, which words.
///
/// The colour is the point of it — gold for points and khatmahs, emerald for a
/// streak — because a member should know which board they are on before they
/// read a single number.
({IconData icon, Color color, String value}) _metricFor(
  BuildContext context,
  String sort, {
  required int points,
  required int khatmahs,
  required int streak,
  required int invitations,
}) {
  final l10n = AppLocalizations.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
  final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
  switch (sort) {
    // Today's (or the week's, the month's) activity is **not** the member's
    // total: the same number under a bare «نقاط» read as lifetime points and
    // invited the wrong comparison (owner, 2026-12-13). The board says what it
    // is measuring instead, and the number itself is on the «ترتيبك» card.
    case 'periodic_points':
      return (
        icon: LucideIcons.activity,
        color: emerald,
        value: l10n.activityToday,
      );
    case 'khatmahs':
      return (
        icon: LucideIcons.bookOpen,
        color: gold,
        value: l10n.khatmahsCountShort(khatmahs),
      );
    case 'streak':
      return (
        icon: LucideIcons.flame,
        color: emerald,
        value: l10n.streakCountShort(streak),
      );
    case 'invitations':
      return (
        icon: LucideIcons.gift,
        color: gold,
        value: l10n.invitationsCountShort(invitations),
      );
    default:
      return (
        icon: LucideIcons.star,
        color: gold,
        value: l10n.pointsCountShort(points),
      );
  }
}

/// The board's own name, for the «ترتيبك» card's label.
String _sortLabel(AppLocalizations l10n, String sort) => switch (sort) {
  'khatmahs' => l10n.globalSortKhatmahs,
  'streak' => l10n.streak,
  'invitations' => l10n.globalSortInvitations,
  'periodic_points' => l10n.globalSortPeriodic,
  _ => l10n.points,
};

/// The five boards, as a segmented control that scrolls.
///
/// Five labels — «النقاط الكلية», «الختمات», «النشاط الدوري», «السلسلة»,
/// «الدعوات» — do not fit one phone's width at a readable size, and a squeezed
/// segment is how a label starts wrapping into two lines. The control scrolls
/// instead, RTL keeping «النقاط الكلية» at the right where the eye starts, and
/// the «؟» that explains invitations sits at its inline end: the member's own
/// code is one tap away from the board that ranks it.
class _GlobalSortTabs extends StatelessWidget {
  const _GlobalSortTabs({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final labels = <String>[
      l10n.globalSortTotalPoints,
      l10n.globalSortKhatmahs,
      l10n.globalSortPeriodic,
      l10n.streak,
      l10n.globalSortInvitations,
    ];
    // The chips scroll; the «؟» that used to sit at their inline end
    // moved up to the screen's header (owner, 2026-12-13), where it
    // explains all five boards rather than only the invitation one.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < labels.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            _FilterChip(
              label: labels[i],
              selected: i == index,
              onTap: () => onChanged(i),
            ),
          ],
        ],
      ),
    );
  }
}

/// One round control in a screen's header: a bordered circle with a glyph.
///
/// 42px, which is a comfortable touch target without shouting; the surface is
/// the card colour so it reads as a control and not as an icon on the page.
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.keyId,
    required this.icon,
    required this.onTap,
  });

  /// The widget key the screen's tests tap.
  final String keyId;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return SizedBox(
      width: 42,
      height: 42,
      child: Material(
        color: isDark ? KhatwaColors.darkCard : Colors.white,
        shape: CircleBorder(side: BorderSide(color: line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey<String>(keyId),
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Icon(icon, size: 21),
        ),
      ),
    );
  }
}

/// The app-wide board, drawn: a podium for the top three and premium cards for
/// everybody else.
///
/// The podium is the reason this screen has the shape it does: the three
/// members who are winning are **shown**, not listed. Places come from the
/// server's own place — never from a row's index — so two members on equal
/// numbers both stand on the same step instead of one being pushed down.
class _GlobalBoard extends StatelessWidget {
  const _GlobalBoard({
    required this.rows,
    required this.sort,
    required this.onTap,
    super.key,
  });

  final List<GlobalRankRow> rows;
  final String sort;
  final ValueChanged<GlobalRankRow> onTap;

  static GlobalRankRow? _atPlace(List<GlobalRankRow> rows, int place) {
    for (final row in rows) {
      if (row.place == place) return row;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final first = _atPlace(rows, 1);
    final second = _atPlace(rows, 2);
    final third = _atPlace(rows, 3);
    final stood = <String>{
      if (first != null) first.userId,
      if (second != null) second.userId,
      if (third != null) third.userId,
    };
    final rest = <GlobalRankRow>[
      for (final row in rows)
        if (!stood.contains(row.userId)) row,
    ];
    return Column(
      children: <Widget>[
        if (first != null || second != null || third != null)
          _GlobalPodium(
            first: first,
            second: second,
            third: third,
            sort: sort,
            onTap: onTap,
          ),
        if (rest.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          for (var i = 0; i < rest.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 8),
            _GlobalCard(row: rest[i], sort: sort, onTap: () => onTap(rest[i])),
          ],
        ],
      ],
    );
  }
}

/// The top three, on their steps: second at the physical right, first in the
/// centre, third at the left — RTL decides that by child order, never by a
/// pinned direction.
class _GlobalPodium extends StatelessWidget {
  const _GlobalPodium({
    required this.first,
    required this.second,
    required this.third,
    required this.sort,
    required this.onTap,
  });

  final GlobalRankRow? first;
  final GlobalRankRow? second;
  final GlobalRankRow? third;
  final String sort;
  final ValueChanged<GlobalRankRow> onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(12, 30, 12, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            if (isDark) KhatwaColors.darkSoft else KhatwaColors.lightSoft,
            if (isDark) KhatwaColors.darkCard else Colors.white,
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          // In RTL the first child sits at the physical right: second place
          // right, first centre, third left.
          Expanded(
            child: second == null
                ? const SizedBox.shrink()
                : _GlobalPod(row: second!, place: 2, sort: sort, onTap: onTap),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: first == null
                ? const SizedBox.shrink()
                : _GlobalPod(row: first!, place: 1, sort: sort, onTap: onTap),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: third == null
                ? const SizedBox.shrink()
                : _GlobalPod(row: third!, place: 3, sort: sort, onTap: onTap),
          ),
        ],
      ),
    );
  }
}

/// One step of the podium: the avatar in its medal ring, the name, and the
/// board's own metric underneath.
class _GlobalPod extends StatelessWidget {
  const _GlobalPod({
    required this.row,
    required this.place,
    required this.sort,
    required this.onTap,
  });

  final GlobalRankRow row;
  final int place;
  final String sort;
  final ValueChanged<GlobalRankRow> onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final metric = _metricFor(
      context,
      sort,
      points: row.points,
      khatmahs: row.khatmahs,
      streak: row.streak,
      invitations: row.invitations,
    );
    // Gold, silver, bronze — the metals, in the order the steps stand.
    final ring = switch (place) {
      1 => KhatwaColors.gold,
      2 => const Color(0xFFB6C2C9),
      _ => const Color(0xFFC68B58),
    };
    final size = place == 1 ? 72.0 : 56.0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap(row),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (place == 1)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Icon(
                LucideIcons.crown,
                size: 22,
                color: KhatwaColors.gold,
              ),
            ),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ring, width: place == 1 ? 3 : 2),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: ring.withValues(alpha: place == 1 ? 0.45 : 0.25),
                  blurRadius: place == 1 ? 18 : 10,
                  spreadRadius: place == 1 ? 2 : 0,
                ),
              ],
            ),
            child: KhatwaAvatar(
              name: row.displayName,
              backgroundColor: uiMemberColor(row.userId),
              imageUrl: row.avatarUrl,
              size: size,
            ),
          ),
          const SizedBox(height: 8),
          // The name alone, ellipsised when it is long — never "name (أنت)",
          // which ate the width the name needed and cut real names in half
          // (owner, 2026-12-13). «أنت» is its own small pill underneath.
          Text(
            row.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: place == 1 ? 14 : 13,
              fontWeight: FontWeight.w800,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          if (row.isMe) ...<Widget>[
            const SizedBox(height: 4),
            const _YouPill(),
          ],
          const SizedBox(height: 4),
          _MetricPill(metric: metric),
        ],
      ),
    );
  }
}

/// Everybody from fourth place down: a card, never a bare row — the rank, the
/// face, the name, and the board's metric in its own colour.
class _GlobalCard extends StatelessWidget {
  const _GlobalCard({
    required this.row,
    required this.sort,
    required this.onTap,
  });

  final GlobalRankRow row;
  final String sort;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final metric = _metricFor(
      context,
      sort,
      points: row.points,
      khatmahs: row.khatmahs,
      streak: row.streak,
      invitations: row.invitations,
    );
    final name = row.displayName;
    return Material(
      color: row.isMe
          ? (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft)
          : (isDark ? KhatwaColors.darkCard : Colors.white),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: line),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 34,
                child: Text(
                  '#${row.place}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              KhatwaAvatar(
                name: row.displayName,
                backgroundColor: uiMemberColor(row.userId),
                imageUrl: row.avatarUrl,
                size: 40,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (row.isMe) ...<Widget>[
                const SizedBox(width: 6),
                const _YouPill(compact: true),
              ],
              const SizedBox(width: 8),
              _MetricPill(metric: metric),
            ],
          ),
        ),
      ),
    );
  }
}

/// «أنت» as a small gold pill: the caller's own marker.
///
/// It is a pill, never a bracket inside the name. `'' (أنت)` needed width the
/// name did not have, so on a podium a long name was cut in half to make room
/// for it (owner, 2026-12-13) — and the name is the thing being read.
class _YouPill extends StatelessWidget {
  const _YouPill({this.compact = false});

  /// A tighter pill for a list row, where the line is shorter.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 7,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        AppLocalizations.of(context).you,
        maxLines: 1,
        style: TextStyle(
          fontSize: compact ? 9.5 : 10,
          fontWeight: FontWeight.w800,
          height: 1.2,
          color: isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// A board's metric as a small pill: the glyph, then the words, both in the
/// metric's own colour.
class _MetricPill extends StatelessWidget {
  const _MetricPill({required this.metric});

  final ({IconData icon, Color color, String value}) metric;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Icon(metric.icon, size: 15, color: metric.color),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          metric.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: metric.color,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    ],
  );
}

/// The caller's own line, when they are not on the page they are looking at.
class _GlobalMyCard extends StatelessWidget {
  const _GlobalMyCard({
    required this.place,
    required this.participants,
    required this.value,
    required this.label,
    required this.periodLabel,
    this.onTap,
  });

  final int place;
  final int participants;
  final String value;
  final String label;
  final String periodLabel;

  /// Opens the caller's own read-only profile, like every other row.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment(-0.34, -1),
            end: Alignment(0.34, 1),
            colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.yourRankLabel,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFFB9D8CE),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$place / $participants',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
            const Spacer(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFE7C26E),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                Text(
                  '$label · $periodLabel',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFFB9D8CE),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
