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
import 'package:khatwa/ui/widgets/design/verified_owner_badge.dart';
import 'package:khatwa/ui/widgets/horizontal_swipe_guard.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/member_adjust_sheet.dart';
import 'package:khatwa/ui/widgets/member_reset_sheet.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// «التقارير والعقوبات» — the queue where a report is settled and a decision is
/// recorded.
///
/// Two callers, one body: a **group admin** opens it for their own group
/// ([groupId] named), and an **app admin** may read every group's queue with no
/// group named. Nothing here is guarded by hiding it — every RPC behind it
/// opens with the server's own `forbidden` check, so a member who reached this
/// screen by any means would be refused on the first read.
///
/// The reporter's identity **is** shown: they filed the report, and a group's
/// admins are who answer for it. It is never shown to the reported member, who
/// cannot reach this screen at all.
class ReportsPenaltiesScreen extends StatelessWidget {
  /// Creates the screen. [groupId] null means "every group" (app admin only).
  const ReportsPenaltiesScreen({this.groupId, super.key});

  /// The group whose queue this is, or null for the app admin's.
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
  /// Creates the body. [groupId] null means "every group" (app admin only).
  const ReportsPenaltiesBody({this.groupId, super.key});

  /// The group whose queue this is, or null for the app admin's.
  final String? groupId;

  @override
  ConsumerState<ReportsPenaltiesBody> createState() =>
      _ReportsPenaltiesBodyState();
}

class _ReportsPenaltiesBodyState extends ConsumerState<ReportsPenaltiesBody> {
  /// The status filter the member picked; `null` is «الكل».
  String? _status = 'open';

  /// Whether the penalties list is shown instead of the reports queue.
  bool _showPenalties = false;

  /// The one sentence an action leaves behind, or the reason it could not.
  String? _note;

  void _note_(String message) => setState(() => _note = message);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final groupId = widget.groupId;

    return Column(
      children: <Widget>[
        Padding(
          padding: subPadding(),
          child: SubHeader(
            title: l10n.reportsPenaltiesTitle,
            subtitle: _showPenalties
                ? l10n.penaltiesActiveTitle
                : l10n.reportsStatusOpen,
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(16.w, 0, 16.w, 8.h),
          child: Row(
            children: <Widget>[
              Expanded(
                child: KhatwaChip(
                  label: l10n.reportsStatusOpen,
                  selected: !_showPenalties,
                  onTap: () => setState(() {
                    _showPenalties = false;
                    _note = null;
                  }),
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: KhatwaChip(
                  label: l10n.penaltiesActiveTitle,
                  selected: _showPenalties,
                  onTap: () => setState(() {
                    _showPenalties = true;
                    _note = null;
                  }),
                ),
              ),
            ],
          ),
        ),
        if (!_showPenalties)
          _StatusFilter(
            status: _status,
            onPick: (value) => setState(() {
              _status = value;
              _note = null;
            }),
          ),
        if (_note != null)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(16.w, 4.h, 16.w, 0),
            child: Text(_note!, style: KhatwaText.meta(t.muted)),
          ),
        Expanded(
          child: _showPenalties
              ? _PenaltiesList(groupId: groupId, onNote: _note_)
              : _ReportsList(groupId: groupId, status: _status, onNote: _note_),
        ),
      ],
    );
  }
}

/// The status chips, with «الكل» first.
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

/// The queue itself.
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
                  icon: Lu.gavel,
                  title: l10n.reportsEmpty,
                  detail: l10n.reportsPenaltiesTitle,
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

