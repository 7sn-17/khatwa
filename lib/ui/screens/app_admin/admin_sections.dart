import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/clock_label.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/admin_limit_request.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/logic/providers/verification_badge_provider.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/screens/app_admin/admin_widgets.dart';
import 'package:khatwa/ui/screens/member/member_profile_screen.dart';
import 'package:khatwa/ui/widgets/design/fit_name.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/member_adjust_sheet.dart';
import 'package:khatwa/ui/widgets/member_reset_sheet.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The member ceiling the server allows (groups_max_members_check), so the
/// dashboard's stepper and the column agree by construction.
const int kMaxGroupMembers = 300;

/// The ink on the emerald primary button in dark mode (the light emerald is
/// bright, so white would sit at ~2:1); light mode uses plain white.
const Color _darkOnPri = Color(0xFF07332B);

/// The dashboard's five sections.
///
/// Each one reads only its own provider, so opening the dashboard loads nothing
/// but the pending count; a section's data is read when the section is first
/// shown, and revisiting it in the same session reuses what was loaded — a
/// manual refresh is the way to re-read (spec §12).

/// One sentence for a refused write: the server's code, said plainly.
String adminErrorText(AppLocalizations l10n, GroupError error) =>
    switch (error) {
      GroupError.notAppAdmin => l10n.appAdminErrorNotAdmin,
      GroupError.limitBelowMembers => l10n.adminDashLimitBelowMembers,
      GroupError.invalidLimit => l10n.adminDashLimitRange,
      GroupError.groupNotFound => l10n.adminDashGroupGone,
      GroupError.userNotFound => l10n.adminDashUserGone,
      GroupError.cannotBanSelf => l10n.adminDashCannotBanSelf,
      GroupError.cannotBanAppAdmin => l10n.adminDashCannotBanAppAdmin,
      GroupError.cannotWarnSelf => l10n.adminDashWarnSelf,
      GroupError.cannotWarnAppAdmin => l10n.adminDashWarnAppAdmin,
      GroupError.offline => l10n.errorOffline,
      GroupError.cannotDeleteSelf => l10n.adminDashCannotDeleteSelf,
      GroupError.cannotDeleteAppAdmin => l10n.adminDashCannotDeleteAppAdmin,
      GroupError.reasonRequired => l10n.appAdminErrorReason,
      GroupError.requestNotPending => l10n.adminDashDecidedStale,
      GroupError.requestNotFound => l10n.appAdminErrorNotFound,
      GroupError.messageTooLong => l10n.appAdminErrorMessage,
      GroupError.titleRequired => l10n.adminDashTitleRequired,
      GroupError.bodyRequired => l10n.adminDashBodyRequired,
      GroupError.textTooLong => l10n.adminDashTitleTooLong,
      GroupError.bodyTooLong => l10n.adminDashTextTooLong,
      GroupError.invalidChannel => l10n.adminDashInvalidChannel,
      _ => l10n.errorGeneric,
    };

/// A sheet's common chrome: the app's rounded sheet with a header.
Future<T?> showAdminSheet<T>(
  BuildContext context, {
  required String title,
  required Widget child,
}) => showKhatwaModalBottomSheet<T>(
  context: context,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
  ),
  builder: (context) => Padding(
    padding: EdgeInsetsDirectional.fromSTEB(
      20,
      10,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 26,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AdminSheetHeader(title: title),
          const SizedBox(height: 4),
          child,
        ],
      ),
    ),
  ),
);

/// «الإحصائيات» — the headline numbers in a clear hierarchy, plus the pending
/// requests row when there is one.
class AdminStatsSection extends ConsumerWidget {
  /// Creates the section.
  const AdminStatsSection({required this.onOpenRequests, super.key});

  /// Switches the dashboard to the requests section.
  final VoidCallback onOpenRequests;

