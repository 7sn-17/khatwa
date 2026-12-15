import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/countdown_label.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/models/member_profile_view.dart';
import 'package:khatwa/ui/widgets/app_image_viewer.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// Opens **the** member sheet — the one Ranking, a group's roster and the admin
/// lists all draw.
///
/// It reads `member_profile_summary` once, so the sheet never fans out into a
/// dozen calls and the same member cannot look different on different screens.
/// [groupId] is the group the caller is looking **from**: naming one adds that
/// group's own facts (role, streak, join date, the seven-day strip) and is what
/// the server checks membership against. Ranking passes none, and gets the
/// public-safe, app-wide profile.
///
/// [onEncourage] and [onReport] are supplied by the caller that already knows
/// the group's day (its settled «شجّعته» state, its nudge count). The sheet
/// decides **whether** to offer them, from the server's own capabilities; the
/// screen that owns the day decides what they do.
///
/// **Picking a shared group re-scopes the sheet.** The chips name the groups
/// the caller and the member both belong to; tapping one closes this sheet and
/// opens it again for that group, so its own role, streak, week, capabilities
/// and sanction history are read for that group alone. It is a loop rather than
/// a push, so the route stack never grows however many groups are picked.
Future<void> showMemberProfileSheet(
  BuildContext context, {
  required String userId,
  String? groupId,
  Future<void> Function(String groupId)? onEncourage,
  Future<void> Function(String groupId)? onReport,
}) async {
  var current = groupId;
  while (true) {
    final picked = await showKhatwaModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) => MemberProfileSheet(
        userId: userId,
        groupId: current,
        onEncourage: onEncourage,
        onReport: onReport,
        // The sheet closes itself with the chosen group; the loop re-opens it
        // there, so nothing is stacked on the sheet that closes.
        onSelectGroup: (id) => Navigator.of(sheetContext).pop(id),
      ),
    );
    if (picked == null || !context.mounted) return;
    current = picked;
  }
}

/// The unified member sheet.
class MemberProfileSheet extends ConsumerWidget {
  /// Creates the sheet.
  const MemberProfileSheet({
    required this.userId,
    this.groupId,
    this.onEncourage,
    this.onReport,
    this.onSelectGroup,
    super.key,
  });

  /// The member to show.
  final String userId;

  /// The group the caller is looking from, if any.
  final String? groupId;

  /// Encourages the member inside [groupId], when the caller can.
  final Future<void> Function(String groupId)? onEncourage;

  /// Opens the report flow for the member inside [groupId], when the caller
  /// can.
  final Future<void> Function(String groupId)? onReport;