/// One report, with the decisions it allows.
/// Opens the member a report or a penalty is about, on the app's one profile
/// screen — so the admin acts on the person, not on a row of text.
///
/// The reset offered there is the supervision surface's own reach: the app-wide
/// queue (no group) may reset everywhere, a group's queue only inside it.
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
      _refresh();
      widget.onNote(l10n.decisionSaved);
    } on Object {
      widget.onNote(l10n.actionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Settle with a penalty: the report is closed as `actioned` in the same
  /// breath, because a penalty *is* the decision.
  Future<void> _applyPenalty() async {
    final report = widget.report;
    final draft = await showPenaltyDialog(
      context,
      memberName: report.reportedName,
      appScope: widget.groupId == null,
    );
    if (draft == null || !mounted) return;
    final target = report.reportedId;
    if (target == null) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(reportsRepositoryProvider)
          .applyPenalty(
            scope: widget.groupId == null ? 'app' : 'group',
            groupId: widget.groupId,
            userId: target,
            type: draft.type,
            reason: draft.reason,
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
      _refresh();
      widget.onNote(l10n.decisionSaved);
    } on Object {
      widget.onNote(l10n.actionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Every filter the queue may be holding, so a settled report stops being
  /// "open" everywhere at once rather than only on the tab in front.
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
    ref.invalidate(
      adminPenaltyListProvider((
        groupId: widget.groupId,
        userId: null,
        activeOnly: true,
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final report = widget.report;
    return KhatwaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // The member's own row is the door to their profile: the report says
          // what happened, the profile says who it happened to.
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
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: <Widget>[
                KhatwaAvatar(
                  name: report.reportedName,
                  backgroundColor: t.pri,
                  imageUrl: report.reportedAvatar,
                  size: 40,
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
                              style: KhatwaText.rowTitle(t.ink),
                            ),
                          ),
                          VerifiedOwnerBadge(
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
                          VerifiedOwnerBadge(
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
                    padding: EdgeInsetsDirectional.only(end: 6.w),
                    child: Icon(Lu.chevronLeft, size: 16, color: t.muted),
                  ),
                ValuePill(_categoryLabel(l10n, report.category)),
              ],
            ),
          ),
          SizedBox(height: 10.h),
          // The reporter's own words sit on their own ground, so a card reads
          // as a quote and then as a decision.
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            decoration: BoxDecoration(
              color: t.soft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(report.reason, style: KhatwaText.body(t.ink)),
                if (report.details != null &&
                    report.details!.isNotEmpty) ...<Widget>[
                  SizedBox(height: 4.h),
                  Text(report.details!, style: KhatwaText.rowSub(t.muted)),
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
                    report.resolution ?? _statusLabel(l10n, report.status),
                    maxLines: 2,
                    style: KhatwaText.meta(t.muted),
                  ),
                ),
                SizedBox(width: 8.w),
                _StatusPill(status: report.status),
              ],
            ),
          ] else ...<Widget>[
            SizedBox(height: 12.h),
            Row(
              children: <Widget>[
                Expanded(
                  child: KhatwaButton(
                    label: l10n.reportMarkReviewed,
                    icon: Lu.check,
                    kind: KhatwaButtonKind.soft,
                    height: 44,
                    busy: _busy,
                    onPressed: _busy ? null : () => _settle('reviewed'),
                  ),
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: KhatwaButton(
                    label: l10n.reportApplyPenalty,
                    icon: Lu.gavel,
                    kind: KhatwaButtonKind.gold,
                    height: 44,
                    busy: _busy,
                    onPressed: _busy ? null : _applyPenalty,
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            KhatwaButton(
              label: l10n.reportDismiss,
              icon: Lu.x,
              kind: KhatwaButtonKind.ghost,
              height: 44,
              onPressed: _busy ? null : () => _settle('dismissed'),
            ),
          ],
        ],
      ),
    );
  }
}

/// The report's own state, as a pill: an open report reads as a question, a
/// settled one as an answer.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final done = status == 'actioned';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: done ? t.soft : t.card,
        border: Border.all(color: done ? t.pri : t.line),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        _statusLabel(l10n, status),
        style: KhatwaText.rowValue(done ? t.pri : t.muted),
      ),
    );
  }
}

/// The penalties still in force, each with «إلغاء العقوبة».
class _PenaltiesList extends ConsumerWidget {
  const _PenaltiesList({required this.groupId, required this.onNote});

  final String? groupId;
  final void Function(String message) onNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (groupId: groupId, userId: null, activeOnly: true);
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
                  detail: l10n.penaltiesActiveTitle,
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
      ref.invalidate(
        adminPenaltyListProvider((
          groupId: widget.groupId,
          userId: null,
          activeOnly: true,
        )),
      );
      widget.onNote(l10n.decisionSaved);
    } on Object {
      widget.onNote(l10n.actionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final penalty = widget.penalty;
    return KhatwaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              KhatwaAvatar(
                name: penalty.targetName,
                backgroundColor: t.pri,
                imageUrl: penalty.targetAvatar,
                size: 40,
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        penalty.targetName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.rowTitle(t.ink),
                      ),
                    ),
                    VerifiedOwnerBadge(userId: penalty.targetId, size: 16),
                  ],
                ),
              ),
              ValuePill(_penaltyLabel(l10n, penalty.type)),
            ],
          ),
          SizedBox(height: 8.h),
          Text(penalty.reason, style: KhatwaText.body(t.ink)),
          if (_windowLine(l10n, penalty) case final String line) ...<Widget>[
            SizedBox(height: 6.h),
            Text(line, style: KhatwaText.meta(t.muted)),
          ],
          SizedBox(height: 10.h),
          KhatwaButton(
            label: l10n.penaltyLiftAction,
            kind: KhatwaButtonKind.ghost,
            height: 44,
            busy: _busy,
            onPressed: _busy ? null : () => unawaited(_lift()),
          ),
        ],
      ),
    );
  }
}

