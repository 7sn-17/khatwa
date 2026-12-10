import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The platform app admin's panel (`profiles.is_app_admin`).
///
/// Deliberately one screen about one thing: the member-limit requests waiting
/// for a decision. There is no support inbox and no escalated reports — a
/// report never leaves its group.
///
/// Cost: one small queue read when the screen opens, one write per decision,
/// and nothing else. No Realtime, no polling, no refetch after a write beyond
/// the single invalidation that drops the answered card.
///
/// Reachable only when the server says the caller is the app admin
/// (`my_app_admin`); the profile screen draws its row on that fact alone.
class AppAdminScreen extends ConsumerWidget {
  /// Creates the screen.
  const AppAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final async = ref.watch(appAdminLimitRequestsProvider);
    final raw = async.value;
    final requests = <UiAdminLimitRequest>[
      if (raw != null)
        for (final row in raw) uiAdminLimitRequest(row, l10n),
    ];

    return Scaffold(
      backgroundColor: bg,
      body: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: <Widget>[
              _Subhead(title: l10n.appAdminTitle),
              const SizedBox(height: 6),
              Text(
                l10n.appAdminLimitsHint,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.75,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 14),
              if (async.hasError && !async.hasValue)
                _Notice(
                  icon: LucideIcons.circleAlert,
                  text: l10n.appAdminLimitsFailed,
                  color: isDark ? const Color(0xFFE08A82) : KhatwaColors.danger,
                )
              else if (!async.hasValue)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: KhatwaSpinner(color: pri)),
                )
              else if (requests.isEmpty)
                _Notice(
                  icon: LucideIcons.circleCheck,
                  text: l10n.appAdminLimitsEmpty,
                  color: pri,
                )
              else
                for (final request in requests) ...<Widget>[
                  _LimitRequestCard(request: request),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The app's subhead: a round back button and the screen's title.
class _Subhead extends StatelessWidget {
  const _Subhead({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: card,
              shape: CircleBorder(side: BorderSide(color: line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).maybePop(),
                child: Icon(LucideIcons.chevronRight, size: 22, color: ink),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 19,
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

/// A quiet centred notice (empty queue, failed read).
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 26, color: color),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.8,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// One request, and the decision — the final number is typed **here**, not
/// approved by proxy: the app admin may grant a different number than the one
/// asked for.
class _LimitRequestCard extends ConsumerStatefulWidget {
  const _LimitRequestCard({required this.request});

  final UiAdminLimitRequest request;

  @override
  ConsumerState<_LimitRequestCard> createState() => _LimitRequestCardState();
}

class _LimitRequestCardState extends ConsumerState<_LimitRequestCard> {
  late int _final = widget.request.requestedLimit;
  final TextEditingController _message = TextEditingController();
  bool _busy = false;
  bool _historyOpen = false;
  String? _error;

  AppLocalizations get l10n => AppLocalizations.of(context);

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  /// One clean sentence for a refused decision, in place.
  String _messageFor(GroupError error) => switch (error) {
    GroupError.invalidLimit => l10n.appAdminErrorLimit,
    GroupError.reasonRequired => l10n.appAdminErrorReason,
    GroupError.messageTooLong => l10n.appAdminErrorMessage,
    GroupError.requestNotFound => l10n.appAdminErrorNotFound,
    GroupError.requestNotPending => l10n.appAdminErrorNotPending,
    GroupError.notAppAdmin => l10n.appAdminErrorNotAdmin,
    _ => l10n.errorGeneric,
  };

  /// Approves with the chosen number and the optional note; the card is gone
  /// once the server accepts, because the queue is re-read.
  Future<void> _approve() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final note = _message.text.trim();
    try {
      await ref
          .read(appAdminRepositoryProvider)
          .reviewLimitRequest(
            requestId: widget.request.id,
            status: 'approved',
            finalLimit: _final,
            message: note.isEmpty ? null : note,
          );
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _messageFor(error.error);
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
    ref.invalidate(appAdminLimitRequestsProvider);
    KhatwaToast.show(
      context,
      title: l10n.appAdminApprovedToast,
      type: ToastType.success,
    );
  }

  /// Rejection needs a reason, so it is asked for first — the sheet owns the
  /// write and shows it waiting.
  Future<void> _reject() async {
    if (_busy) return;
    final sent = await showKhatwaModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _RejectSheet(requestId: widget.request.id),
    );
    if (sent != true || !mounted) return;
    ref.invalidate(appAdminLimitRequestsProvider);
    KhatwaToast.show(
      context,
      title: l10n.appAdminRejectedToast,
      type: ToastType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final dangerTile = isDark
        ? const Color(0xFF331A16)
        : const Color(0xFFFDECEA);
    final request = widget.request;
    InputDecoration decoration(String hint) => InputDecoration(
      hintText: hint,
      counterText: '',
      filled: true,
      fillColor: bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: pri, width: 1.6),
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Icon(LucideIcons.usersRound, size: 20, color: pri),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      request.groupName,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${l10n.appAdminRequester}: ${request.requester}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(LucideIcons.clock, size: 12, color: muted),
              const SizedBox(width: 4),
              Text(
                request.at,
                style: TextStyle(
                  fontSize: 11.5,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              _Pill(
                text: l10n.appAdminCurrentLimit(request.currentLimit),
                color: muted,
                background: soft,
              ),
              const SizedBox(width: 6),
              _Pill(
                text: l10n.appAdminRequestedLimit(request.requestedLimit),
                color: pri,
                background: soft,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            l10n.appAdminReasonLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            request.reason,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.8,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 14),
          Divider(color: line, height: 1),
          const SizedBox(height: 14),
          Text(
            l10n.appAdminFinalLimit,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: bg,
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: <Widget>[
                _RoundIconButton(
                  icon: LucideIcons.minus,
                  enabled: !_busy && _final > 2,
                  onTap: () => setState(() => _final--),
                ),
                Expanded(
                  child: Text(
                    '$_final',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                _RoundIconButton(
                  icon: LucideIcons.plus,
                  enabled: !_busy && _final < 50,
                  onTap: () => setState(() => _final++),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.appAdminMessageLabel,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 7),
          TextField(
            controller: _message,
            maxLength: 280,
            maxLines: 3,
            enabled: !_busy,
            style: TextStyle(
              fontSize: 14,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
            decoration: decoration(l10n.appAdminMessageHint),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.7,
                fontWeight: FontWeight.w700,
                color: dangerFg,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                flex: 3,
                child: _ActionButton(
                  label: _busy ? l10n.appAdminWorking : l10n.appAdminApprove,
                  icon: LucideIcons.circleCheck,
                  color: isDark ? const Color(0xFF07332B) : Colors.white,
                  background: pri,
                  enabled: !_busy,
                  onTap: () => unawaited(_approve()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _ActionButton(
                  label: l10n.appAdminReject,
                  icon: LucideIcons.x,
                  color: dangerFg,
                  background: dangerTile,
                  enabled: !_busy,
                  onTap: () => unawaited(_reject()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // The group's earlier requests, read only when this card is opened:
          // one indexed read for one group, never part of the list screen.
          _HistoryToggle(
            open: _historyOpen,
            onTap: _busy
                ? null
                : () => setState(() => _historyOpen = !_historyOpen),
          ),
          if (_historyOpen) ...<Widget>[
            const SizedBox(height: 10),
            _HistoryList(
              groupId: widget.request.groupId,
              excludeId: widget.request.id,
            ),
          ],
        ],
      ),
    );
  }
}

/// The disclosure row that opens a card's history.
class _HistoryToggle extends StatelessWidget {
  const _HistoryToggle({required this.open, required this.onTap});

  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(
            children: <Widget>[
              Icon(LucideIcons.history, size: 15, color: muted),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  open ? l10n.appAdminHistoryHide : l10n.appAdminHistoryShow,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              Icon(
                open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                size: 16,
                color: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One group's prior requests — the server's rows, oldest first.
class _HistoryList extends ConsumerWidget {
  const _HistoryList({required this.groupId, required this.excludeId});

  final String groupId;
  final String excludeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final async = ref.watch(
      appAdminGroupLimitHistoryProvider(groupId, excludeId),
    );
    final raw = async.value;
    final rows = <UiAdminLimitRequest>[
      if (raw != null)
        for (final row in raw) uiAdminLimitRequest(row, l10n),
    ];
    if (async.hasError && !async.hasValue) {
      return Text(
        l10n.appAdminHistoryFailed,
        style: TextStyle(
          fontSize: 12,
          color: muted,
          fontFamily: AppTheme.fontFamily,
        ),
      );
    }
    if (!async.hasValue) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(child: KhatwaSpinner(color: muted)),
      );
    }
    if (rows.isEmpty) {
      return Text(
        l10n.appAdminHistoryEmpty,
        style: TextStyle(
          fontSize: 12,
          color: muted,
          fontFamily: AppTheme.fontFamily,
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[for (final row in rows) _HistoryRow(request: row)],
      ),
    );
  }
}

/// One prior request: what was asked, what was decided, and when.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.request});

  final UiAdminLimitRequest request;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    final danger = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final (String label, Color color) = switch (request.status) {
      'approved' => (l10n.appAdminStatusApproved, pri),
      'rejected' => (l10n.appAdminStatusRejected, danger),
      _ => (l10n.appAdminStatusPending, gold),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.appAdminRequestedLimit(request.requestedLimit),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                request.at,
                style: TextStyle(
                  fontSize: 11,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          if (request.grantedLimit != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              l10n.appAdminGranted(request.grantedLimit!),
              style: TextStyle(
                fontSize: 12,
                color: pri,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          if (request.note != null && request.note!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              '${l10n.appAdminDecisionNote}: ${request.note}',
              style: TextStyle(
                fontSize: 12,
                height: 1.7,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A flat pill (a small fact on the card).
class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    required this.color,
    required this.background,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: color,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// The stepper's round +/− control.
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Material(
        color: soft,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, size: 17, color: ink),
          ),
        ),
      ),
    );
  }
}

/// A flat action button (no shadow), 46px.
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.background,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color background;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: KhatwaPressScale(
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: Container(
              height: 46,
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rejecting: the reason is required, and the server enforces it too, so the
/// submit is dead until it is written. The sheet owns the write and counts
/// while it waits; a refusal keeps the text.
class _RejectSheet extends ConsumerStatefulWidget {
  const _RejectSheet({required this.requestId});

  final String requestId;

  @override
  ConsumerState<_RejectSheet> createState() => _RejectSheetState();
}

class _RejectSheetState extends ConsumerState<_RejectSheet> {
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  AppLocalizations get l10n => AppLocalizations.of(context);

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _reason.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(appAdminRepositoryProvider)
          .reviewLimitRequest(
            requestId: widget.requestId,
            status: 'rejected',
            message: _reason.text.trim(),
          );
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.error) {
          GroupError.reasonRequired => l10n.appAdminErrorReason,
          GroupError.messageTooLong => l10n.appAdminErrorMessage,
          GroupError.requestNotFound => l10n.appAdminErrorNotFound,
          GroupError.requestNotPending => l10n.appAdminErrorNotPending,
          GroupError.notAppAdmin => l10n.appAdminErrorNotAdmin,
          _ => l10n.errorGeneric,
        };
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final dangerTile = isDark
        ? const Color(0xFF331A16)
        : const Color(0xFFFDECEA);
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 12,
          bottom: 20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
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
            const SizedBox(height: 16),
            Text(
              l10n.appAdminRejectTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.appAdminRejectReason,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _reason,
              maxLines: 3,
              maxLength: 280,
              enabled: !_busy,
              style: TextStyle(
                fontSize: 14,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
              decoration: InputDecoration(
                hintText: l10n.appAdminRejectReasonHint,
                counterText: '',
                filled: true,
                fillColor: bg,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 12,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: pri, width: 1.6),
                ),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  fontWeight: FontWeight.w700,
                  color: dangerFg,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
            const SizedBox(height: 14),
            _ActionButton(
              label: _busy ? l10n.appAdminWorking : l10n.appAdminRejectSend,
              icon: LucideIcons.x,
              color: dangerFg,
              background: dangerTile,
              enabled: !_busy && _reason.text.trim().isNotEmpty,
              onTap: () => unawaited(_submit()),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.appAdminRejectReasonHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.7,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
