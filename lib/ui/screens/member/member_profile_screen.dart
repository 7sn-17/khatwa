import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/models/member_profile_view.dart';
import 'package:khatwa/ui/widgets/app_image_viewer.dart';
import 'package:khatwa/ui/widgets/badge_info_dialog.dart';
import 'package:khatwa/ui/widgets/design/badges.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// What the encourage control may offer, kept for callers' compatibility.
enum EncourageOffer { available, settled, finished, off }

/// What a screen already knows about this member today.
class MemberProfileExtras {
  /// Creates the extras.
  const MemberProfileExtras({
    this.wirdDone,
    this.bidPages,
    this.pagesToday,
    this.bidFinished = false,
    this.finishedAt,
    this.encourage = EncourageOffer.available,
    this.encourageOffDetail,
    this.onFullStatistics,
    this.place,
    this.boardPoints,
  });

  /// Whether today's wird is finished. Null = the caller has no day facts.
  final bool? wirdDone;

  /// The pages the member pledged today, when they did.
  final int? bidPages;

  /// Whether that pledge has been read.
  final bool bidFinished;

  /// The pages the member read today.
  final int? pagesToday;

  /// The member's finish time as the day view holds it (`HH:mm`).
  final String? finishedAt;

  /// Kept for caller compatibility; the V2 profile draws no encourage button.
  final EncourageOffer encourage;

  /// Kept for caller compatibility.
  final String? encourageOffDetail;

  /// Opens the member's own full statistics, when the caller offers it.
  final VoidCallback? onFullStatistics;

  /// The board the caller came from, when there is one.
  final int? place;

  /// The points that board was ranking by, when they are not the all-time
  /// total.
  final int? boardPoints;

  /// Whether the caller handed over today's facts.
  bool get hasDay => wirdDone != null;
}

/// Opens **the** member profile — the one screen every surface draws.
Future<void> openMemberProfile(
  BuildContext context, {
  required String userId,
  String? groupId,
  MemberProfileExtras extras = const MemberProfileExtras(),
  Future<bool> Function(String groupId)? onEncourage,
  Future<void> Function(String groupId)? onReport,
  VoidCallback? onReportAnywhere,
  VoidCallback? onReset,
  void Function(int points, int pages, int? streak, int? readingPage)? onAdjust,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => MemberProfileScreen(
      userId: userId,
      groupId: groupId,
      extras: extras,
      onEncourage: onEncourage,
      onReport: onReport,
      onReportAnywhere: onReportAnywhere,
      onReset: onReset,
      onAdjust: onAdjust,
    ),
  ),
);

/// The member profile, V2.
class MemberProfileScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const MemberProfileScreen({
    required this.userId,
    this.groupId,
    this.extras = const MemberProfileExtras(),
    this.onEncourage,
    this.onReport,
    this.onReportAnywhere,
    this.onReset,
    this.onAdjust,
    super.key,
  });

  final String userId;
  final String? groupId;
  final MemberProfileExtras extras;
  final Future<bool> Function(String groupId)? onEncourage;
  final Future<void> Function(String groupId)? onReport;
  final VoidCallback? onReportAnywhere;
  final VoidCallback? onReset;
  final void Function(int points, int pages, int? streak, int? readingPage)?
  onAdjust;

  @override
  ConsumerState<MemberProfileScreen> createState() =>
      _MemberProfileScreenState();
}

class _MemberProfileScreenState extends ConsumerState<MemberProfileScreen> {
  late String? _groupId = widget.groupId;