/// What a penalty dialog settles before anything is written.
///
/// `preset` is the admin's chosen length — the server turns it into the window,
/// so the draft never carries an `ends_at`.
typedef PenaltyDraft = ({String type, String reason, String? preset});

/// Asks for a penalty: the type, its **preset length** where the type has one,
/// a reason the server itself requires, and a **double confirm** — the decision
/// is applied the moment it is made and is recorded under the admin's name.
///
/// [appScope] opens the two app-only kinds (`app_ban`, `suspend`) that a group
/// admin may never use; the server refuses them anyway.
Future<PenaltyDraft?> showPenaltyDialog(
  BuildContext context, {
  required String memberName,
  required bool appScope,
}) => showKhatwaDialog<PenaltyDraft>(
  context,
  builder: (_) => _PenaltyDialog(memberName: memberName, appScope: appScope),
);

class _PenaltyDialog extends StatefulWidget {
  const _PenaltyDialog({required this.memberName, required this.appScope});

  final String memberName;
  final bool appScope;

  @override
  State<_PenaltyDialog> createState() => _PenaltyDialogState();
}

class _PenaltyDialogState extends State<_PenaltyDialog> {
  /// The presets each time-boxed kind offers. The server owns the arithmetic
  /// (`sanction_preset_interval`); this is the same table, for the chips.
  static const Map<String, List<String>> _typePresets = <String, List<String>>{
    'mute': <String>['24h', '7d'],
    'group_ban': <String>['7d', '30d'],
    'app_ban': <String>['7d', '30d'],
    'suspend': <String>['7d', '30d'],
  };

  final TextEditingController _reason = TextEditingController();
  String _type = 'warning';
  String? _preset;
  String? _error;
  bool _confirming = false;

  List<String> get _types => <String>[
    'warning',
    'mute',
    'points_deduction',
    'pages_reset',
    'streak_reset',
    'group_ban',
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
    // A time-boxed kind must name its length: the server computes the window
    // from it, and «no indefinite from the UI» is a promise, not a hint.
    if (_typePresets[_type] != null && _preset == null) {
      setState(() => _error = l10n.sanctionPresetRequired);
      return;
    }
    // The second confirm: the decision is recorded and applied at once, so it
    // is asked for explicitly rather than on the first tap.
    if (!_confirming) {
      setState(() {
        _confirming = true;
        _error = null;
      });
      return;
    }
    Navigator.of(context)
        .pop((type: _type, reason: _reason.text.trim(), preset: _preset));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return KhatwaDialogCard(
      icon: Lu.gavel,
      title: l10n.reportApplyPenalty,
      subtitle: _confirming
          ? l10n.penaltyConfirmBody(widget.memberName)
          : l10n.penaltyConfirmTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 7.w,
            runSpacing: 6.h,
            children: <Widget>[
              for (final type in _types)
                KhatwaChip(
                  label: _penaltyLabel(l10n, type),
                  selected: _type == type,
                  onTap: _confirming
                      ? null
                      : () => setState(() {
                          _type = type;
                          // Keep a preset only if the new type offers it.
                          if (_typePresets[type]?.contains(_preset) != true) {
                            _preset = null;
                          }
                          _error = null;
                        }),
                ),
            ],
          ),
          if (_typePresets[_type] != null) ...<Widget>[
            SizedBox(height: 12.h),
            Text(l10n.sanctionPresetLabel, style: KhatwaText.rowSub(t.muted)),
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
          SizedBox(height: 12.h),
          TextField(
            controller: _reason,
            enabled: !_confirming,
            maxLines: 3,
            maxLength: 300,
            decoration: InputDecoration(hintText: l10n.penaltyReasonHint),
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
          const KhatwaSkeleton(width: 320, height: 150, radius: 18),
          SizedBox(height: 10.h),
        ],
      ],
    );
  }
}

String _categoryLabel(AppLocalizations l10n, String category) =>
    switch (category) {
      'inappropriate' => l10n.categoryInappropriate,
      'harassment' => l10n.categoryHarassment,
      'spam' => l10n.categorySpam,
      'cheating' => l10n.categoryCheating,
      _ => l10n.categoryOther,
    };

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
  'app_ban' => l10n.penaltyScopeApp,
  'suspend' => l10n.penaltyScopeApp,
  _ => l10n.penaltyWarning,
};

/// The one line a penalty card says about its own window: a live countdown
/// measured against the server's clock, «ملغاة» for a lifted row, or nothing
/// for an indefinite one (a sanction recorded before the presets existed, or
/// by a client that named no window).
String? _windowLine(AppLocalizations l10n, AdminPenalty penalty) {
  if (!penalty.active) return l10n.penaltyStatusLifted;
  final ends = penalty.endsAt;
  final now = penalty.serverNow;
  if (ends == null || now == null) return null;
  return sanctionCountdown(ends, now, l10n);
}
