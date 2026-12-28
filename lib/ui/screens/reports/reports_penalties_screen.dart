import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/countdown_label.dart';
import 'package:khatwa/data/models/admin_report.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/ui/screens/member/member_profile_screen.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/horizontal_swipe_guard.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/member_adjust_sheet.dart';
import 'package:khatwa/ui/widgets/member_reset_sheet.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// «التقارير والعقوبات» — the application administration's report desk.
///
/// Reports belong to the app administration only: group admins have no queue
/// and receive no report notices. This screen is opened from the app-admin
/// dashboard (embedded) or as a standalone pushed screen. Every RPC behind it
/// is app-admin guarded on the server.
class ReportsPenaltiesScreen extends StatelessWidget {
  /// Creates the screen. [groupId] is kept for route compatibility; the server
  /// still treats every report queue as application-administration-only.
  const ReportsPenaltiesScreen({this.groupId, super.key});

  /// Optional group filter (app admin only).
  final String? groupId;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return KhatwaBackScope(
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(child: ReportsPenaltiesBody(groupId: groupId)),
      ),
    );
  }
}

/// The queue without a `Scaffold` of its own, so a pushed route **and** the
/// app-admin dashboard's own section can both show it.
class ReportsPenaltiesBody extends ConsumerStatefulWidget {
  /// Creates the body. [embedded] hides the standalone page header because the
  /// app-admin dashboard already supplies its own top bar.
  const ReportsPenaltiesBody({this.groupId, this.embedded = false, super.key});

  /// Optional group filter (app admin only).
  final String? groupId;

  /// Whether this body sits inside the app-admin dashboard shell.
  final bool embedded;

  @override
  ConsumerState<ReportsPenaltiesBody> createState() =>
      _ReportsPenaltiesBodyState();
}

class _ReportsPenaltiesBodyState extends ConsumerState<ReportsPenaltiesBody> {
  String? _status = 'open';
  bool _showPenalties = false;
  bool _penaltiesActiveOnly = true;
  String? _note;

  void _note_(String message) => setState(() => _note = message);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final groupId = widget.groupId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!widget.embedded)
          Padding(
            padding: subPadding(),
            child: SubHeader(
              title: l10n.reportsPenaltiesTitle,
              subtitle: l10n.reportsSubtitleAdmin,
            ),
          )
        else
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(16.w, 2.h, 16.w, 10.h),
            child: Text(
              l10n.reportsSubtitleAdmin,
              style: KhatwaText.rowSub(t.muted),
            ),
          ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(16.w, 0, 16.w, 10.h),
          child: _DeskTabs(
            penalties: _showPenalties,
            onPick: (value) => setState(() {
              _showPenalties = value;
              _note = null;
            }),
          ),
        ),
        if (!_showPenalties)
          _StatusFilter(
            status: _status,
            onPick: (value) => setState(() {
              _status = value;
              _note = null;
            }),
          )
        else
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(16.w, 0, 16.w, 3.h),
            child: Row(
              children: <Widget>[
                KhatwaChip(
                  label: l10n.penaltiesActiveOnly,
                  selected: _penaltiesActiveOnly,
                  onTap: () => setState(() {
                    _penaltiesActiveOnly = true;
                    _note = null;
                  }),
                ),
                SizedBox(width: 7.w),
                KhatwaChip(
                  label: l10n.penaltiesAll,
                  selected: !_penaltiesActiveOnly,
                  onTap: () => setState(() {
                    _penaltiesActiveOnly = false;
                    _note = null;
                  }),
                ),
              ],
            ),
          ),
        if (_note != null)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(16.w, 4.h, 16.w, 0),
            child: Text(_note!, style: KhatwaText.meta(t.muted)),
          ),
        Expanded(
          child: _showPenalties
              ? _PenaltiesList(
                  groupId: groupId,
                  activeOnly: _penaltiesActiveOnly,
                  onNote: _note_,
                )
              : _ReportsList(groupId: groupId, status: _status, onNote: _note_),
        ),
      ],
    );
  }
}

class _DeskTabs extends StatelessWidget {
  const _DeskTabs({required this.penalties, required this.onPick});