  bool get _reScoped => _groupId != widget.groupId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final key = (userId: widget.userId, groupId: _groupId);
    final profile = ref.watch(memberProfileProvider(key));
    final extras = _reScoped ? const MemberProfileExtras() : widget.extras;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.profileTitle),
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
      ),
      body: KhatwaLoadGate(
        value: profile,
        skeleton: const _ProfileSkeleton(),
        errorTitle: l10n.profileLoadingFailed,
        onRetry: () => ref.invalidate(memberProfileProvider(key)),
        builder: (context, summary) => _Content(
          view: memberProfileView(summary),
          groupId: _groupId,
          extras: extras,
          onReport: widget.onReport,
          onReportAnywhere: widget.onReportAnywhere,
          onReset: widget.onReset,
          onAdjust: widget.onAdjust,
          onSelectGroup: (id) => setState(() => _groupId = id),
        ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.view,
    required this.groupId,
    required this.extras,
    required this.onSelectGroup,
    this.onReport,
    this.onReportAnywhere,
    this.onReset,
    this.onAdjust,
  });

  final MemberProfileView view;
  final String? groupId;
  final MemberProfileExtras extras;
  final Future<void> Function(String groupId)? onReport;
  final VoidCallback? onReportAnywhere;
  final VoidCallback? onReset;
  final void Function(int points, int pages, int? streak, int? readingPage)?
  onAdjust;
  final void Function(String groupId)? onSelectGroup;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final shared = groupId;
    final report = shared == null ? null : onReport;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      // The avatar frame's gold glow (22 px blur) needs room above the head;
      // a 6 px inset clipped the top of the ring at the viewport edge.
      padding: const EdgeInsetsDirectional.fromSTEB(16, 28, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Head(view: view, l10n: l10n),
          const SizedBox(height: 14),
          _HeadlineStats(view: view, l10n: l10n, t: t),
          const SizedBox(height: 10),
          _RowsCard(
            children: [
              _ProfileRow(
                icon: Lu.trophy,
                title: l10n.ranking,
                value: '${extras.place ?? view.rank}',
              ),
              if (extras.boardPoints != null)
                _ProfileRow(
                  icon: Lu.star,
                  title: l10n.boardPointsLabel,
                  value: '${extras.boardPoints}',
                ),
              _ProfileRow(
                icon: view.streakFrozen ? Lu.snowflake : Lu.flame,
                title: l10n.profileStreakLabel,
                value: view.streak == null
                    ? '—'
                    : l10n.streakCountShort(view.streak!),
              ),
              if (view.role != null)
                _ProfileRow(
                  icon: Lu.shield,
                  title: l10n.profileRoleLabel,
                  value: _roleText(l10n, view.role),
                ),
              if (view.currentGroup != null)
                _ProfileRow(
                  icon: Lu.users,
                  title: l10n.profileGroupLabel,
                  value: view.currentGroup!.name,
                ),
              _ProfileRow(
                icon: Lu.calendar,
                title: l10n.profileJoinedLabel,
                value: view.joinedText,
                last: true,
              ),
            ],
          ),
          if (view.badges.isNotEmpty) ...[
            const SizedBox(height: 18),
            _SectionTitle(l10n.profileBadgesLabel, t: t),
            const SizedBox(height: 8),
            _EarnedBadgesGrid(badges: view.badges, l10n: l10n, t: t),
          ],
          if (view.week.isNotEmpty) ...[
            const SizedBox(height: 18),
            _SectionTitle(l10n.profileWeekLabel, t: t),
            const SizedBox(height: 8),
            _Week(view: view, l10n: l10n, t: t),
          ],
          if (view.showsSharedGroups) ...[
            const SizedBox(height: 18),
            _SectionTitle(l10n.profileSharedGroupsLabel, t: t),
            const SizedBox(height: 8),
            _SharedGroups(
              groups: view.sharedGroups,
              currentGroupId: groupId,
              onSelect: onSelectGroup,
            ),
          ],
          if (extras.onFullStatistics != null) ...[
            const SizedBox(height: 16),
            KhatwaButton(
              label: l10n.myFullStatistics,
              icon: Lu.trendingUp,
              kind: KhatwaButtonKind.soft,
              expand: true,
              onPressed: extras.onFullStatistics,
            ),
          ],
          if (report != null && view.canReport) ...[
            const SizedBox(height: 12),
            KhatwaButton(
              label: l10n.reportMemberAction,
              icon: Lu.flag,
              kind: KhatwaButtonKind.soft,
              foreground: t.danger,
              background: isDark
                  ? KhatwaColors.dangerSoftDark
                  : KhatwaColors.dangerSoft,
              expand: true,
              onPressed: () => unawaited(report(shared!)),
            ),
          ],
          if (onReportAnywhere != null && !view.isSelf) ...[
            const SizedBox(height: 12),
            KhatwaButton(
              label: l10n.reportMemberAction,
              icon: Lu.flag,
              kind: KhatwaButtonKind.soft,
              foreground: t.danger,
              background: isDark
                  ? KhatwaColors.dangerSoftDark
                  : KhatwaColors.dangerSoft,
              expand: true,
              onPressed: onReportAnywhere,
            ),
          ],
          if (onReset != null || onAdjust != null) ...[
            const SizedBox(height: 18),
            _SectionTitle(l10n.memberAdminActions, t: t),
            const SizedBox(height: 8),
            RowsCard(
              children: [
                if (onReset != null)
                  SettingRow(
                    icon: Lu.history,
                    title: l10n.memberResetPointsAndPages,
                    danger: true,
                    showChevron: true,
                    onTap: onReset,
                  ),
                if (onAdjust != null)
                  SettingRow(
                    icon: Lu.slidersHorizontal,
                    title: l10n.memberAdjustPointsAndPages,
                    showChevron: true,
                    onTap: () => onAdjust!(
                      view.points,
                      view.pages,
                      view.streak,
                      view.readingPage,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String _roleText(AppLocalizations l10n, String? role) => switch (role) {
  'owner' => l10n.ownerRole,
  'admin' => l10n.supervisorRole,
  'member' => l10n.memberRole,
  _ => l10n.memberRole,
};

class _Head extends StatelessWidget {
  const _Head({required this.view, required this.l10n});

  final MemberProfileView view;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = isDark ? KhatwaColors.gold : KhatwaColors.gold;
    final color = GroupLook.colorsFor(null, view.userId).$1;
    return Column(
      children: [
        GestureDetector(
          onTap: () => unawaited(
            showAppImageViewer(
              context,
              url: view.avatarUrl,
              name: view.name,
              heroTag: 'member-${view.userId}',
            ),
          ),
          child: Hero(
            tag: 'member-${view.userId}',
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: gold, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: gold.withValues(alpha: 0.33),
                    blurRadius: 22,
                  ),
                ],
              ),
              child: KhatwaAvatar(
                name: view.name,
                backgroundColor: color,
                imageUrl: view.avatarUrl,
                size: 88,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: Text(
                view.isSelf ? '${view.name} ${l10n.youInParens}' : view.name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                  color: t.ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
            VerificationBadge(userId: view.userId, size: 21),
          ],
        ),
      ],
    );
  }
}

class _HeadlineStats extends StatelessWidget {
  const _HeadlineStats({
    required this.view,
    required this.l10n,
    required this.t,
  });

  final MemberProfileView view;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatCard(label: l10n.totalPointsLabel, value: view.points, t: t),
          const SizedBox(width: 8),
          _StatCard(label: l10n.pagesReadLabel, value: view.pages, t: t),
          const SizedBox(width: 8),
          _StatCard(
            label: l10n.profileKhatmahsLabel,
            value: view.khatmahs,
            t: t,
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.t});

  final String label;
  final int value;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 80),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.line),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$value',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: t.ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RowsCard extends StatelessWidget {
  const _RowsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Column(children: children),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    required this.icon,
    required this.title,
    required this.value,
    this.last = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: last
          ? null
          : BoxDecoration(
              border: Border(bottom: BorderSide(color: t.line)),
            ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: t.pri),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                color: t.ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: t.goldText,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {required this.t});

  final String text;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w800,
      color: t.pri,
      fontFamily: AppTheme.fontFamily,
    ),
  );
}

