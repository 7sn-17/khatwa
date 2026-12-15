import 'dart:async';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The scope a reset applies to: the one group the caller is looking at, or
/// every group the member reads in.
///
/// It is the server's own vocabulary — `admin_reset_user_points` and
/// `admin_reset_user_pages` take `group` or `global` — and a caller that may
/// only do one of them says so through [MemberResetSheet.allowGlobal].
enum MemberResetScope {
  /// Inside the group the caller is looking from.
  group('group'),

  /// Everywhere. An app admin's reach only; the server refuses it to a group
  /// admin, so a surface that may not do it does not offer it.
  global('global');

  MemberResetScope(this.wire);

  /// The word the RPC takes.
  final String wire;
}

/// Asks for the two things a reset needs — the scope and a written reason —
/// and hands them to [onSubmit].
///
/// The form **owns nothing**: the caller does the write, so it can keep the
/// admin's text when the server says no, show the spinner with its own wording,
/// and invalidate what it invalidates. Returns true once the write succeeded.
Future<bool?> showMemberResetSheet(
  BuildContext context, {
  required String title,
  required String hint,
  required bool allowGlobal,
  required Future<bool> Function(MemberResetScope scope, String reason)
  onSubmit,
  bool hasGroup = true,
}) => showKhatwaModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
  ),
  builder: (_) => MemberResetSheet(
    title: title,
    hint: hint,
    allowGlobal: allowGlobal,
    hasGroup: hasGroup,
    onSubmit: onSubmit,
  ),
);

/// Runs the whole reset flow — ask for the scope and a reason, write, then say
/// so — so every surface that may reset a member shares one shape.
///
/// **One action, two writes.** Zeroing a member's points zeroes their pages
/// with them: the two are one counter in this app, and a screen that cleared
/// one and left the other would describe something the reading model does not
/// have (owner, 2026-12-15). [write] therefore does both, in the caller's own
/// repository, under the server's rules.
///
/// [allowGlobal] is what keeps the reaches apart: a group admin's surface
/// passes false, and the server refuses the rest. [onDone] runs only after the
/// server accepts, so a refusal neither closes the form nor changes what the
/// screen shows.
Future<void> resetMember(
  BuildContext context, {
  required String memberName,
  required bool allowGlobal,
  required Future<void> Function({
    required String? groupId,
    required String scope,
    required String reason,
  })
  write,
  String? groupId,
  VoidCallback? onDone,
}) async {
  final l10n = AppLocalizations.of(context);
  final accepted = await showMemberResetSheet(
    context,
    title: l10n.resetMemberTitle(memberName),
    hint: l10n.penaltyConfirmBody(memberName),
    allowGlobal: allowGlobal,
    // No group on screen → the app-wide scope is the only real one.
    hasGroup: groupId != null,
    onSubmit: (scope, reason) async {
      try {
        await write(
          groupId: scope == MemberResetScope.global ? null : groupId,
          scope: scope.wire,
          reason: reason,
        );
        return true;
      } on Object {
        return false;
      }
    },
  );
  if (accepted != true || !context.mounted) return;
  onDone?.call();
  KhatwaToast.show(context, title: l10n.decisionSaved, type: ToastType.success);
}

/// The reset form itself.
class MemberResetSheet extends StatefulWidget {
  /// Creates the form.
  const MemberResetSheet({
    required this.title,
    required this.hint,
    required this.allowGlobal,
    required this.onSubmit,
    this.hasGroup = true,
    super.key,
  });

  /// What is being reset, in the member's own name.
  final String title;

  /// One sentence saying exactly what the reset does.
  final String hint;

  /// Whether the app-wide scope may be chosen at all.
  final bool allowGlobal;

  /// Whether the member is on screen **inside a group**, so the group scope is
  /// a real choice. When there is no group (the app-admin user list, the
  /// leaderboard), the only scope is the app-wide one — offering
  /// «داخل المجموعة» there answered `group_required` from the server, which is
  /// exactly the error the owner reported (2026-12-16).
  final bool hasGroup;

  /// Performs the write. Its answer is whether the server accepted.
  final Future<bool> Function(MemberResetScope scope, String reason) onSubmit;

  @override
  State<MemberResetSheet> createState() => _MemberResetSheetState();
}

class _MemberResetSheetState extends State<MemberResetSheet> {
  final TextEditingController _reason = TextEditingController();
  late MemberResetScope _scope = widget.hasGroup
      ? MemberResetScope.group
      : MemberResetScope.global;
  bool _busy = false;
  String? _error;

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

  bool get _canSend => !_busy && _reason.text.trim().isNotEmpty;

  Future<void> _send() async {
    if (!_canSend) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final accepted = await widget.onSubmit(_scope, _reason.text.trim());
    if (!mounted) return;
    if (!accepted) {
      // The reason stays: a refusal never costs the admin what they wrote.
      setState(() {
        _busy = false;
        _error = l10n.actionFailed;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20.w,
          right: 20.w,
          top: 12.h,
          bottom: 20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Icon(Lu.history, size: 26, color: t.danger),
            SizedBox(height: 10.h),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: KhatwaText.dialogTitle(t.ink),
            ),
            SizedBox(height: 6.h),
            Text(
              widget.hint,
              textAlign: TextAlign.center,
              style: KhatwaText.rowSub(t.muted),
            ),
            SizedBox(height: 14.h),
            if (widget.allowGlobal && widget.hasGroup) ...<Widget>[
              DropdownButtonFormField<MemberResetScope>(
                initialValue: _scope,
                isExpanded: true,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 14,
                  color: t.ink,
                ),
                items: <DropdownMenuItem<MemberResetScope>>[
                  DropdownMenuItem<MemberResetScope>(
                    value: MemberResetScope.group,
                    child: Text(
                      l10n.penaltyScopeGroup,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem<MemberResetScope>(
                    value: MemberResetScope.global,
                    child: Text(
                      l10n.penaltyScopeApp,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(
                        () => _scope = value ?? MemberResetScope.group,
                      ),
              ),
              SizedBox(height: 12.h),
            ],
            TextField(
              controller: _reason,
              maxLines: 3,
              maxLength: 300,
              enabled: !_busy,
              textInputAction: TextInputAction.newline,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 14,
                color: t.ink,
              ),
              decoration: InputDecoration(
                labelText: l10n.resetReasonHint,
                counterText: '',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...<Widget>[
              SizedBox(height: 10.h),
              Text(_error!, style: KhatwaText.rowSub(t.danger)),
            ],
            SizedBox(height: 16.h),
            KhatwaButton(
              label: l10n.confirm,
              icon: Lu.check,
              expand: true,
              busy: _busy,
              busyLabel: l10n.saving,
              onPressed: _canSend ? () => unawaited(_send()) : null,
            ),
          ],
        ),
      ),
    );
  }
}