  final bool penalties;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    Widget tab({
      required String label,
      required IconData icon,
      required bool selected,
      required VoidCallback onTap,
    }) => Expanded(
      child: Material(
        color: selected ? t.pri : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 10.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 17, color: selected ? Colors.white : t.muted),
                SizedBox(width: 6.w),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'IBM Plex Sans Arabic',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : t.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Row(
        children: <Widget>[
          tab(
            label: l10n.reportsTabReports,
            icon: Lu.flag,
            selected: !penalties,
            onTap: () => onPick(false),
          ),
          SizedBox(width: 5.w),
          tab(
            label: l10n.reportsTabPenalties,
            icon: Lu.gavel,
            selected: penalties,
            onTap: () => onPick(true),
          ),
        ],
      ),
    );
  }
}

class _StatusFilter extends StatelessWidget {
  const _StatusFilter({required this.status, required this.onPick});

  final String? status;
  final void Function(String? value) onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const values = <String?>[null, 'open', 'reviewed', 'actioned', 'dismissed'];
    String label(String? value) => switch (value) {
      'open' => l10n.reportsStatusOpen,
      'reviewed' => l10n.reportsStatusReviewed,
      'actioned' => l10n.reportsStatusActioned,
      'dismissed' => l10n.reportsStatusDismissed,
      _ => l10n.reportsStatusAll,
    };
    return KhatwaHorizontalSwipeGuard(
      padding: EdgeInsets.symmetric(vertical: 4.h),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsetsDirectional.fromSTEB(16.w, 0, 16.w, 6.h),
        child: Row(
          children: <Widget>[
            for (final value in values) ...<Widget>[
              if (value != values.first) SizedBox(width: 7.w),
              KhatwaChip(
                label: label(value),
                selected: status == value,
                onTap: () => onPick(value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReportsList extends ConsumerWidget {
  const _ReportsList({
    required this.groupId,
    required this.status,
    required this.onNote,
  });

  final String? groupId;
  final String? status;
  final void Function(String message) onNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (groupId: groupId, status: status);
    final queue = ref.watch(adminReportListProvider(key));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(adminReportListProvider(key));
        await ref.read(adminReportListProvider(key).future);
      },
      child: KhatwaLoadGate<List<AdminReport>>(
        value: queue,
        skeleton: const _Skeleton(),
        errorTitle: l10n.reportsLoadFailed,
        onRetry: () => ref.invalidate(adminReportListProvider(key)),
        builder: (context, rows) {
          if (rows.isEmpty) {
            return ListView(
              children: <Widget>[
                SizedBox(height: 36.h),
                KhatwaEmptyState(
                  compact: true,
                  icon: Lu.flag,
                  title: l10n.reportsEmpty,
                  detail: l10n.reportsSubtitleAdmin,
                ),
              ],
            );
          }
          return ListView.separated(
            padding: EdgeInsetsDirectional.fromSTEB(16.w, 4.h, 16.w, 24.h),
            itemCount: rows.length,
            separatorBuilder: (_, _) => SizedBox(height: 10.h),
            itemBuilder: (context, index) => _ReportCard(
              report: rows[index],
              groupId: groupId,
              onNote: onNote,
            ),
          );
        },
      ),
    );
  }
}

Future<void> _openReportedMember(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required String name,
  String? groupId,
}) => openMemberProfile(
  context,
  userId: userId,
  groupId: groupId,
  onReset: () => unawaited(
    resetMember(
      context,
      memberName: name,
      allowGlobal: groupId == null,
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
          ..invalidate(
            adminReportListProvider((groupId: groupId, status: null)),
          )
          ..invalidate(
            adminPenaltyListProvider((
              groupId: groupId,
              userId: null,
              activeOnly: true,
            )),
          );
      },
    ),
  ),
  onAdjust: groupId != null
      ? null
      : (points, pages) => unawaited(
          adjustMember(
            context,
            memberName: name,
            currentPoints: points,
            currentPages: pages,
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
                ..invalidate(
                  adminReportListProvider((groupId: null, status: null)),
                )
                ..invalidate(
                  adminPenaltyListProvider((
                    groupId: null,
                    userId: null,
                    activeOnly: true,
                  )),
                )
                ..invalidate(
                  memberProfileProvider((userId: userId, groupId: null)),
                );
            },
          ),
        ),
);

class _ReportCard extends ConsumerStatefulWidget {
  const _ReportCard({
    required this.report,
    required this.groupId,
    required this.onNote,
  });