class _EarnedBadgesGrid extends StatelessWidget {
  const _EarnedBadgesGrid({
    required this.badges,
    required this.l10n,
    required this.t,
  });

  final List<EarnedBadgeData> badges;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final sorted = [...badges]
      ..sort((a, b) {
        final ai = KhatwaBadges.all.indexWhere((x) => x.id == a.badgeId);
        final bi = KhatwaBadges.all.indexWhere((x) => x.id == b.badgeId);
        return (ai < 0 ? 999 : ai).compareTo(bi < 0 ? 999 : bi);
      });
    final rows = <Widget>[];
    for (var i = 0; i < sorted.length; i += 3) {
      final slice = sorted.sublist(
        i,
        i + 3 > sorted.length ? sorted.length : i + 3,
      );
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + 3 < sorted.length ? 8 : 0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < 3; j++) ...[
                  if (j > 0) const SizedBox(width: 8),
                  Expanded(
                    child: j < slice.length
                        ? _EarnedBadgeCard(earned: slice[j], l10n: l10n, t: t)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Column(children: rows);
  }
}

class _EarnedBadgeCard extends StatelessWidget {
  const _EarnedBadgeCard({
    required this.earned,
    required this.l10n,
    required this.t,
  });

  final EarnedBadgeData earned;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final badge = KhatwaBadges.byId(earned.badgeId);
    final counter = earned.current
        ? l10n.profileBadgeCurrent
        : badge.repeatable
        ? l10n.profileBadgeCount(earned.count)
        : l10n.profileBadgeEarned;
    return KhatwaPressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showBadgeInfoDialog(context, badge: badge, earned: earned),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BadgeMedal(badge, size: 78),
              const SizedBox(height: 2),
              Text(
                badge.name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                  color: t.ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                counter,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: t.goldText,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({required this.view, required this.l10n, required this.t});

  final MemberProfileView view;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final todayKey = DamascusTime.dayKey(view.serverNow ?? DateTime.now());
    final labels = [
      l10n.saturday,
      l10n.sunday,
      l10n.monday,
      l10n.tuesday,
      l10n.wednesday,
      l10n.thursday,
      l10n.friday,
    ];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < view.week.length; i++)
          Expanded(
            child: _WeekDayCell(
              label: i < labels.length ? labels[i] : '',
              dot: view.week[i],
              todayKey: todayKey,
              isDark: isDark,
              t: t,
            ),
          ),
      ],
    );
  }
}