  /// Picks a shared group to re-open the sheet in.
  final void Function(String groupId)? onSelectGroup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final profile = ref.watch(
      memberProfileProvider((userId: userId, groupId: groupId)),
    );
    return SafeArea(
      child: KhatwaLoadGate(
        value: profile,
        skeleton: const _SheetSkeleton(),
        errorTitle: l10n.profileLoadingFailed,
        onRetry: () => ref.invalidate(
          memberProfileProvider((userId: userId, groupId: groupId)),
        ),
        builder: (context, summary) => _Content(
          view: memberProfileView(summary),
          groupId: groupId,
          onEncourage: onEncourage,
          onReport: onReport,
          onSelectGroup: onSelectGroup,
        ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.view,
    required this.groupId,
    this.onEncourage,
    this.onReport,
    this.onSelectGroup,
  });

  final MemberProfileView view;
  final String? groupId;
  final Future<void> Function(String groupId)? onEncourage;
  final Future<void> Function(String groupId)? onReport;
  final void Function(String groupId)? onSelectGroup;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final shared = groupId;
    final encourage = shared == null ? null : onEncourage;
    final report = shared == null ? null : onReport;

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(20.w, 12.h, 20.w, 22.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _GrabHandle(),
          SizedBox(height: 12.h),
          _Head(view: view, l10n: l10n, t: t),
          SizedBox(height: 14.h),
          _HeadlineStats(view: view, l10n: l10n, t: t),
          SizedBox(height: 12.h),
          RowsCard(
            children: <Widget>[
              SettingRow(
                icon: Lu.flame,
                title: l10n.profileStreakLabel,
                value: view.streakText,
              ),
              SettingRow(
                icon: Lu.shield,
                title: l10n.profileRoleLabel,
                value: _roleText(l10n, view.role),
              ),
              SettingRow(
                icon: Lu.calendar,
                title: l10n.profileJoinedLabel,
                value: view.joinedText,
              ),
            ],
          ),
          if (view.week.isNotEmpty) ...<Widget>[
            SizedBox(height: 14.h),
            _Label(text: l10n.profileWeekLabel, t: t),
            SizedBox(height: 8.h),
            _Week(view: view, t: t),
          ],
          // The sanctions history, drawn only for the reach that may see it
          // (the member themselves, an app admin, or this group's admin). The
          // server already withheld it for everyone else, so this is a layout
          // decision, not a privacy one.
          if (view.canViewPenalties) ...<Widget>[
            SizedBox(height: 14.h),
            _Label(text: l10n.profileSanctionsLabel, t: t),
            SizedBox(height: 8.h),
            _Sanctions(view: view, l10n: l10n, t: t),
          ],
          if (view.showsSharedGroups) ...<Widget>[
            SizedBox(height: 14.h),
            _Label(text: l10n.profileSharedGroupsLabel, t: t),
            SizedBox(height: 8.h),
            _SharedGroups(groups: view.sharedGroups, onSelect: onSelectGroup),
          ],
          if (encourage != null || report != null) ...<Widget>[
            SizedBox(height: 16.h),
            Row(
              children: <Widget>[
                if (view.canNudge && encourage != null)
                  Expanded(
                    child: KhatwaButton(
                      label: l10n.encourage,
                      icon: Lu.heart,
                      onPressed: () => unawaited(encourage(shared!)),
                    ),
                  ),
                if (view.canNudge && encourage != null && view.canReport)
                  SizedBox(width: 9.w),
                if (view.canReport && report != null)
                  Expanded(
                    child: KhatwaButton(
                      label: l10n.report,
                      icon: Lu.flag,
                      kind: KhatwaButtonKind.soft,
                      onPressed: () => unawaited(report(shared!)),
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

/// The avatar, the name and the one line under it.
class _Head extends StatelessWidget {
  const _Head({required this.view, required this.l10n, required this.t});

  final MemberProfileView view;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final gold = Theme.of(context).brightness == Brightness.dark
        ? KhatwaColors.gold
        : KhatwaColors.gold;
    return Column(
      children: <Widget>[
        // The photo is the door to the viewer: tapping it shows the picture at
        // full size, the same viewer every other picture in the app uses.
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
            child: KhatwaAvatar(
              name: view.name,
              backgroundColor: t.pri,
              imageUrl: view.avatarUrl,
              size: 96,
              border: Border.all(color: gold, width: 3),
            ),
          ),
        ),
        SizedBox(height: 10.h),
        Text(
          view.isSelf ? '${view.name} ${l10n.youInParens}' : view.name,
          textAlign: TextAlign.center,
          style: KhatwaText.dialogTitle(t.ink),
        ),
        if (view.isSelf) ...<Widget>[
          SizedBox(height: 2.h),
          Text(l10n.profileSelfTitle, style: KhatwaText.rowSub(t.muted)),
        ],
      ],
    );
  }
}

/// The three numbers the sheet leads with — all the server's own.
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
        children: <Widget>[
          _StatCard(
            label: l10n.totalPointsLabel,
            value: '${view.points}',
            t: t,
          ),
          SizedBox(width: 8.w),
          _StatCard(label: l10n.pagesReadLabel, value: '${view.pages}', t: t),
          SizedBox(width: 8.w),
          _StatCard(
            label: l10n.profileKhatmahsLabel,
            value: '${view.khatmahs}',
            t: t,
          ),
        ],
      ),
    );
  }
}

/// One stat card. A **floor**, never a fixed height: a label that needs a
/// second line makes the card taller instead of spilling out of it (AGENTS.md).
class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.t});

  final String label;
  final String value;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 80.h),
        child: KhatwaCard(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                value,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w800,
                  color: t.ink,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: KhatwaText.meta(t.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The seven dots, oldest first.
class _Week extends StatelessWidget {
  const _Week({required this.view, required this.t});

  final MemberProfileView view;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (final dot in view.week)
          Expanded(
            child: Column(
              children: <Widget>[
                Container(
                  width: 30.w,
                  height: 30.w,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _dotColor(dot.state, context),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${dot.dayNumber}',
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: dot.state == MemberDayState.completed
                          ? Colors.white
                          : t.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Color _dotColor(MemberDayState state, BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (state) {
      MemberDayState.completed =>
        dark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
      MemberDayState.frozen =>
        dark ? KhatwaColors.freezeBlue : KhatwaColors.freezeBlue,
      MemberDayState.pending => t.soft,
      MemberDayState.none => t.soft,
    };
  }
}

/// The groups the two share. The tile is the app's own group tile, so a group
/// wears the face it wears everywhere else.
class _SharedGroups extends StatelessWidget {
  const _SharedGroups({required this.groups, this.onSelect});

  final List<MemberSharedGroup> groups;
  final void Function(String groupId)? onSelect;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final group in groups) ...<Widget>[
            if (group != groups.first) SizedBox(width: 8.w),
            InkWell(
              onTap: onSelect == null ? null : () => onSelect!(group.id),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: EdgeInsets.all(2.w),
                child: Row(
                  children: <Widget>[
                    KhatwaGroupAvatar(
                      colors: GroupLook.colorsFor(group.cover, group.id),
                      icon: GroupLook.iconFor(
                        GroupLook.iconNameFor(group.iconName, group.id),
                      ),
                      pictureUrl: group.pictureUrl,
                      size: 30,
                      radius: 10,
                    ),
                    SizedBox(width: 6.w),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: 120.w),
                      child: Text(
                        group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.rowTitle(t.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text, required this.t});

  final String text;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: KhatwaText.meta(t.muted));
}

class _GrabHandle extends StatelessWidget {
  const _GrabHandle();

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Center(
      child: Container(
        width: 44.w,
        height: 5.h,
        decoration: BoxDecoration(
          color: t.line,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

/// What the sheet shows while the one read is in flight — the shapes it will
/// replace, at roughly the same size, so nothing jumps.
class _SheetSkeleton extends StatelessWidget {
  const _SheetSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(20.w, 12.h, 20.w, 22.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const _GrabHandle(),
          SizedBox(height: 12.h),
          const KhatwaSkeleton.circle(size: 96),
          SizedBox(height: 12.h),
          const KhatwaSkeleton.line(width: 160, height: 18),
          SizedBox(height: 16.h),
          const KhatwaSkeleton(width: 320, height: 80, radius: 18),
          SizedBox(height: 12.h),
          const KhatwaSkeleton(width: 320, height: 120, radius: 18),
        ],
      ),
    );
  }
}

/// The sanctions history, or the honest "none" when the caller may see it and
/// there is nothing to show.
class _Sanctions extends StatelessWidget {
  const _Sanctions({required this.view, required this.l10n, required this.t});

  final MemberProfileView view;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    if (view.sanctions.isEmpty) {
      return KhatwaCard(
        child: Row(
          children: <Widget>[
            Icon(Lu.shield, size: 18, color: t.muted),
            SizedBox(width: 8.w),
            Expanded(
              child: Text(
                l10n.profileSanctionsEmpty,
                style: KhatwaText.meta(t.muted),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      children: <Widget>[
        for (var i = 0; i < view.sanctions.length; i++) ...<Widget>[
          if (i > 0) SizedBox(height: 8.h),
          _SanctionRow(
            sanction: view.sanctions[i],
            serverNow: view.serverNow,
            l10n: l10n,
            t: t,
          ),
        ],
      ],
    );
  }
}

/// One past decision: what it was, whether it still applies, and why.
class _SanctionRow extends StatelessWidget {
  const _SanctionRow({
    required this.sanction,
    required this.serverNow,
    required this.l10n,
    required this.t,
  });

  final MemberSanction sanction;

  /// The server's clock at the read, for the countdown.
  final DateTime? serverNow;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final statusText = switch (sanction.state) {
      'lifted' => l10n.penaltyStatusLifted,
      'expired' => l10n.penaltyStatusExpired,
      _ => l10n.penaltyStatusActive,
    };
    return KhatwaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.shield, size: 18, color: t.muted),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  _penaltyTypeLabel(l10n, sanction.type),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KhatwaText.rowTitle(t.ink),
                ),
              ),
              ValuePill(statusText),
            ],
          ),
          SizedBox(height: 6.h),
          Text(sanction.reason, style: KhatwaText.body(t.ink)),
          if (sanction.state == 'active' &&
              sanction.endsAt != null &&
              serverNow != null) ...<Widget>[
            SizedBox(height: 4.h),
            // The countdown is the server's — `serverNow` travelled with the
            // record — and the end date is the secondary detail.
            Text(
              sanctionCountdown(sanction.endsAt!, serverNow!, l10n),
              style: KhatwaText.rowSub(t.muted),
            ),
            Text(
              l10n.penaltyEndsAt(_shortDate(sanction.endsAt!)),
              style: KhatwaText.meta(t.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// The sanction type in the member's own language.
String _penaltyTypeLabel(AppLocalizations l10n, String type) => switch (type) {
  'mute' => l10n.penaltyMute,
  'points_deduction' => l10n.penaltyPoints,
  'pages_reset' => l10n.penaltyPages,
  'streak_reset' => l10n.penaltyStreak,
  'group_ban' => l10n.penaltyGroupBan,
  'app_ban' => l10n.penaltyScopeApp,
  'suspend' => l10n.penaltyScopeApp,
  _ => l10n.penaltyWarning,
};

/// `yyyy-MM-dd` in the device's own locale-neutral form — a calendar date, not
/// a clock, so the twelve-hour rule does not apply.
String _shortDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// The role in the member's own language, or «—» when no group was named.
String _roleText(AppLocalizations l10n, String? role) => switch (role) {
  'owner' => l10n.ownerRole,
  'admin' => l10n.supervisorRole,
  'member' => l10n.memberRole,
  _ => '—',
};