  final AdminReport report;
  final String? groupId;
  final void Function(String message) onNote;

  @override
  ConsumerState<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends ConsumerState<_ReportCard> {
  bool _busy = false;

  Future<void> _settle(String status, {String? resolution}) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(reportsRepositoryProvider)
          .resolveReport(
            reportId: widget.report.id,
            status: status,
            resolution: resolution,
          );
      if (!mounted) return;
      _refresh();
      widget.onNote(l10n.decisionSaved);
    } on Object {
      if (mounted) widget.onNote(l10n.actionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyPenalty() async {
    final report = widget.report;
    final draft = await showPenaltyDialog(
      context,
      memberName: report.reportedName,
      appScope: true,
      groupId: report.groupId,
    );
    if (draft == null || !mounted) return;
    final target = report.reportedId;
    if (target == null) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final isGroupBan = draft.type == 'group_ban';
      final scope = isGroupBan ? 'group' : 'app';
      await ref
          .read(reportsRepositoryProvider)
          .applyPenalty(
            scope: scope,
            groupId: isGroupBan ? report.groupId : null,
            userId: target,
            type: draft.type,
            reason: draft.reason,
            params: draft.params,
            preset: draft.preset,
            reportId: report.id,
          );
      await ref
          .read(reportsRepositoryProvider)
          .resolveReport(
            reportId: report.id,
            status: 'actioned',
            resolution: draft.reason,
          );
      if (!mounted) return;
      _refresh();
      widget.onNote(l10n.decisionSaved);
    } on Object {
      if (mounted) widget.onNote(l10n.actionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaConfirm(
      context,
      icon: Lu.trash2,
      title: l10n.reportDeleteTitle,
      message: l10n.reportDeleteMessage,
      confirmLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      danger: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(reportsRepositoryProvider).deleteReport(widget.report.id);
      if (!mounted) return;
      _refresh();
      widget.onNote(l10n.reportDeletedToast);
    } on Object {
      if (mounted) widget.onNote(l10n.actionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _refresh() {
    for (final status in <String?>[
      null,
      'open',
      'reviewed',
      'actioned',
      'dismissed',
    ]) {
      ref.invalidate(
        adminReportListProvider((groupId: widget.groupId, status: status)),
      );
    }
    for (final active in <bool>[true, false]) {
      ref.invalidate(
        adminPenaltyListProvider((
          groupId: widget.groupId,
          userId: null,
          activeOnly: active,
        )),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final report = widget.report;
    final groupLabel = report.groupName?.trim();
    final globalReport = report.groupId == null || (groupLabel ?? '').isEmpty;
    return Container(
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.line),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: t.shadowSoft,
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 4,
            color: report.isOpen
                ? t.gold
                : (report.status == 'actioned' ? t.pri : t.line),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14.w, 11.h, 10.w, 13.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    _StatusPill(status: report.status),
                    SizedBox(width: 7.w),
                    Flexible(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 9.w,
                          vertical: 4.h,
                        ),
                        decoration: BoxDecoration(
                          color: t.soft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              globalReport ? Lu.globe : Lu.users,
                              size: 12,
                              color: t.muted,
                            ),
                            SizedBox(width: 4.w),
                            Flexible(
                              child: Text(
                                globalReport
                                    ? l10n.reportsGlobalBadge
                                    : groupLabel!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: KhatwaText.meta(t.muted).copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (_busy)
                      Padding(
                        padding: EdgeInsetsDirectional.only(end: 8.w),
                        child: SizedBox(
                          width: 16.w,
                          height: 16.w,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: t.pri,
                          ),
                        ),
                      ),
                    IconButton(
                      key: ValueKey<String>('deleteReport_${report.id}'),
                      tooltip: l10n.reportDeleteAction,
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      color: t.danger,
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Lu.trash2),
                    ),
                  ],
                ),
                SizedBox(height: 10.h),
                InkWell(
                  onTap: report.reportedId == null
                      ? null
                      : () => _openReportedMember(
                          context,
                          ref,
                          userId: report.reportedId!,
                          name: report.reportedName,
                          groupId: widget.groupId,
                        ),
                  borderRadius: BorderRadius.circular(14),
                  child: Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: t.soft,
                          border: Border.all(color: t.line),
                        ),
                        child: KhatwaAvatar(
                          name: report.reportedName,
                          backgroundColor: t.pri,
                          imageUrl: report.reportedAvatar,
                          size: 42,
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    l10n.reportAboutMember(report.reportedName),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: KhatwaText.rowTitle(t.ink)
                                        .copyWith(fontSize: 15),
                                  ),
                                ),
                                VerificationBadge(
                                  userId: report.reportedId,
                                  size: 16,
                                ),
                              ],
                            ),
                            SizedBox(height: 2.h),
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    '${l10n.reportsReporterLabel}: '
                                    '${report.reporterName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: KhatwaText.meta(t.muted),
                                  ),
                                ),
                                VerificationBadge(
                                  userId: report.reporterId,
                                  size: 14,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (report.reportedId != null)
                        Padding(
                          padding: EdgeInsetsDirectional.only(start: 6.w),
                          child: Icon(Lu.chevronLeft, size: 16, color: t.muted),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: 10.h),
                Container(
                  padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 10.h),
                  decoration: BoxDecoration(
                    color: t.soft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: t.line.withValues(alpha: 0.7)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        report.reason,
                        style: KhatwaText.body(t.ink)
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (report.details != null &&
                          report.details!.isNotEmpty) ...<Widget>[
                        SizedBox(height: 5.h),
                        Text(
                          report.details!,
                          style: KhatwaText.rowSub(t.muted),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!report.isOpen) ...<Widget>[
                  SizedBox(height: 10.h),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          report.resolution ??
                              _statusLabel(l10n, report.status),
                          maxLines: 2,
                          style: KhatwaText.meta(t.muted),
                        ),
                      ),
                    ],
                  ),
                ] else ...<Widget>[
                  SizedBox(height: 12.h),
                  Row(
                    children: <Widget>[
                      Expanded(
                        flex: 5,
                        child: KhatwaButton(
                          label: l10n.reportApplyPenalty,
                          icon: Lu.gavel,
                          kind: KhatwaButtonKind.gold,
                          height: 44,
                          busy: _busy,
                          onPressed: _busy ? null : _applyPenalty,
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Expanded(
                        flex: 4,
                        child: KhatwaButton(
                          label: l10n.reportMarkReviewed,
                          icon: Lu.check,
                          kind: KhatwaButtonKind.soft,
                          height: 44,
                          busy: _busy,
                          onPressed: _busy ? null : () => _settle('reviewed'),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 7.h),
                  KhatwaButton(
                    label: l10n.reportDismiss,
                    icon: Lu.x,
                    kind: KhatwaButtonKind.ghost,
                    height: 42,
                    onPressed: _busy ? null : () => _settle('dismissed'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final done = status == 'actioned';
    final open = status == 'open';
    final color = done ? t.pri : (open ? t.goldText : t.muted);
    final bg = done ? t.soft : (open ? t.goldSoft : t.soft);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        _statusLabel(l10n, status),
        style: KhatwaText.rowValue(color)
            .copyWith(fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _PenaltiesList extends ConsumerWidget {
  const _PenaltiesList({
    required this.groupId,
    required this.activeOnly,
    required this.onNote,
  });

  final String? groupId;
  final bool activeOnly;
  final void Function(String message) onNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (groupId: groupId, userId: null, activeOnly: activeOnly);
    final list = ref.watch(adminPenaltyListProvider(key));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(adminPenaltyListProvider(key));
        await ref.read(adminPenaltyListProvider(key).future);
      },
      child: KhatwaLoadGate<List<AdminPenalty>>(
        value: list,
        skeleton: const _Skeleton(),
        errorTitle: l10n.reportsLoadFailed,
        onRetry: () => ref.invalidate(adminPenaltyListProvider(key)),
        builder: (context, rows) {
          if (rows.isEmpty) {
            return ListView(
              children: <Widget>[
                SizedBox(height: 36.h),
                KhatwaEmptyState(
                  compact: true,
                  icon: Lu.shield,
                  title: l10n.penaltiesEmpty,
                  detail: l10n.reportsSubtitleAdmin,
                ),
              ],
            );
          }
          return ListView.separated(
            padding: EdgeInsetsDirectional.fromSTEB(16.w, 4.h, 16.w, 24.h),
            itemCount: rows.length,
            separatorBuilder: (_, _) => SizedBox(height: 10.h),
            itemBuilder: (context, index) => _PenaltyCard(
              penalty: rows[index],
              groupId: groupId,
              onNote: onNote,
            ),
          );
        },
      ),
    );
  }
}

class _PenaltyCard extends ConsumerStatefulWidget {
  const _PenaltyCard({
    required this.penalty,
    required this.groupId,
    required this.onNote,
  });

  final AdminPenalty penalty;
  final String? groupId;
  final void Function(String message) onNote;

  @override
  ConsumerState<_PenaltyCard> createState() => _PenaltyCardState();
}

class _PenaltyCardState extends ConsumerState<_PenaltyCard> {
  bool _busy = false;

  Future<void> _lift() async {
    final l10n = AppLocalizations.of(context);
    final reason = await showReasonDialog(
      context,
      title: l10n.penaltyLiftAction,
      hint: l10n.penaltyLiftReasonHint,
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(reportsRepositoryProvider)
          .liftPenalty(penaltyId: widget.penalty.id, reason: reason);
      if (!mounted) return;
      for (final active in <bool>[true, false]) {
        ref.invalidate(
          adminPenaltyListProvider((
            groupId: widget.groupId,
            userId: null,
            activeOnly: active,
          )),
        );
      }
      widget.onNote(l10n.decisionSaved);
    } on Object {
      if (mounted) widget.onNote(l10n.actionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final penalty = widget.penalty;
    final (icon, tone) = _penaltyVisual(penalty.type, t);
    final scopeLabel = penalty.scope == 'app'
        ? l10n.penaltyScopeApp
        : (penalty.groupName?.trim().isNotEmpty == true
              ? penalty.groupName!
              : l10n.penaltyScopeGroup);
    final stateLabel = !penalty.active
        ? l10n.penaltyStatusLifted
        : (penalty.endsAt != null &&
                  penalty.endsAt!.isBefore(penalty.serverNow ?? DateTime.now())
              ? l10n.penaltyStatusExpired
              : l10n.penaltyStatusActive);
    return Container(
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 42.w,
                  height: 42.w,
                  decoration: BoxDecoration(
                    color: tone.$2,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 20, color: tone.$1),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              penalty.targetName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KhatwaText.rowTitle(t.ink),
                            ),
                          ),
                          VerificationBadge(userId: penalty.targetId, size: 16),
                        ],
                      ),
                      SizedBox(height: 2.h),
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              _penaltyLabel(l10n, penalty.type),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KhatwaText.rowValue(t.pri)
                                  .copyWith(fontSize: 12),
                            ),
                          ),
                          SizedBox(width: 6.w),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 7.w,
                              vertical: 2.h,
                            ),
                            decoration: BoxDecoration(
                              color: t.soft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              scopeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KhatwaText.meta(t.muted)
                                  .copyWith(fontSize: 10.5),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                ValuePill(stateLabel),
              ],
            ),
            SizedBox(height: 9.h),
            Text(penalty.reason, style: KhatwaText.body(t.ink)),
            if (_windowLine(l10n, penalty) case final String line) ...<Widget>[
              SizedBox(height: 5.h),
              Row(
                children: <Widget>[
                  Icon(Lu.clock, size: 13, color: t.muted),
                  SizedBox(width: 4.w),
                  Expanded(child: Text(line, style: KhatwaText.meta(t.muted))),
                ],
              ),
            ],
            if (penalty.active) ...<Widget>[
              SizedBox(height: 10.h),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: KhatwaButton(
                  label: l10n.penaltyLiftAction,
                  icon: Lu.ban,
                  kind: KhatwaButtonKind.ghost,
                  height: 40,
                  busy: _busy,
                  onPressed: _busy ? null : () => unawaited(_lift()),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What a penalty dialog settles before anything is written.
typedef PenaltyDraft = ({
  String type,
  String reason,
  String? preset,
  Map<String, Object?> params,
});

/// Opens the redesigned penalty designer: a 2-column grid of clear sanction
/// cards, the relevant duration/amount controls, a summary and a reason field,
/// then a double confirmation before applying.
Future<PenaltyDraft?> showPenaltyDialog(
  BuildContext context, {
  required String memberName,
  required bool appScope,
  String? groupId,
}) => showKhatwaDialog<PenaltyDraft>(
  context,
  builder: (_) => _PenaltyDialog(
    memberName: memberName,
    appScope: appScope,
    groupId: groupId,
  ),
);

class _PenaltyDialog extends StatefulWidget {
  const _PenaltyDialog({
    required this.memberName,
    required this.appScope,
    this.groupId,
  });

  final String memberName;
  final bool appScope;
  final String? groupId;

  @override
  State<_PenaltyDialog> createState() => _PenaltyDialogState();
}

class _PenaltyDialogState extends State<_PenaltyDialog> {
  static const Map<String, List<String>> _typePresets = <String, List<String>>{
    'mute': <String>['24h', '7d'],
    'group_ban': <String>['7d', '30d'],
    'app_ban': <String>['7d', '30d'],
    'suspend': <String>['7d', '30d'],
  };
  static const List<String> _amounts = <String>['10', '25', '50', '100'];

  final TextEditingController _reason = TextEditingController();
  String _type = 'warning';
  String? _preset;
  String? _amount;
  String? _error;
  bool _confirming = false;

  List<String> get _types => <String>[
    'warning',
    'mute',
    'points_deduction',
    'pages_reset',
    'streak_reset',
    if (!widget.appScope || widget.groupId != null) 'group_ban',
    if (widget.appScope) ...<String>['app_ban', 'suspend'],
  ];

  String _presetLabel(AppLocalizations l10n, String preset) => switch (preset) {
    '24h' => l10n.sanctionPreset24h,
    '7d' => l10n.sanctionPreset7d,
    _ => l10n.sanctionPreset30d,
  };

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    if (_reason.text.trim().length < 5) {
      setState(() => _error = l10n.penaltyReasonTooShort);
      return;
    }
    if (_typePresets[_type] != null && _preset == null) {
      setState(() => _error = l10n.sanctionPresetRequired);
      return;
    }
    if (!_confirming) {
      setState(() {
        _confirming = true;
        _error = null;
      });
      return;
    }
    Navigator.of(context).pop((
      type: _type,
      reason: _reason.text.trim(),
      preset: _preset,
      params: <String, Object?>{
        if (_type == 'points_deduction' && _amount != null)
          'amount': int.tryParse(_amount!) ?? 25,
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final selected = _penaltyOption(l10n, _type);
    return KhatwaDialogCard(
      icon: Lu.gavel,
      title: l10n.reportApplyPenalty,
      subtitle: _confirming
          ? l10n.penaltyConfirmBody(widget.memberName)
          : l10n.penaltyTargetLabel + ': ' + widget.memberName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.penaltyDialogTypeLabel,
            style: KhatwaText.rowSub(t.muted)
                .copyWith(fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 7.h),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth - 8.w) / 2;
              return Wrap(
                spacing: 8.w,
                runSpacing: 8.h,
                children: <Widget>[
                  for (final type in _types)
                    SizedBox(
                      width: width,
                      child: _PenaltyTypeCard(
                        key: ValueKey<String>('penaltyType_$type'),
                        option: _penaltyOption(l10n, type),
                        selected: _type == type,
                        onTap: _confirming
                            ? null
                            : () => setState(() {
                                _type = type;
                                if (_typePresets[type]?.contains(_preset) !=
                                    true) {
                                  _preset = null;
                                }
                                if (type == 'points_deduction' &&
                                    _amount == null) {
                                  _amount = '25';
                                }
                                _error = null;
                              }),
                      ),
                    ),
                ],
              );
            },
          ),
          SizedBox(height: 11.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 9.h),
            decoration: BoxDecoration(
              color: t.soft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: <Widget>[
                Icon(selected.icon, size: 17, color: t.pri),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    selected.description,
                    style: KhatwaText.rowSub(t.muted).copyWith(height: 1.5),
                  ),
                ),
              ],
            ),
          ),
          if (_typePresets[_type] != null) ...<Widget>[
            SizedBox(height: 11.h),
            Text(
              l10n.sanctionPresetLabel,
              style: KhatwaText.rowSub(t.muted)
                  .copyWith(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 6.h),
            Wrap(
              spacing: 7.w,
              runSpacing: 6.h,
              children: <Widget>[
                for (final preset in _typePresets[_type]!)
                  KhatwaChip(
                    label: _presetLabel(l10n, preset),
                    selected: _preset == preset,
                    onTap: _confirming
                        ? null
                        : () => setState(() {
                            _preset = preset;
                            _error = null;
                          }),
                  ),
              ],
            ),
          ],
          if (_type == 'points_deduction') ...<Widget>[
            SizedBox(height: 11.h),
            Text(
              l10n.penaltyAmountLabel,
              style: KhatwaText.rowSub(t.muted)
                  .copyWith(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 6.h),
            Wrap(
              spacing: 7.w,
              runSpacing: 6.h,
              children: <Widget>[
                for (final amount in _amounts)
                  KhatwaChip(
                    label: switch (amount) {
                      '10' => l10n.penaltyAmount10,
                      '25' => l10n.penaltyAmount25,
                      '50' => l10n.penaltyAmount50,
                      _ => l10n.penaltyAmount100,
                    },
                    selected: _amount == amount,
                    onTap: _confirming
                        ? null
                        : () => setState(() {
                            _amount = amount;
                            _error = null;
                          }),
                  ),
              ],
            ),
          ],
          SizedBox(height: 11.h),
          Text(
            l10n.penaltyReasonHint,
            style: KhatwaText.rowSub(t.muted)
                .copyWith(fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 6.h),
          TextField(
            controller: _reason,
            enabled: !_confirming,
            maxLines: 3,
            maxLength: 300,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: l10n.penaltyReasonHint,
              counterText: '',
              filled: true,
              fillColor: t.soft,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: t.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: t.line),
              ),
            ),
            style: KhatwaText.body(t.ink),
          ),
          if (_error != null) ...<Widget>[
            SizedBox(height: 4.h),
            Text(_error!, style: KhatwaText.rowSub(t.danger)),
          ],
          SizedBox(height: 11.h),
          Row(
            children: <Widget>[
              Expanded(
                child: KhatwaButton(
                  label: l10n.cancel,
                  kind: KhatwaButtonKind.ghost,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              SizedBox(width: 9.w),
              Expanded(
                flex: 5,
                child: KhatwaButton(
                  label: _confirming
                      ? l10n.penaltyConfirmLabel
                      : l10n.reportApplyPenalty,
                  kind: _confirming
                      ? KhatwaButtonKind.gold
                      : KhatwaButtonKind.primary,
                  onPressed: _submit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PenaltyOption {
  const _PenaltyOption({
    required this.icon,
    required this.label,
    required this.description,
  });

  final IconData icon;
  final String label;
  final String description;
}

_PenaltyOption _penaltyOption(AppLocalizations l10n, String type) =>
    switch (type) {
      'mute' => _PenaltyOption(
        icon: Lu.bellRing,
        label: l10n.penaltyMute,
        description: l10n.penaltyMuteDesc,
      ),
      'points_deduction' => _PenaltyOption(
        icon: Lu.star,
        label: l10n.penaltyPoints,
        description: l10n.penaltyPointsDesc,
      ),
      'pages_reset' => _PenaltyOption(
        icon: Lu.history,
        label: l10n.penaltyPages,
        description: l10n.penaltyPagesDesc,
      ),
      'streak_reset' => _PenaltyOption(
        icon: Lu.flame,
        label: l10n.penaltyStreak,
        description: l10n.penaltyStreakDesc,
      ),
      'group_ban' => _PenaltyOption(
        icon: Lu.users,
        label: l10n.penaltyGroupBan,
        description: l10n.penaltyGroupBanDesc,
      ),
      'app_ban' => _PenaltyOption(
        icon: Lu.ban,
        label: l10n.penaltyAppBan,
        description: l10n.penaltyAppBanDesc,
      ),
      'suspend' => _PenaltyOption(
        icon: Lu.clock,
        label: l10n.penaltySuspend,
        description: l10n.penaltySuspendDesc,
      ),
      _ => _PenaltyOption(
        icon: Lu.shield,
        label: l10n.penaltyWarning,
        description: l10n.penaltyWarningDesc,
      ),
    };

class _PenaltyTypeCard extends StatelessWidget {
  const _PenaltyTypeCard({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _PenaltyOption option;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Material(
      color: selected ? t.soft : t.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? t.pri : t.line,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 9.h),
          child: Row(
            children: <Widget>[
              Icon(option.icon, size: 18, color: selected ? t.pri : t.muted),
              SizedBox(width: 6.w),
              Expanded(
                child: Text(
                  option.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBM Plex Sans Arabic',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: selected ? t.pri : t.ink,
                  ),
                ),
              ),
              if (selected) Icon(Lu.check, size: 15, color: t.pri),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for one required reason and returns it, or null when cancelled.
Future<String?> showReasonDialog(
  BuildContext context, {
  required String title,
  required String hint,
}) => showKhatwaDialog<String>(
  context,
  builder: (_) => _ReasonDialog(title: title, hint: hint),
);

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final TextEditingController _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return KhatwaDialogCard(
      icon: Lu.shield,
      title: widget.title,
      subtitle: widget.hint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _text,
            maxLines: 2,
            maxLength: 300,
            decoration: InputDecoration(hintText: widget.hint),
            style: KhatwaText.body(t.ink),
          ),
          if (_error != null) ...<Widget>[
            SizedBox(height: 4.h),
            Text(_error!, style: KhatwaText.rowSub(t.danger)),
          ],
          SizedBox(height: 10.h),
          Row(
            children: <Widget>[
              Expanded(
                child: KhatwaButton(
                  label: l10n.cancel,
                  kind: KhatwaButtonKind.ghost,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              SizedBox(width: 9.w),
              Expanded(
                child: KhatwaButton(
                  label: l10n.save,
                  onPressed: () {
                    final value = _text.text.trim();
                    if (value.length < 5) {
                      setState(() => _error = l10n.penaltyReasonTooShort);
                      return;
                    }
                    Navigator.of(context).pop(value);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsetsDirectional.fromSTEB(16.w, 4.h, 16.w, 24.h),
      children: <Widget>[
        for (var i = 0; i < 3; i++) ...<Widget>[
          const KhatwaSkeleton(width: 320, height: 160, radius: 20),
          SizedBox(height: 10.h),
        ],
      ],
    );
  }
}

String _statusLabel(AppLocalizations l10n, String status) => switch (status) {
  'open' => l10n.reportsStatusOpen,
  'reviewed' => l10n.reportsStatusReviewed,
  'actioned' => l10n.reportsStatusActioned,
  'dismissed' => l10n.reportsStatusDismissed,
  _ => l10n.reportsStatusAll,
};

String _penaltyLabel(AppLocalizations l10n, String type) => switch (type) {
  'mute' => l10n.penaltyMute,
  'points_deduction' => l10n.penaltyPoints,
  'pages_reset' => l10n.penaltyPages,
  'streak_reset' => l10n.penaltyStreak,
  'group_ban' => l10n.penaltyGroupBan,
  'app_ban' => l10n.penaltyAppBan,
  'suspend' => l10n.penaltySuspend,
  _ => l10n.penaltyWarning,
};

(IconData, (Color, Color)) _penaltyVisual(String type, KhatwaTokens t) =>
    switch (type) {
      'mute' => (Lu.bellRing, (t.sicBlueFg, t.sicBlueBg)),
      'points_deduction' => (Lu.star, (t.goldText, t.goldSoft)),
      'pages_reset' => (Lu.history, (t.pri, t.soft)),
      'streak_reset' => (Lu.flame, (t.danger, t.sicRoseBg)),
      'group_ban' || 'app_ban' => (Lu.ban, (t.danger, t.sicRoseBg)),
      'suspend' => (Lu.clock, (t.warn, t.goldSoft)),
      _ => (Lu.shield, (t.pri, t.soft)),
    };

String? _windowLine(AppLocalizations l10n, AdminPenalty penalty) {
  if (!penalty.active) return l10n.penaltyStatusLifted;
  final ends = penalty.endsAt;
  final now = penalty.serverNow;
  if (ends == null || now == null) return null;
  return sanctionCountdown(ends, now, l10n);
}
