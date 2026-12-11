import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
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

  /// The general ranking has no server source yet, so the screen opens on the
  /// group it can actually show. The chip stays, and says why.
  bool _generalScope = false;

  /// The group picked in the filter sheet; null follows the app's own choice.
  String? _pickedGroupId;

  static const List<String> _periods = <String>['day', 'week', 'month'];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    // The scope and the period are the server's inputs; the app never scores
    // or sorts. The general ranking has no source yet, so it is not offered.
    final groups = ref.watch(myGroupsProvider).value ?? const [];
    final chosen = ref.watch(currentGroupProvider).value;
    final groupId =
        _pickedGroupId ??
        chosen?.id ??
        (groups.isEmpty ? null : groups.first.id);
    final board = _generalScope || groupId == null
        ? null
        : ref.watch(groupLeaderboardProvider(groupId, _periods[_periodIndex]));
    // The real roster behind the ranking: the same day view and bids the Group
    // screen reads, so every row carries the member's real personal streak and
    // today's bid badge. Without it the mapper would fall back to a 0 streak.
    final rawMembers = groupId == null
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
        child: ListView(
          controller: widget.scrollController,
          // HTML .view padding: 14px top, 122px bottom (room
          // for the floating nav bar).
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 122),
          children: <Widget>[
            // .subhead: title 24px, filter icon button at the
            // far inline-end (top-left in RTL). Nothing else.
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
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: Material(
                      color: isDark ? KhatwaColors.darkCard : Colors.white,
                      shape: CircleBorder(side: BorderSide(color: line)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey<String>('rankFilter'),
                        onTap: _openFilterSheet,
                        customBorder: const CircleBorder(),
                        child: const Icon(
                          LucideIcons.slidersHorizontal,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (boardLoading)
              Padding(
                padding: const EdgeInsets.only(top: 36),
                child: Center(
                  child: KhatwaSpinner(
                    color: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                  ),
                ),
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
            else if (_generalScope)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: KhatwaEmptyState(
                  icon: LucideIcons.trophy,
                  title: l10n.generalRanking,
                  detail: l10n.generalRankingSoon,
                ),
              )
            else if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: KhatwaEmptyState(
                  icon: LucideIcons.trophy,
                  title: l10n.ranking,
                  detail: l10n.noGroupYetDetail,
                ),
              )
            else ...<Widget>[
              _Podium(entries: podium),
              _RowsCard(entries: rest),
              if (myIndex >= 0)
                _MyRankCard(
                  entry: entries[myIndex],
                  rank: myIndex + 1,
                  total: entries.length,
                  scopeLabel: _generalScope
                      ? l10n.inGeneralRanking
                      : l10n.inGroupRanking,
                  periodLabel: periodLabel,
                ),
            ],
          ],
        ),
      ),
    );
  }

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
  const _Podium({required this.entries});

  final List<UiRankingEntry> entries;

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
            Expanded(child: _Pod(entry: second, place: 2))
          else
            const Expanded(child: SizedBox.shrink()),
          const SizedBox(width: 10),
          if (first != null)
            Expanded(child: _Pod(entry: first, place: 1))
          else
            const Expanded(child: SizedBox.shrink()),
          const SizedBox(width: 10),
          if (third != null)
            Expanded(child: _Pod(entry: third, place: 3))
          else
            const Expanded(child: SizedBox.shrink()),
        ],
      ),
    );
  }
}

class _Pod extends StatelessWidget {
  const _Pod({required this.entry, required this.place});

  final UiRankingEntry entry;
  final int place;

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
    return Center(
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
                      color: entry.member.color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isFirst ? KhatwaColors.gold : cardColor,
                        width: 3,
                      ),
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
                    alignment: Alignment.center,
                    child: Text(
                      entry.member.name.characters.first,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isFirst ? 30 : 24,
                        fontWeight: FontWeight.w700,
                        fontFamily: AppTheme.fontFamily,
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
              entry.member.name + (entry.isCurrentUser ? ' (${l10n.you})' : ''),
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
    );
  }
}

/// Places 4 and below, in one card: rank circle, avatar, name +
/// bid badge, "أنهى ورد اليوم • سلسلة N". The current user's
/// row is tinted emerald-soft.
class _RowsCard extends StatelessWidget {
  const _RowsCard({required this.entries});

  final List<UiRankingEntry> entries;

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
            _RankRow(entry: entries[i]),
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
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: entry.member.color,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              entry.member.name.characters.first,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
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
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        entry.member.name +
                            (entry.isCurrentUser ? ' (${l10n.you})' : ''),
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
  });

  final UiRankingEntry entry;
  final int rank;
  final int total;
  final String scopeLabel;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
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
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: entry.member.color,
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.6),
                width: 2,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              entry.member.name.characters.first,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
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
    );
  }
}
