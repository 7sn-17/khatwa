import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Callback used by tests and callers that own the write.
typedef AdminResetAllWrite = Future<String?> Function(String reason);

/// Full-screen app-wide member reset: shows exactly what is cleared and what
/// is preserved, requires a written reason, then confirms once before writing.
class AdminResetMemberScreen extends ConsumerStatefulWidget {
  const AdminResetMemberScreen({
    required this.userId,
    required this.memberName,
    this.groupId,
    this.onSubmit,
    this.onDone,
    super.key,
  });

  final String userId;
  final String memberName;
  final String? groupId;

  /// Optional injected write; null uses the reports repository.
  final AdminResetAllWrite? onSubmit;

  /// Extra caller invalidation after an accepted write.
  final VoidCallback? onDone;

  @override
  ConsumerState<AdminResetMemberScreen> createState() =>
      _AdminResetMemberScreenState();
}

class _AdminResetMemberScreenState
    extends ConsumerState<AdminResetMemberScreen> {
  final TextEditingController _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  static const int minReasonChars = 5;

  @override
  void initState() {
    super.initState();
    _reason.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool get _reasonOk => _reason.text.trim().length >= minReasonChars;

  Future<void> _send() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final reason = _reason.text.trim();
    if (!_reasonOk) {
      setState(() => _error = l10n.resetReasonTooShort);
      return;
    }
    final confirmed = await showKhatwaConfirm(
      context,
      icon: Lu.history,
      title: l10n.adminResetConfirmTitle,
      message: l10n.adminResetConfirmBody(widget.memberName),
      confirmLabel: l10n.adminResetConfirmAction,
      cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
      danger: true,
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    String? refusal;
    try {
      if (widget.onSubmit != null) {
        refusal = await widget.onSubmit!(reason);
      } else {
        await ref
            .read(reportsRepositoryProvider)
            .resetMemberAll(userId: widget.userId, reason: reason);
      }
    } on PostgrestException catch (error) {
      refusal = switch (error.message) {
        final String message when message.contains('forbidden') =>
          l10n.resetNotAllowed,
        final String message when message.contains('reason_required') =>
          l10n.resetReasonTooShort,
        _ => l10n.actionFailed,
      };
    } on Object {
      refusal = l10n.actionFailed;
    }
    if (!mounted) return;
    if (refusal != null) {
      setState(() {
        _busy = false;
        _error = refusal;
      });
      return;
    }

    ref
      ..invalidate(appAdminUsersProvider)
      ..invalidate(appAdminStatsProvider)
      ..invalidate(
        memberProfileProvider((userId: widget.userId, groupId: widget.groupId)),
      )
      ..invalidate(
        memberProfileProvider((userId: widget.userId, groupId: null)),
      );
    if (widget.groupId != null) {
      ref.invalidate(appAdminGroupMembersProvider(widget.groupId!));
    }
    widget.onDone?.call();
    KhatwaToast.show(
      context,
      title: l10n.adminResetSaved,
      type: ToastType.success,
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final clearItems = <String>[
      l10n.adminResetClearPoints,
      l10n.adminResetClearPages,
      l10n.adminResetClearStreak,
      l10n.adminResetClearPosition,
      l10n.adminResetClearWird,
      l10n.adminResetClearKhatmahs,
      l10n.adminResetClearBadges,
      l10n.adminResetClearAdhkar,
      l10n.adminResetClearProgress,
    ];
    final keepItems = <String>[
      l10n.adminResetKeepAccount,
      l10n.adminResetKeepGroup,
      l10n.adminResetKeepSettings,
      l10n.adminResetKeepBookmarks,
      l10n.adminResetKeepBadges,
      l10n.adminResetKeepRoles,
    ];
    return Scaffold(
      key: const ValueKey('admin-reset-member-screen'),
      appBar: AppBar(
        title: Text(l10n.adminResetAllTitle(widget.memberName)),
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      l10n.adminResetAllIntro,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13.5,
                        height: 1.8,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _listCard(
                      t,
                      title: l10n.adminResetWillClear,
                      items: clearItems,
                      icon: Lu.x,
                      iconColor: t.danger,
                      titleColor: t.danger,
                    ),
                    const SizedBox(height: 12),
                    _listCard(
                      t,
                      title: l10n.adminResetWillKeep,
                      items: keepItems,
                      icon: Lu.check,
                      iconColor: t.pri,
                      titleColor: t.pri,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey('reset-all-reason-field'),
                      controller: _reason,
                      maxLines: 3,
                      maxLength: 300,
                      enabled: !_busy,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        labelText: l10n.resetReasonHint,
                        counterText: '',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        key: const ValueKey('reset-all-error'),
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 13,
                          color: t.danger,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: t.card,
                border: Border(top: BorderSide(color: t.line)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    l10n.adminResetAllTitle(widget.memberName),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  KhatwaButton(
                    key: const ValueKey('reset-all-submit'),
                    label: l10n.confirm,
                    icon: Lu.history,
                    expand: true,
                    busy: _busy,
                    busyLabel: l10n.saving,
                    onPressed: _busy ? null : () => unawaited(_send()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _listCard(
    KhatwaTokens t, {
    required String title,
    required List<String> items,
    required IconData icon,
    required Color iconColor,
    required Color titleColor,
  }) {
    return KhatwaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 8),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(icon, size: 15, color: iconColor),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13,
                        height: 1.6,
                        color: t.ink,
                      ),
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