class _WeekDayCell extends StatelessWidget {
  const _WeekDayCell({
    required this.label,
    required this.dot,
    required this.todayKey,
    required this.isDark,
    required this.t,
  });

  final String label;
  final MemberWeekDot dot;
  final String todayKey;
  final bool isDark;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final isToday = dot.dayKey == todayKey;
    final isFuture = dot.dayKey.compareTo(todayKey) > 0;
    final done =
        dot.state == MemberDayState.completed ||
        dot.state == MemberDayState.frozen;
    final showToday = isToday && !done;
    final showMissed = !done && !showToday && !isFuture;
    final icon = done
        ? Lu.check
        : showToday
        ? Lu.clock
        : showMissed
        ? LucideIcons.x
        : null;
    final bg = done
        ? (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald)
        : showToday
        ? t.card
        : t.soft;
    final fg = done
        ? Colors.white
        : showToday
        ? t.goldText
        : t.muted;
    return Column(
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: showToday
                ? Border.all(color: KhatwaColors.gold, width: 2)
                : null,
          ),
          child: icon == null ? null : Icon(icon, size: 17, color: fg),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10,
            color: t.muted,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
  }
}

class _SharedGroups extends StatelessWidget {
  const _SharedGroups({
    required this.groups,
    this.currentGroupId,
    this.onSelect,
  });

  final List<MemberSharedGroup> groups;
  final String? currentGroupId;
  final void Function(String groupId)? onSelect;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return RowsCard(
      children: [
        for (final group in groups)
          InkWell(
            onTap: (onSelect == null || group.id == currentGroupId)
                ? null
                : () => onSelect!(group.id),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 11, 12, 11),
              child: Row(
                children: [
                  KhatwaGroupAvatar(
                    colors: GroupLook.colorsFor(group.cover, group.id),
                    icon: GroupLook.iconFor(
                      GroupLook.iconNameFor(group.iconName, group.id),
                    ),
                    pictureUrl: group.pictureUrl,
                    size: 44,
                    radius: 14,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.rowTitle(t.ink),
                    ),
                  ),
                  if (onSelect != null && group.id != currentGroupId)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      child: Icon(Lu.chevronLeft, size: 18, color: t.muted),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 6, 16, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KhatwaSkeleton.circle(size: 96),
          SizedBox(height: 12),
          KhatwaSkeleton.line(width: 160, height: 18),
          SizedBox(height: 16),
          KhatwaSkeleton(width: 320, height: 80, radius: 18),
          SizedBox(height: 10),
          KhatwaSkeleton(width: 320, height: 140, radius: 18),
        ],
      ),
    );
  }
}