  String _updatedLabel(
    BuildContext context,
    AppLocalizations l10n,
    DateTime updatedAt,
  ) {
    final wall = DamascusTime.wall(updatedAt);
    final hhmm =
        '${wall.hour.toString().padLeft(2, '0')}:'
        '${wall.minute.toString().padLeft(2, '0')}';
    final date = MaterialLocalizations.of(context).formatShortDate(wall);
    return l10n.adminDashUpdatedAt('$date • ${clockLabel(hhmm, l10n)}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final stats = ref.watch(appAdminStatsProvider);
    final pending = ref.watch(appAdminPendingCountProvider).value ?? 0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        KhatwaSpace.page,
        6,
        KhatwaSpace.page,
        KhatwaSpace.subBottom,
      ),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.adminDashStats,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    l10n.adminDashStatsSummary,
                    softWrap: true,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12.5,
                      height: 1.4,
                      color: t.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Tooltip(
              message: l10n.adminDashRefresh,
              child: Material(
                color: t.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: t.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => ref.invalidate(appAdminStatsProvider),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(LucideIcons.refreshCw, size: 18, color: t.ink),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        stats.when(
          loading: () => const AdminLoading(),
          error: (_, _) => AdminNotice(
            message: l10n.adminDashLoadFailed,
            icon: LucideIcons.circleAlert,
            onRetry: () => ref.invalidate(appAdminStatsProvider),
          ),
          data: (value) {
            if (value == null) {
              return AdminNotice(
                message: l10n.adminDashLoadFailed,
                onRetry: () => ref.invalidate(appAdminStatsProvider),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AdminStatCard(
                  label: l10n.adminDashKhatmahs,
                  value: '${value.completedKhatmahs}',
                  icon: LucideIcons.trophy,
                  hero: true,
                ),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: AdminStatCard(
                          label: l10n.adminDashUsers,
                          value: '${value.totalUsers}',
                          icon: LucideIcons.users,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AdminStatCard(
                          label: l10n.adminDashGroups,
                          value: '${value.totalGroups}',
                          icon: LucideIcons.usersRound,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AdminStatCard(
                  label: l10n.adminDashPages,
                  value: '${value.totalPages}',
                  icon: LucideIcons.bookOpen,
                  wide: true,
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(LucideIcons.clock, size: 13, color: t.muted),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        _updatedLabel(context, l10n, value.updatedAt),
                        softWrap: true,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 11.5,
                          height: 1.4,
                          color: t.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        if (pending > 0) ...<Widget>[
          const SizedBox(height: 14),
          Material(
            color: t.goldSoft,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onOpenRequests,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: t.gold.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        LucideIcons.circleAlert,
                        size: 18,
                        color: t.goldText,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.adminDashPendingRow(pending),
                        softWrap: true,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 13,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                          color: t.goldText,
                          fontFeatures: kAdminTabular,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(LucideIcons.chevronLeft, size: 18, color: t.goldText),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// «المجموعات» — search, list/grid, and one card per group.
class AdminGroupsSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const AdminGroupsSection({super.key});

  @override
  ConsumerState<AdminGroupsSection> createState() => _AdminGroupsSectionState();
}

class _AdminGroupsSectionState extends ConsumerState<AdminGroupsSection> {
  final ScrollController _scroll = ScrollController();
  AdminListMode _mode = AdminListMode.list;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 400) {
      // Ignored while a page is already in flight, so a fast scroll cannot
      // double-load.
      unawaited(ref.read(appAdminGroupsProvider.notifier).loadMore());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(appAdminGroupsProvider);
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KhatwaSpace.page,
            2,
            KhatwaSpace.page,
            10,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: AdminSearchField(
                  hint: l10n.adminDashSearchGroups,
                  onChanged: (value) =>
                      ref.read(appAdminGroupsProvider.notifier).search(value),
                ),
              ),
              const SizedBox(width: 10),
              AdminViewToggle(
                mode: _mode,
                onChanged: (mode) => setState(() => _mode = mode),
              ),
            ],
          ),
        ),
        Expanded(
          child: state.when(
            loading: () => const AdminLoading(),
            error: (_, _) => AdminNotice(
              message: l10n.adminDashLoadFailed,
              icon: LucideIcons.circleAlert,
              onRetry: () =>
                  ref.read(appAdminGroupsProvider.notifier).refresh(),
            ),
            data: (page) {
              if (page.items.isEmpty) {
                return AdminNotice(
                  message: page.search.isEmpty
                      ? l10n.adminDashNoGroups
                      : l10n.adminDashNoResults,
                  icon: LucideIcons.usersRound,
                );
              }
              final footer = AdminListFooter(loading: page.loadingMore);
              if (_mode == AdminListMode.list) {
                return ListView.separated(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(
                    KhatwaSpace.page,
                    0,
                    KhatwaSpace.page,
                    KhatwaSpace.subBottom,
                  ),
                  itemCount: page.items.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    if (index == page.items.length) return footer;
                    final row = page.items[index];
                    return AdminGroupCard(
                      row: row,
                      onTap: () => _openGroup(row),
                    );
                  },
                );
              }
              final columns = MediaQuery.sizeOf(context).width > 620 ? 3 : 2;
              return GridView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  KhatwaSpace.page,
                  0,
                  KhatwaSpace.page,
                  KhatwaSpace.subBottom,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 188,
                ),
                itemCount: page.items.length,
                itemBuilder: (context, index) {
                  final row = page.items[index];
                  return AdminGroupCard(
                    row: row,
                    compact: true,
                    onTap: () => _openGroup(row),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  void _openGroup(AdminGroupRow row) {
    unawaited(
      showAdminSheet<void>(
        context,
        title: row.name,
        child: AdminGroupSheet(row: row),
      ),
    );
  }
}

/// One group card: identity, its owner, members against the ceiling, its wird.
class AdminGroupCard extends StatelessWidget {
  /// Creates a card.
  const AdminGroupCard({
    required this.row,
    required this.onTap,
    this.compact = false,
    super.key,
  });

  /// The group.
  final AdminGroupRow row;

  /// Opens the group's admin view.
  final VoidCallback onTap;

  /// Whether this is a grid card (stacked, one line less).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final ratio = row.maxMembers == 0
        ? 0.0
        : (row.memberCount / row.maxMembers).clamp(0.0, 1.0);
    return Material(
      color: t.card,
      borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            border: Border.all(color: t.line),
            borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _GroupAvatar(row: row),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: compact ? 13.5 : 14.5,
                            fontWeight: FontWeight.w700,
                            color: t.ink,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '${l10n.adminDashSupervisor}: ${row.adminName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 11.5,
                            color: t.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AdminBadge(
                    label: row.isPublic
                        ? l10n.adminDashPublic
                        : l10n.adminDashPrivate,
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Text(
                l10n.adminDashMembersOf(row.memberCount, row.maxMembers),
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12,
                  color: t.muted,
                  fontFeatures: kAdminTabular,
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
                child: Container(
                  height: 6,
                  color: t.soft,
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: ratio,
                    child: ColoredBox(color: row.isFull ? t.gold : t.pri),
                  ),
                ),
              ),
              const SizedBox(height: 9),
              Text(
                l10n.adminDashWird(row.pagesPerDay),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12,
                  color: t.ink,
                ),
              ),
              if (!compact) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  l10n.adminDashKhatmahRound(
                    row.khatmahNumber,
                    row.currentGroupPage,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 11.5,
                    color: t.muted,
                    fontFeatures: kAdminTabular,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupAvatar extends StatelessWidget {
  const _GroupAvatar({required this.row});

  final AdminGroupRow row;

  @override
  Widget build(BuildContext context) => KhatwaGroupAvatar(
    // The admin list carries the group's own look, so its tile matches the one
    // the members see instead of a generic glyph.
    colors: GroupLook.colorsFor(row.cover, row.id),
    icon: GroupLook.iconFor(row.iconName ?? ''),
    pictureUrl: row.pictureUrl,
    size: 40,
    radius: 12,
    iconSize: 19,
  );
}

/// The group's admin view: the facts, and the three powers it has.
class AdminGroupSheet extends ConsumerStatefulWidget {
  /// Creates the sheet body.
  const AdminGroupSheet({required this.row, super.key});

  /// The group.
  final AdminGroupRow row;

  @override
  ConsumerState<AdminGroupSheet> createState() => _AdminGroupSheetState();
}

class _AdminGroupSheetState extends ConsumerState<AdminGroupSheet> {
  bool _busy = false;

  AdminGroupRow get _row => widget.row;

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaConfirm(
      context,
      icon: LucideIcons.trash,
      title: l10n.adminDashDeleteTitle(_row.name),
      message: l10n.adminDashDeleteBody,
      confirmLabel: l10n.adminDashDeleteConfirm,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
      danger: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(appAdminRepositoryProvider).deleteGroup(_row.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      KhatwaToast.show(
        context,
        title: adminErrorText(l10n, error.error),
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    ref
        .read(appAdminGroupsProvider.notifier)
        .replaceGroup(_row.id, removed: true);
    ref
      ..invalidate(appAdminStatsProvider)
      ..invalidate(appAdminPendingCountProvider);
    KhatwaToast.show(
      context,
      title: l10n.adminDashDeleted,
      type: ToastType.success,
    );
    Navigator.of(context).pop();
  }

  Future<void> _editLimit() async {
    final l10n = AppLocalizations.of(context);
    final updated = await showAdminSheet<({int memberCount, int maxMembers})>(
      context,
      title: l10n.adminDashLimitTitle,
      child: AdminLimitForm(row: _row),
    );
    if (updated == null || !mounted) return;
    ref
        .read(appAdminGroupsProvider.notifier)
        .replaceGroup(
          _row.id,
          row: _row.withLimit(
            maxMembers: updated.maxMembers,
            memberCount: updated.memberCount,
          ),
        );
    KhatwaToast.show(
      context,
      title: l10n.adminDashLimitSaved,
      type: ToastType.success,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AdminFactRow(label: l10n.adminDashSupervisor, value: _row.adminName),
        AdminFactRow(
          label: l10n.adminDashMembersLabel,
          value: '${_row.memberCount} / ${_row.maxMembers}',
        ),
        AdminFactRow(
          label: l10n.adminDashWird(_row.pagesPerDay),
          value: l10n.adminDashKhatmahRound(
            _row.khatmahNumber,
            _row.currentGroupPage,
          ),
        ),
        AdminFactRow(
          label: l10n.adminDashPublic,
          value: _row.isPublic ? l10n.adminDashPublic : l10n.adminDashPrivate,
        ),
        const SizedBox(height: 16),
        KhatwaButton(
          label: l10n.adminDashOpenGroup,
          icon: LucideIcons.compass,
          kind: KhatwaButtonKind.soft,
          expand: true,
          onPressed: _busy
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AdminGroupViewScreen(row: _row),
                  ),
                ),
        ),
        const SizedBox(height: 10),
        KhatwaButton(
          label: l10n.adminDashEditLimit,
          icon: LucideIcons.slidersHorizontal,
          kind: KhatwaButtonKind.ghost,
          expand: true,
          onPressed: _busy ? null : _editLimit,
        ),
        const SizedBox(height: 10),
        KhatwaButton(
          label: l10n.adminDashDeleteGroup,
          icon: LucideIcons.trash,
          expand: true,
          background: t.danger,
          foreground: Colors.white,
          onPressed: _busy ? null : _delete,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// The limit stepper, inside a sheet. Returns the settled numbers.
class AdminLimitForm extends ConsumerStatefulWidget {
  /// Creates the form.
  const AdminLimitForm({required this.row, super.key});

  /// The group whose ceiling is being set.
  final AdminGroupRow row;

  @override
  ConsumerState<AdminLimitForm> createState() => _AdminLimitFormState();
}

class _AdminLimitFormState extends ConsumerState<AdminLimitForm> {
  late int _value = widget.row.maxMembers;
  bool _busy = false;
  String? _error;

  // The group's members always fit under its current cap (a join is refused at
  // the cap), so the floor is the current count, never below 2.
  int get _min => widget.row.memberCount < 2 ? 2 : widget.row.memberCount;

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    if (_value < _min) {
      setState(() => _error = l10n.adminDashLimitBelow);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final settled = await ref
          .read(appAdminRepositoryProvider)
          .setGroupLimit(groupId: widget.row.id, limit: _value);
      if (!mounted) return;
      Navigator.of(context).pop(settled);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = adminErrorText(l10n, error.error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.adminDashLimitBody(
            widget.row.maxMembers,
            widget.row.memberCount,
          ),
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 13,
            height: 1.8,
            color: t.muted,
          ),
        ),
        const SizedBox(height: 14),
        AdminStepper(
          value: _value,
          min: _min,
          max: kMaxGroupMembers,
          onChanged: (value) => setState(() {
            _value = value;
            _error = null;
          }),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              color: t.danger,
            ),
          ),
        ],
        const SizedBox(height: 16),
        KhatwaButton(
          label: l10n.adminDashLimitSave,
          expand: true,
          onPressed: _busy ? null : _save,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// The group as its members see it: identity, and the roster with its roles.
class AdminGroupViewScreen extends ConsumerWidget {
  /// Creates the screen.
  const AdminGroupViewScreen({required this.row, super.key});

  /// The group.
  final AdminGroupRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final members = ref.watch(appAdminGroupMembersProvider(row.id));
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          row.name,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: t.ink,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          KhatwaSpace.page,
          4,
          KhatwaSpace.page,
          KhatwaSpace.subBottom,
        ),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: <Color>[Color(0xFF0E4F45), Color(0xFF0A3A33)],
              ),
              borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.adminDashMembersOf(row.memberCount, row.maxMembers),
                  style: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF3FBF8),
                    fontFeatures: kAdminTabular,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.adminDashWird(row.pagesPerDay),
                  style: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12,
                    height: 1.7,
                    color: Color(0xFFB9D8CE),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.adminDashKhatmahRound(
                    row.khatmahNumber,
                    row.currentGroupPage,
                  ),
                  style: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 11.5,
                    height: 1.7,
                    color: Color(0xFFB9D8CE),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.adminDashMembersTitle(row.name),
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 8),
          members.when(
            loading: () => const AdminLoading(),
            error: (_, _) => AdminNotice(
              message: l10n.adminDashLoadFailed,
              onRetry: () =>
                  ref.invalidate(appAdminGroupMembersProvider(row.id)),
            ),
            data: (rows) => Column(
              children: <Widget>[
                for (final member in rows)
                  _RosterRow(
                    member: member,
                    onTap: () => _openAdminMemberProfile(
                      context,
                      ref,
                      userId: member.userId,
                      name: member.displayName,
                      groupId: row.id,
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

class _RosterRow extends StatelessWidget {
  const _RosterRow({required this.member, this.onTap});

  final AdminGroupMemberRow member;

  /// Opens this member's profile. Null draws the row as plain information.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final role = switch (member.role) {
      'owner' => l10n.adminDashRoleOwner,
      'admin' => l10n.adminDashRoleAdmin,
      _ => l10n.adminDashRoleMember,
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: <Widget>[
            Icon(
              member.role == 'member'
                  ? LucideIcons.users
                  : LucideIcons.shieldCheck,
              size: 17,
              color: member.role == 'member' ? t.muted : t.gold,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      member.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13,
                        color: t.ink,
                      ),
                    ),
                  ),
                  VerificationBadge(userId: member.userId, size: 15),
                ],
              ),
            ),
            if (member.isBanned) ...<Widget>[
              AdminBadge(
                label: l10n.adminDashBannedBadge,
                tone: AdminBadgeTone.danger,
              ),
              const SizedBox(width: 6),
            ],
            AdminBadge(
              label: role,
              tone: member.role == 'member'
                  ? AdminBadgeTone.neutral
                  : AdminBadgeTone.gold,
            ),
            const SizedBox(width: 8),
            Text(
              '${member.personalStreak}',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                color: t.muted,
                fontFeatures: kAdminTabular,
              ),
            ),
            const SizedBox(width: 3),
            Icon(
              member.streakFrozen ? LucideIcons.snowflake : LucideIcons.flame,
              size: 13,
              color: t.muted,
            ),
          ],
        ),
      ),
    );
  }
}

/// The reset, over the one form, for one member.
///
/// The app admin's reach is the whole app, so both scopes are offered; the
/// server is what refuses anyone else. Points and pages go together — one
/// counter, one action — so the write does both before it reports success.
/// After an accepted write the caches that could still show the old numbers are
/// re-read.
void _runMemberReset(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required String name,
  String? groupId,
}) {
  unawaited(
    resetMember(
      context,
      memberName: name,
      allowGlobal: true,
      groupId: groupId,
      write: ({required groupId, required scope, required reason}) async {
        final repo = ref.read(reportsRepositoryProvider);
        await repo.resetMemberPoints(
          groupId: groupId,
          userId: userId,
          scope: scope,
          reason: reason,
        );
        await repo.resetMemberPages(
          groupId: groupId,
          userId: userId,
          scope: scope,
          reason: reason,
        );
      },
      onDone: () {
        ref
          ..invalidate(appAdminUsersProvider)
          ..invalidate(appAdminStatsProvider);
        if (groupId != null) {
          ref.invalidate(appAdminGroupMembersProvider(groupId));
        }
      },
    ),
  );
}

/// Adjusts a member's lifetime points/pages (app admin only, global).
void _runMemberAdjust(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required String name,
  required int currentPoints,
  required int currentPages,
  String? groupId,
}) {
  unawaited(
    adjustMember(
      context,
      memberName: name,
      currentPoints: currentPoints,
      currentPages: currentPages,
      write:
          ({
            required pagesTarget,
            required pointsTarget,
            required autoPoints,
            required reason,
          }) async {
            await ref
                .read(reportsRepositoryProvider)
                .adjustMemberTotals(
                  userId: userId,
                  pagesTarget: pagesTarget,
                  pointsTarget: pointsTarget,
                  autoPoints: autoPoints,
                  reason: reason,
                );
          },
      onDone: () {
        ref
          ..invalidate(appAdminUsersProvider)
          ..invalidate(appAdminStatsProvider)
          ..invalidate(
            memberProfileProvider((userId: userId, groupId: groupId)),
          );
        if (groupId != null) {
          ref.invalidate(appAdminGroupMembersProvider(groupId));
        }
      },
    ),
  );
}

/// Opens a member's profile from an app-admin list, with the reset and
/// adjustment actions on it.
Future<void> _openAdminMemberProfile(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required String name,
  String? groupId,
}) => openMemberProfile(
  context,
  userId: userId,
  groupId: groupId,
  onReset: () => _runMemberReset(
    context,
    ref,
    userId: userId,
    name: name,
    groupId: groupId,
  ),
  onAdjust: (points, pages) => _runMemberAdjust(
    context,
    ref,
    userId: userId,
    name: name,
    currentPoints: points,
    currentPages: pages,
    groupId: groupId,
  ),
);

/// «المستخدمون» — newest activity first, compact rows that expand actions on
/// tap (one row at a time).
class AdminUsersSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const AdminUsersSection({super.key});

  @override
  ConsumerState<AdminUsersSection> createState() => _AdminUsersSectionState();
}

class _AdminUsersSectionState extends ConsumerState<AdminUsersSection> {
  final ScrollController _scroll = ScrollController();
  AdminListMode _mode = AdminListMode.list;
  String? _busyId;
  String? _expandedId;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 400) {
      unawaited(ref.read(appAdminUsersProvider.notifier).loadMore());
    }
  }

  Future<void> _setVerificationBadge(AdminUserRow user, String badge) async {
    if (user.isVerifiedOwner) return;
    final l10n = AppLocalizations.of(context);
    final next = user.verificationBadge == badge ? 'none' : badge;
    setState(() => _busyId = user.id);
    try {
      await ref
          .read(appAdminRepositoryProvider)
          .setVerificationBadge(user.id, next);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      KhatwaToast.show(
        context,
        title: adminErrorText(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busyId = null);
      KhatwaToast.show(
        context,
        title: l10n.adminDashBadgeFailed,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    ref
        .read(appAdminUsersProvider.notifier)
        .markVerificationBadge(user.id, next);
    ref.invalidate(verificationBadgesProvider);
    setState(() => _busyId = null);
    KhatwaToast.show(
      context,
      title: l10n.adminDashBadgeSaved,
      type: ToastType.success,
    );
  }

  Future<void> _toggleBan(AdminUserRow user) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaConfirm(
      context,
      icon: user.isBanned ? LucideIcons.undo2 : LucideIcons.ban,
      title: user.isBanned
          ? l10n.adminDashUnbanTitle(user.displayName)
          : l10n.adminDashBanTitle(user.displayName),
      message: user.isBanned ? l10n.adminDashUnbanBody : l10n.adminDashBanBody,
      confirmLabel: user.isBanned
          ? l10n.adminDashUnbanConfirm
          : l10n.adminDashBanConfirm,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
      danger: !user.isBanned,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = user.id);
    try {
      final repo = ref.read(appAdminRepositoryProvider);
      if (user.isBanned) {
        await repo.unbanPhoneAndIp(user.id);
      } else {
        await repo.banPhoneAndIp(user.id);
      }
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      KhatwaToast.show(
        context,
        title: adminErrorText(l10n, error.error),
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    ref
        .read(appAdminUsersProvider.notifier)
        .markBanned(user.id, !user.isBanned);
    setState(() => _busyId = null);
    KhatwaToast.show(
      context,
      title: user.isBanned
          ? l10n.adminDashUnbannedToast
          : l10n.adminDashBannedToast,
      type: ToastType.success,
    );
  }

  /// Opens this member's profile — the app's one profile screen — with the two
  /// app-admin decisions on it.
  ///
  /// The card's own facts stay on the card; the screen reads the member's real
  /// numbers (`member_profile_summary`) and carries the reset actions, so an
  /// admin acts on the member they are looking at instead of somewhere else.
  /// Resetting your own account is not offered: it is not a management action.
  Future<void> _viewProfile(AdminUserRow user, {required bool isMe}) =>
      openMemberProfile(
        context,
        userId: user.id,
        // Resetting/adjusting your own account is not offered: it is not a
        // management action.
        onReset: isMe
            ? null
            : () => _runMemberReset(
                context,
                ref,
                userId: user.id,
                name: user.displayName,
              ),
        onAdjust: isMe
            ? null
            : (points, pages) => _runMemberAdjust(
                context,
                ref,
                userId: user.id,
                name: user.displayName,
                currentPoints: points,
                currentPages: pages,
              ),
      );

  /// Warns this user with a text the app admin writes.
  ///
  /// The sheet owns the write so it can keep the text and say one clean
  /// sentence when the server refuses; on success the card itself does not
  /// change, so nothing is refetched.
  Future<void> _warn(AdminUserRow user) async {
    final l10n = AppLocalizations.of(context);
    final sent = await showKhatwaModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _WarnUserSheet(user: user),
    );
    if (sent != true || !mounted) return;
    KhatwaToast.show(
      context,
      title: l10n.adminDashWarnSent,
      type: ToastType.success,
    );
  }

  /// Deletes this account for good, after the strongest confirmation the panel
  /// has.
  ///
  /// The card goes quiet while the server answers — data first, then the auth
  /// user, both behind the app-admin guard — and the row is dropped from the
  /// list on success. Nothing is claimed before the server has answered.
  Future<void> _deleteAccount(AdminUserRow user) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaConfirm(
      context,
      icon: LucideIcons.trash2,
      title: l10n.adminDashDeleteUserTitle(user.displayName),
      message: l10n.adminDashDeleteUserBody,
      confirmLabel: l10n.adminDashDeleteUserConfirm,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
      danger: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = user.id);
    try {
      await ref.read(appAdminRepositoryProvider).deleteUser(user.id);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      KhatwaToast.show(
        context,
        title: adminErrorText(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busyId = null);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    ref.read(appAdminUsersProvider.notifier).markDeleted(user.id);
    setState(() {
      _busyId = null;
      if (_expandedId == user.id) _expandedId = null;
    });
    KhatwaToast.show(
      context,
      title: l10n.adminDashDeleteUserDone,
      type: ToastType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(appAdminUsersProvider);
    final myId = ref.watch(accountUserProvider)?.id;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KhatwaSpace.page,
            2,
            KhatwaSpace.page,
            10,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: AdminSearchField(
                  hint: l10n.adminDashSearchUsers,
                  onChanged: (value) {
                    if (_expandedId != null) setState(() => _expandedId = null);
                    unawaited(
                      ref.read(appAdminUsersProvider.notifier).search(value),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              AdminViewToggle(
                mode: _mode,
                onChanged: (mode) => setState(() => _mode = mode),
              ),
            ],
          ),
        ),
        Expanded(
          child: state.when(
            loading: () => const AdminLoading(),
            error: (_, _) => AdminNotice(
              message: l10n.adminDashLoadFailed,
              icon: LucideIcons.circleAlert,
              onRetry: () => ref.read(appAdminUsersProvider.notifier).refresh(),
            ),
            data: (page) {
              if (page.items.isEmpty) {
                return AdminNotice(
                  message: page.search.isEmpty
                      ? l10n.adminDashNoUsers
                      : l10n.adminDashNoResults,
                  icon: LucideIcons.users,
                );
              }
              final footer = AdminListFooter(loading: page.loadingMore);
              if (_mode == AdminListMode.grid) {
                final columns = MediaQuery.sizeOf(context).width > 620 ? 3 : 2;
                return GridView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(
                    KhatwaSpace.page,
                    0,
                    KhatwaSpace.page,
                    KhatwaSpace.subBottom,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    mainAxisExtent: 196,
                  ),
                  itemCount: page.items.length,
                  itemBuilder: (context, index) {
                    final user = page.items[index];
                    final isMe = user.id == myId;
                    return _UserCompactCard(
                      key: ValueKey<String>('grid_${user.id}'),
                      user: user,
                      isMe: isMe,
                      onTap: () => _viewProfile(user, isMe: isMe),
                    );
                  },
                );
              }
              return ListView.separated(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  KhatwaSpace.page,
                  0,
                  KhatwaSpace.page,
                  KhatwaSpace.subBottom,
                ),
                itemCount: page.items.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  if (index == page.items.length) return footer;
                  final user = page.items[index];
                  final expanded = _expandedId == user.id;
                  final isMe = user.id == myId;
                  return _UserCard(
                    key: ValueKey<String>(user.id),
                    user: user,
                    isMe: isMe,
                    busy: _busyId == user.id,
                    expanded: expanded,
                    onToggle: () =>
                        setState(() => _expandedId = expanded ? null : user.id),
                    onToggleBan: () => _toggleBan(user),
                    onDelete: () => _deleteAccount(user),
                    onViewProfile: () => _viewProfile(user, isMe: isMe),
                    onWarn: isMe || user.isAppAdmin ? null : () => _warn(user),
                    onSetBadge: (badge) => _setVerificationBadge(user, badge),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The effective tier for an admin-list row (gold owner wins over manual).
VerificationBadgeTier? adminUserBadgeTier(AdminUserRow user) {
  if (user.isVerifiedOwner) return VerificationBadgeTier.gold;
  return VerificationBadgeTier.tryParse(user.verificationBadge);
}

class _UserCompactCard extends StatelessWidget {
  const _UserCompactCard({
    required this.user,
    required this.isMe,
    required this.onTap,
    super.key,
  });

  final AdminUserRow user;
  final bool isMe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Material(
      color: t.card,
      borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: t.line),
            borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
          ),
          child: Column(
            children: <Widget>[
              KhatwaAvatar(
                name: user.displayName,
                backgroundColor: t.soft,
                foregroundColor: t.pri,
                imageUrl: user.avatarUrl,
                size: 42,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Flexible(
                    child: KhatwaFitName(
                      isMe
                          ? '${user.displayName} · ${l10n.adminDashYou}'
                          : user.displayName,
                      minEffectiveFontSize: 10,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: t.ink,
                      ),
                    ),
                  ),
                  if (adminUserBadgeTier(user) != null)
                    VerificationBadge(
                      userId: user.id,
                      tier: adminUserBadgeTier(user),
                      size: 15,
                    ),
                ],
              ),
              if (user.email != null && user.email!.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  user.email!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 10.5,
                    color: t.muted,
                  ),
                ),
              ],
              const SizedBox(height: 2),
              Text(
                l10n.adminDashJoinedAt(
                  '${user.createdAt.day}/${user.createdAt.month}/'
                  '${user.createdAt.year}',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 10,
                  color: t.muted,
                ),
              ),
              const Spacer(),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 5,
                runSpacing: 5,
                children: <Widget>[
                  AdminBadge(
                    label: l10n.adminDashGroupsCount(user.groupsCount),
                  ),
                  AdminBadge(label: l10n.adminDashPagesCount(user.pagesRead)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.isMe,
    required this.busy,
    required this.expanded,
    required this.onToggle,
    required this.onToggleBan,
    required this.onDelete,
    this.onViewProfile,
    this.onWarn,
    this.onSetBadge,
    super.key,
  });

  final AdminUserRow user;
  final bool isMe;
  final bool busy;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onToggleBan;

  /// Deletes this account, permanently. Never offered for the caller or another
  /// app admin: the server refuses both, so the control is not drawn either.
  final VoidCallback onDelete;

  /// Opens the read-only profile of this user. Null never happens (every row
  /// can be viewed), but the parameter is optional so the card stays usable
  /// without a handler in a preview or a test.
  final VoidCallback? onViewProfile;

  /// Warns this user. Null for the caller and for another app admin: the server
  /// refuses both, so the control is not drawn either.
  final VoidCallback? onWarn;

  /// Assigns or clears a manual gray/blue verification badge.
  final ValueChanged<String>? onSetBadge;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    // Never offered for the caller or another app admin: the server refuses
    // both, so the control is not drawn either.
    final canToggle = !isMe && !user.isAppAdmin;
    final actions = <Widget>[
      if (onViewProfile != null)
        AdminCardAction(
          label: l10n.adminDashViewProfile,
          icon: LucideIcons.user,
          onPressed: onViewProfile,
        ),
      if (onWarn != null)
        AdminCardAction(
          label: l10n.adminDashSendWarning,
          icon: LucideIcons.shield,
          onPressed: onWarn,
        ),
      if (canToggle)
        AdminCardAction(
          label: user.isBanned ? l10n.adminDashUnban : l10n.adminDashBan,
          icon: user.isBanned ? LucideIcons.undo2 : LucideIcons.ban,
          danger: !user.isBanned,
          busy: busy,
          onPressed: onToggleBan,
        ),
      if (canToggle)
        AdminCardAction(
          label: l10n.adminDashDeleteUser,
          icon: LucideIcons.trash2,
          danger: true,
          busy: busy,
          onPressed: onDelete,
        ),
    ];
    return Container(
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(
          color: expanded
              ? t.pri.withValues(alpha: t.isDark ? 0.55 : 0.35)
              : t.line,
        ),
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    KhatwaAvatar(
                      name: user.displayName,
                      backgroundColor: t.soft,
                      foregroundColor: t.pri,
                      imageUrl: user.avatarUrl,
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
                                child: KhatwaFitName(
                                  isMe
                                      ? '${user.displayName} · '
                                            '${l10n.adminDashYou}'
                                      : user.displayName,
                                  textAlign: TextAlign.start,
                                  minEffectiveFontSize: 11,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontFamily,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.3,
                                    color: t.ink,
                                  ),
                                ),
                              ),
                              if (adminUserBadgeTier(user) != null)
                                VerificationBadge(
                                  userId: user.id,
                                  tier: adminUserBadgeTier(user),
                                  size: 17,
                                ),
                            ],
                          ),
                          if (user.email != null &&
                              user.email!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              user.email!,
                              softWrap: true,
                              style: TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                fontSize: 11.5,
                                height: 1.35,
                                color: t.muted,
                              ),
                            ),
                          ],
                          const SizedBox(height: 2),
                          Text(
                            l10n.adminDashJoinedAt(
                              '${user.createdAt.day}/${user.createdAt.month}/'
                              '${user.createdAt.year}',
                            ),
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 11,
                              color: t.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: <Widget>[
                              AdminBadge(
                                label: l10n.adminDashGroupsCount(
                                  user.groupsCount,
                                ),
                              ),
                              AdminBadge(
                                label: l10n.adminDashPagesCount(user.pagesRead),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: reduce ? Duration.zero : KhatwaMotion.control,
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          LucideIcons.chevronDown,
                          size: 18,
                          color: t.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : KhatwaMotion.view,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(13, 0, 13, 13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Divider(height: 1, color: t.line),
                        const SizedBox(height: 12),
                        if (isMe || user.isAppAdmin) ...<Widget>[
                          Text(
                            isMe
                                ? l10n.adminDashYou
                                : l10n.adminDashAppAdminBadge,
                            softWrap: true,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 11.5,
                              color: t.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (onSetBadge != null) ...<Widget>[
                          _VerificationBadgeControls(
                            user: user,
                            busy: busy,
                            onChanged: onSetBadge!,
                          ),
                          const SizedBox(height: 10),
                        ],
                        Wrap(spacing: 8, runSpacing: 8, children: actions),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// The two manual verification toggles shown on an expanded admin user row.
///
/// Gold is owner-only and is not toggleable; a member carries at most one
/// manual badge (gray or blue), and tapping the selected one clears it.
class _VerificationBadgeControls extends StatelessWidget {
  const _VerificationBadgeControls({
    required this.user,
    required this.busy,
    required this.onChanged,
  });

  final AdminUserRow user;
  final bool busy;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    if (user.isVerifiedOwner) {
      return Row(
        children: <Widget>[
          const VerificationBadgeGlyph(
            tier: VerificationBadgeTier.gold,
            size: 18,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              l10n.adminDashBadgeGold,
              softWrap: true,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
          ),
        ],
      );
    }
    Widget chip({
      required String value,
      required String label,
      required IconData icon,
      required Color color,
      required Key key,
    }) {
      final selected = user.verificationBadge == value;
      return Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? color.withValues(alpha: 0.16) : t.soft,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: key,
            onTap: busy ? null : () => onChanged(value),
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 14, color: selected ? color : t.muted),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      softWrap: true,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 11.5,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected ? t.ink : t.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          l10n.adminDashVerificationTitle,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: t.muted,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            chip(
              key: ValueKey<String>('badge_gray_${user.id}'),
              value: 'gray',
              label: l10n.adminDashBadgeGray,
              icon: LucideIcons.shield,
              color: t.muted,
            ),
            chip(
              key: ValueKey<String>('badge_blue_${user.id}'),
              value: 'blue',
              label: l10n.adminDashBadgeBlue,
              icon: LucideIcons.badgeCheck,
              color: KhatwaColors.info,
            ),
          ],
        ),
      ],
    );
  }
}

/// «طلبات زيادة الأعضاء» — every request, filtered on the client.
class AdminRequestsSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const AdminRequestsSection({super.key});

  @override
  ConsumerState<AdminRequestsSection> createState() =>
      _AdminRequestsSectionState();
}

class _AdminRequestsSectionState extends ConsumerState<AdminRequestsSection> {
  final ScrollController _scroll = ScrollController();
  AdminListMode _mode = AdminListMode.list;
  AdminRequestFilter _filter = AdminRequestFilter.all;
  String _search = '';

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<AdminLimitRequest> _visible(List<AdminLimitRequest> rows) {
    final needle = _search.trim();
    final filtered =
        <AdminLimitRequest>[
          for (final row in rows)
            if (_filter == AdminRequestFilter.all ||
                (_filter == AdminRequestFilter.pending &&
                    row.status == 'pending') ||
                (_filter == AdminRequestFilter.decided &&
                    row.status != 'pending'))
              if (needle.isEmpty ||
                  row.groupName.contains(needle) ||
                  row.adminName.contains(needle))
                row,
        ]..sort((a, b) {
          final aPending = a.status == 'pending';
          final bPending = b.status == 'pending';
          if (aPending != bPending) return aPending ? -1 : 1;
          return (a.dayOffset * 1440 + a.minutesAgo).compareTo(
            b.dayOffset * 1440 + b.minutesAgo,
          );
        });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(appAdminRequestsProvider);
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KhatwaSpace.page,
            2,
            KhatwaSpace.page,
            8,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: AdminSearchField(
                  hint: l10n.adminDashSearchRequests,
                  onChanged: (value) => setState(() => _search = value),
                ),
              ),
              const SizedBox(width: 10),
              AdminViewToggle(
                mode: _mode,
                onChanged: (mode) => setState(() => _mode = mode),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KhatwaSpace.page,
            0,
            KhatwaSpace.page,
            8,
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final filter in AdminRequestFilter.values)
                _FilterChip(
                  label: switch (filter) {
                    AdminRequestFilter.all => l10n.adminDashFilterAll,
                    AdminRequestFilter.pending => l10n.adminDashFilterPending,
                    AdminRequestFilter.decided => l10n.adminDashFilterDecided,
                  },
                  selected: _filter == filter,
                  onTap: () => setState(() => _filter = filter),
                ),
            ],
          ),
        ),
        Expanded(
          child: state.when(
            loading: () => const AdminLoading(),
            error: (_, _) => AdminNotice(
              message: l10n.adminDashLoadFailed,
              icon: LucideIcons.circleAlert,
              onRetry: () => ref.invalidate(appAdminRequestsProvider),
            ),
            data: (rows) {
              final visible = _visible(rows);
              if (visible.isEmpty) {
                return AdminNotice(
                  message: l10n.adminDashNoRequests,
                  icon: LucideIcons.circleCheck,
                );
              }
              if (_mode == AdminListMode.grid) {
                final columns = MediaQuery.sizeOf(context).width > 620 ? 3 : 2;
                return GridView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(
                    KhatwaSpace.page,
                    0,
                    KhatwaSpace.page,
                    KhatwaSpace.subBottom,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    mainAxisExtent: 214,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, index) => _RequestCard(
                    request: visible[index],
                    compact: true,
                    onTap: () => _open(visible[index]),
                  ),
                );
              }
              return ListView.separated(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  KhatwaSpace.page,
                  0,
                  KhatwaSpace.page,
                  KhatwaSpace.subBottom,
                ),
                itemCount: visible.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _RequestCard(
                  request: visible[index],
                  onTap: () => _open(visible[index]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _open(AdminLimitRequest request) {
    unawaited(
      showAdminSheet<void>(
        context,
        title: request.groupName,
        child: AdminRequestSheet(request: request),
      ),
    );
  }
}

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
    final t = KhatwaTokens.of(context);
    return Material(
      color: selected ? t.pri : t.card,
      borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: selected ? t.pri : t.line),
            borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : t.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// The «كم مضى» label, against the server's Damascus facts.
String adminAgoText(AppLocalizations l10n, AdminLimitRequest request) {
  if (request.dayOffset <= 0) {
    return l10n.adminDashAgoMinutes(request.minutesAgo);
  }
  if (request.dayOffset == 1) return l10n.adminDashAgoYesterday;
  return l10n.adminDashAgoDays(request.dayOffset);
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.onTap,
    this.compact = false,
  });

  final AdminLimitRequest request;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final pending = request.status == 'pending';
    return Material(
      color: t.card,
      borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            border: Border.all(color: t.line),
            borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      request.groupName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: compact ? 13.5 : 14.5,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AdminBadge(
                    label: switch (request.status) {
                      'pending' => l10n.adminDashFilterPending,
                      'approved' => l10n.appAdminStatusApproved,
                      _ => l10n.appAdminStatusRejected,
                    },
                    tone: switch (request.status) {
                      'pending' => AdminBadgeTone.gold,
                      'approved' => AdminBadgeTone.ok,
                      _ => AdminBadgeTone.danger,
                    },
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${l10n.adminDashSupervisor}: ${request.adminName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 11.5,
                  color: t.muted,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.adminDashMembersOf(
                  request.memberCount,
                  request.currentLimit,
                ),
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12,
                  color: t.ink,
                  fontFeatures: kAdminTabular,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                l10n.adminDashReqRequested(request.requestedLimit),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12,
                  color: t.muted,
                  fontFeatures: kAdminTabular,
                ),
              ),
              if (!pending &&
                  request.status == 'rejected' &&
                  (request.message ?? '').isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '${l10n.adminDashReasonLabel}: ${request.message}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 11.5,
                    height: 1.7,
                    color: t.muted,
                  ),
                ),
              ],
              if (!compact) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  adminAgoText(l10n, request),
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 11,
                    color: t.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One request's decision: the new limit and its preview, or the refusal.
class AdminRequestSheet extends ConsumerStatefulWidget {
  /// Creates the sheet body.
  const AdminRequestSheet({required this.request, super.key});

  /// The request.
  final AdminLimitRequest request;

  @override
  ConsumerState<AdminRequestSheet> createState() => _AdminRequestSheetState();
}

class _AdminRequestSheetState extends ConsumerState<AdminRequestSheet> {
  // A request always asks for more than the current cap, so the floor keeps
  // the stepper legal even for a request that cannot be granted inside 50.
  late int _limit = widget.request.requestedLimit < _minLimit
      ? _minLimit
      : widget.request.requestedLimit;
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  AdminLimitRequest get _request => widget.request;

  bool get _isPending => _request.status == 'pending';

  /// An approval must be above the current cap (this is an increase), and the
  /// group's members always fit under its cap, so that also keeps it above the
  /// member count.
  int get _minLimit => _request.currentLimit + 1;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _decide({required bool approve}) async {
    final l10n = AppLocalizations.of(context);
    final message = _reason.text.trim();
    if (!approve && message.isEmpty) {
      setState(() => _error = l10n.adminDashRejectHint);
      return;
    }
    if (approve && _limit <= _request.currentLimit) {
      setState(() => _error = l10n.adminDashLimitBelow);
      return;
    }

    final confirmed = await showKhatwaConfirm(
      context,
      icon: approve ? LucideIcons.circleCheck : LucideIcons.x,
      title: approve
          ? l10n.adminDashApproveTitle(_request.groupName)
          : l10n.appAdminRejectTitle,
      message: approve
          ? l10n.adminDashApproveBody(_limit)
          : l10n.adminDashRejectHint,
      confirmLabel: approve
          ? l10n.adminDashApproveConfirm
          : l10n.adminDashRejectSend,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
      danger: !approve,
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(appAdminRepositoryProvider)
          .reviewLimitRequest(
            requestId: _request.id,
            status: approve ? 'approved' : 'rejected',
            finalLimit: approve ? _limit : null,
            message: approve ? (message.isEmpty ? null : message) : message,
          );
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = adminErrorText(l10n, error.error);
      });
      // A stale card is refreshed to the truth rather than left claiming it is
      // still pending.
      if (error.error == GroupError.requestNotPending ||
          error.error == GroupError.requestNotFound) {
        ref
          ..invalidate(appAdminRequestsProvider)
          ..invalidate(appAdminPendingCountProvider);
      }
      return;
    }
    if (!mounted) return;
    ref
      ..invalidate(appAdminRequestsProvider)
      ..invalidate(appAdminPendingCountProvider)
      ..invalidate(appAdminGroupsProvider);
    KhatwaToast.show(
      context,
      title: approve ? l10n.appAdminApprovedToast : l10n.appAdminRejectedToast,
      type: ToastType.success,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final decided = !_isPending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AdminFactRow(
          label: l10n.adminDashSupervisor,
          value: _request.adminName,
        ),
        AdminFactRow(
          label: l10n.adminDashMembersLabel,
          value: '${_request.memberCount} / ${_request.currentLimit}',
        ),
        AdminFactRow(label: l10n.adminDashReasonLabel, value: _request.reason),
        if (decided) ...<Widget>[
          const SizedBox(height: 10),
          AdminBadge(
            label: _request.status == 'approved'
                ? l10n.appAdminStatusApproved
                : l10n.appAdminStatusRejected,
            tone: _request.status == 'approved'
                ? AdminBadgeTone.ok
                : AdminBadgeTone.danger,
          ),
          if ((_request.message ?? '').isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '${l10n.appAdminDecisionNote}: ${_request.message}',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12.5,
                height: 1.8,
                color: t.muted,
              ),
            ),
          ],
        ] else ...<Widget>[
          const SizedBox(height: 14),
          Text(
            l10n.adminDashReqNewLimit,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 4),
          AdminStepper(
            value: _limit,
            min: _minLimit,
            max: kMaxGroupMembers,
            onChanged: (value) => setState(() {
              _limit = value;
              _error = null;
            }),
          ),
          const SizedBox(height: 12),
          // The exact announcement the group's admins will receive.
          Text(
            l10n.adminDashReqPreview,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 11.5,
              color: t.muted,
            ),
          ),
          const SizedBox(height: 6),
          _DecisionPreview(
            title: l10n.adminDashApproveToastTitle,
            body: l10n.adminDashApproveToastBody(_request.groupName, _limit),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            maxLength: 280,
            minLines: 2,
            maxLines: 4,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13,
              color: t.ink,
            ),
            decoration: InputDecoration(
              labelText: l10n.adminDashRejectReasonLabel,
              helperText: l10n.adminDashRejectHint,
              counterText: '',
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 6),
          _DecisionPreview(
            title: l10n.adminDashRejectToastTitle,
            body: l10n.adminDashRejectToastBody(
              _request.groupName,
              _reason.text.trim().isEmpty ? '…' : _reason.text.trim(),
            ),
          ),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              color: t.danger,
            ),
          ),
        ],
        if (!decided) ...<Widget>[
          const SizedBox(height: 16),
          KhatwaButton(
            label: l10n.adminDashReqApprove,
            icon: LucideIcons.circleCheck,
            expand: true,
            onPressed: _busy ? null : () => _decide(approve: true),
          ),
          const SizedBox(height: 10),
          KhatwaButton(
            label: l10n.adminDashReqReject,
            icon: LucideIcons.x,
            kind: KhatwaButtonKind.ghost,
            expand: true,
            onPressed: _busy ? null : () => _decide(approve: false),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

class _DecisionPreview extends StatelessWidget {
  const _DecisionPreview({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12,
              height: 1.8,
              color: t.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// «إرسال إشعار» — one form, one audience, one channel.
class AdminBroadcastSection extends ConsumerStatefulWidget {
  /// Creates the section.
  const AdminBroadcastSection({super.key});

  @override
  ConsumerState<AdminBroadcastSection> createState() =>
      _AdminBroadcastSectionState();
}

class _AdminBroadcastSectionState extends ConsumerState<AdminBroadcastSection> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _body = TextEditingController();
  AdminChannel _channel = AdminChannel.inApp;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  bool get _canSend =>
      !_busy && _title.text.trim().isNotEmpty && _body.text.trim().isNotEmpty;

  Future<void> _send() async {
    final l10n = AppLocalizations.of(context);
    final inApp = _channel == AdminChannel.inApp;
    final confirmed = await showKhatwaConfirm(
      context,
      icon: inApp ? LucideIcons.bell : LucideIcons.smartphone,
      title: l10n.adminDashSendTitle,
      message: inApp ? l10n.adminDashSendInApp : l10n.adminDashSendPush,
      confirmLabel: l10n.adminDashSendConfirm,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(appAdminRepositoryProvider)
          .broadcast(
            channel: _channel,
            title: _title.text.trim(),
            body: _body.text.trim(),
          );
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      KhatwaToast.show(
        context,
        title: adminErrorText(l10n, error.error),
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    _title.clear();
    _body.clear();
    setState(() => _busy = false);
    KhatwaToast.show(
      context,
      title: l10n.adminDashSent,
      type: ToastType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final inApp = _channel == AdminChannel.inApp;
    // Hoisted: both glyphs are non-constant, so the literal cannot be `const`.
    final channelIcons = <IconData>[LucideIcons.bell, LucideIcons.smartphone];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        KhatwaSpace.page,
        2,
        KhatwaSpace.page,
        KhatwaSpace.subBottom,
      ),
      children: <Widget>[
        SegTabs(
          labels: <String>[
            l10n.adminDashChannelInApp,
            l10n.adminDashChannelPush,
          ],
          icons: channelIcons,
          index: inApp ? 0 : 1,
          onChanged: (index) => setState(
            () =>
                _channel = index == 0 ? AdminChannel.inApp : AdminChannel.push,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _title,
          maxLength: 120,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 14,
            color: t.ink,
          ),
          decoration: InputDecoration(
            labelText: l10n.adminDashBroadcastTitleLabel,
            counterText: '',
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _body,
          maxLength: 800,
          minLines: 3,
          maxLines: 6,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 14,
            color: t.ink,
          ),
          decoration: InputDecoration(
            labelText: l10n.adminDashBroadcastBodyLabel,
            counterText: '',
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.adminDashPreview,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: t.muted,
          ),
        ),
        const SizedBox(height: 8),
        if (inApp)
          _AnnouncementPreview(
            title: _title.text.trim(),
            body: _body.text.trim(),
          )
        else
          _PushPreview(title: _title.text.trim(), body: _body.text.trim()),
        const SizedBox(height: 10),
        Text(
          inApp
              ? l10n.adminDashBroadcastInAppNote
              : l10n.adminDashBroadcastPushNote,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 11.5,
            height: 1.8,
            color: t.muted,
          ),
        ),
        const SizedBox(height: 18),
        KhatwaButton(
          label: l10n.adminDashSend,
          icon: LucideIcons.send,
          expand: true,
          onPressed: _canSend ? _send : null,
        ),
        const SizedBox(height: 10),
        if (_title.text.trim().isEmpty || _body.text.trim().isEmpty)
          Text(
            _title.text.trim().isEmpty
                ? l10n.adminDashTitleRequired
                : l10n.adminDashBodyRequired,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12,
              color: t.muted,
            ),
          ),
      ],
    );
  }
}

/// The in-app announcement, as the member will see it.
class _AnnouncementPreview extends StatelessWidget {
  const _AnnouncementPreview({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Icon(LucideIcons.bell, size: 22, color: t.gold),
          const SizedBox(height: 8),
          Text(
            title.isEmpty ? l10n.adminDashBroadcastTitleLabel : title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: title.isEmpty ? t.muted : t.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body.isEmpty ? l10n.adminDashBroadcastBodyLabel : body,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              height: 1.8,
              color: body.isEmpty ? t.muted : t.ink,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.soft,
              borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
            ),
            child: Text(
              l10n.adminDashAnnouncementOk,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: t.pri,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A phone notification, as the member will see it.
class _PushPreview extends StatelessWidget {
  const _PushPreview({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: t.card2,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: t.pri,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              LucideIcons.feather,
              size: 17,
              color: Color(0xFFF3FBF8),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.appTitle,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 11,
                    color: t.muted,
                  ),
                ),
                Text(
                  title.isEmpty ? l10n.adminDashBroadcastTitleLabel : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: title.isEmpty ? t.muted : t.ink,
                  ),
                ),
                Text(
                  body.isEmpty ? l10n.adminDashBroadcastBodyLabel : body,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12,
                    height: 1.7,
                    color: body.isEmpty ? t.muted : t.ink,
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

/// «إرسال تحذير» — one field, sent to this one user.
///
/// The sheet owns the write: while the server answers, the field and the button
/// are dead and the button shows the spinner with its own wording. A refusal
/// re-enables both and says one clean sentence in place, keeping the text the
/// admin wrote.
class _WarnUserSheet extends ConsumerStatefulWidget {
  const _WarnUserSheet({required this.user});

  final AdminUserRow user;

  @override
  ConsumerState<_WarnUserSheet> createState() => _WarnUserSheetState();
}

class _WarnUserSheetState extends ConsumerState<_WarnUserSheet> {
  final TextEditingController _body = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  bool get _canSend => !_busy && _body.text.trim().isNotEmpty;

  Future<void> _send() async {
    if (!_canSend) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(appAdminRepositoryProvider)
          .warnUser(widget.user.id, _body.text.trim());
    } on GroupException catch (error) {
      if (!mounted) return;
      // The text stays: a refusal never costs the admin what they wrote.
      setState(() {
        _busy = false;
        _error = adminErrorText(l10n, error.error);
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
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 8,
          bottom: 20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(LucideIcons.shield, size: 26, color: t.goldText),
            const SizedBox(height: 10),
            Text(
              l10n.adminDashWarnTitle(widget.user.displayName),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.adminDashWarnHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12.5,
                height: 1.8,
                color: t.muted,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _body,
              maxLines: 4,
              maxLength: 300,
              enabled: !_busy,
              textInputAction: TextInputAction.newline,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 14,
                color: t.ink,
              ),
              decoration: InputDecoration(
                labelText: l10n.adminDashWarnLabel,
                counterText: '',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12.5,
                  height: 1.7,
                  fontWeight: FontWeight.w700,
                  color: t.danger,
                ),
              ),
            ],
            const SizedBox(height: 14),
            KhatwaPressScale(
              child: Material(
                color: t.pri,
                borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _canSend ? () => unawaited(_send()) : null,
                  child: SizedBox(
                    height: 58,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        if (_busy)
                          KhatwaSpinner(
                            size: 18,
                            color: t.isDark ? _darkOnPri : Colors.white,
                          )
                        else
                          Icon(
                            LucideIcons.shield,
                            size: 19,
                            color: t.isDark ? _darkOnPri : Colors.white,
                          ),
                        const SizedBox(width: 7),
                        Text(
                          _busy
                              ? l10n.adminDashWarnSending
                              : l10n.adminDashWarnSend,
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: t.isDark ? _darkOnPri : Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
