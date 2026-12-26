import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Runs the app-admin adjustment flow: edit points/pages, require a written
/// reason, write, then confirm on success.
///
/// The server owns the reach and the maths; this sheet only collects the
/// targets and the choice of automatic points deduction for reduced pages.
Future<void> adjustMember(
  BuildContext context, {
  required String memberName,
  required int currentPoints,
  required int currentPages,
  required Future<void> Function({
    required int? pagesTarget,
    required int? pointsTarget,
    required bool autoPoints,
    required String reason,
  })
  write,
  VoidCallback? onDone,
}) async {
  final l10n = AppLocalizations.of(context);
  final accepted = await showMemberAdjustSheet(
    context,
    title: l10n.adjustMemberTitle(memberName),
    currentPoints: currentPoints,
    currentPages: currentPages,
    onSubmit:
        ({
          required pagesTarget,
          required pointsTarget,
          required autoPoints,
          required reason,
        }) async {
          try {
            await write(
              pagesTarget: pagesTarget,
              pointsTarget: pointsTarget,
              autoPoints: autoPoints,
              reason: reason,
            );
            return null;
          } on PostgrestException catch (error) {
            return switch (error.message) {
              final String message when message.contains('forbidden') =>
                l10n.adjustNotAllowed,
              final String message when message.contains('reason_required') =>
                l10n.resetReasonTooShort,
              final String message
                  when message.contains('insufficient_pages') =>
                l10n.adjustInsufficientPages,
              final String message when message.contains('nothing_changed') =>
                l10n.adjustNothingChanged,
              final String message
                  when message.contains(
                    'auto_points_requires_page_reduction',
                  ) =>
                l10n.adjustAutoRequiresReduction,
              final String message when message.contains('invalid_target') =>
                l10n.adjustInvalidTarget,
              final String message
                  when message.contains('invalid_adjustment') ||
                      message.contains('negative_total') =>
                l10n.adjustInvalidTarget,
              _ => l10n.actionFailed,
            };
          } on Object {
            return l10n.actionFailed;
          }
        },
  );
  if (accepted != true || !context.mounted) return;
  onDone?.call();
  KhatwaToast.show(context, title: l10n.adjustSaved, type: ToastType.success);
}

/// Asks for the new lifetime points/pages targets and a written reason.
Future<bool?> showMemberAdjustSheet(
  BuildContext context, {
  required String title,
  required int currentPoints,
  required int currentPages,
  required Future<String?> Function({
    required int? pagesTarget,
    required int? pointsTarget,
    required bool autoPoints,
    required String reason,
  })
  onSubmit,
}) => showKhatwaModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
  ),
  builder: (_) => MemberAdjustSheet(
    title: title,
    currentPoints: currentPoints,
    currentPages: currentPages,
    onSubmit: onSubmit,
  ),
);

/// The adjustment form itself.
class MemberAdjustSheet extends StatefulWidget {
  /// Creates the form.
  const MemberAdjustSheet({
    required this.title,
    required this.currentPoints,
    required this.currentPages,
    required this.onSubmit,
    super.key,
  });

  /// The sheet's title, naming the member.
  final String title;

  /// Current lifetime points, prefilled as the default target.
  final int currentPoints;

  /// Current lifetime pages, prefilled as the default target.
  final int currentPages;

  /// Performs the write. Null = accepted; a sentence = refusal to show inline.
  final Future<String?> Function({
    required int? pagesTarget,
    required int? pointsTarget,
    required bool autoPoints,
    required String reason,
  })
  onSubmit;

  @override
  State<MemberAdjustSheet> createState() => _MemberAdjustSheetState();
}

class _MemberAdjustSheetState extends State<MemberAdjustSheet> {
  late final TextEditingController _pages = TextEditingController(
    text: widget.currentPages.toString(),
  );
  late final TextEditingController _points = TextEditingController(
    text: widget.currentPoints.toString(),
  );
  final TextEditingController _reason = TextEditingController();
  bool _autoPoints = true;
  bool _busy = false;
  String? _error;

  static const int minReasonChars = 5;

  @override
  void initState() {
    super.initState();
    _pages.addListener(_changed);
    _points.addListener(_changed);
    _reason.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _pages
      ..removeListener(_changed)
      ..dispose();
    _points
      ..removeListener(_changed)
      ..dispose();
    _reason
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  int? get _pagesValue => int.tryParse(_pages.text.trim());

  bool get _pagesReduction {
    final target = _pagesValue;
    return target != null && target < widget.currentPages;
  }

  bool get _autoActive => _autoPoints && _pagesReduction;

  bool get _reasonOk => _reason.text.trim().length >= minReasonChars;

  Future<void> _send() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final pagesRaw = _pages.text.trim();
    final pointsRaw = _points.text.trim();
    final pagesValue = pagesRaw.isEmpty ? null : int.tryParse(pagesRaw);
    final pointsValue = pointsRaw.isEmpty ? null : int.tryParse(pointsRaw);
    final autoActive = _autoActive;

    if ((pagesRaw.isNotEmpty && pagesValue == null) ||
        (!autoActive && pointsRaw.isNotEmpty && pointsValue == null)) {
      setState(() => _error = l10n.adjustInvalidTarget);
      return;
    }

    final pagesTarget = pagesValue == widget.currentPages ? null : pagesValue;
    final pointsTarget = autoActive
        ? null
        : (pointsValue == widget.currentPoints ? null : pointsValue);

    if (pagesTarget == null && pointsTarget == null) {
      setState(() => _error = l10n.adjustNothingChanged);
      return;
    }
    if (!_reasonOk) {
      setState(() => _error = l10n.resetReasonTooShort);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    final refusal = await widget.onSubmit(
      pagesTarget: pagesTarget,
      pointsTarget: pointsTarget,
      autoPoints: autoActive,
      reason: _reason.text.trim(),
    );
    if (!mounted) return;
    if (refusal != null) {
      setState(() {
        _busy = false;
        _error = refusal;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final autoActive = _autoActive;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20.w,
          right: 20.w,
          top: 12.h,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16.h,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Icon(Lu.slidersHorizontal, size: 26, color: t.pri),
              SizedBox(height: 10.h),
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: KhatwaText.dialogTitle(t.ink),
              ),
              SizedBox(height: 6.h),
              Text(
                l10n.adjustHint,
                textAlign: TextAlign.center,
                style: KhatwaText.rowSub(t.muted),
              ),
              SizedBox(height: 12.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  l10n.adjustCurrentTotals(
                    widget.currentPoints,
                    widget.currentPages,
                  ),
                  textAlign: TextAlign.center,
                  style: KhatwaText.rowTitle(t.ink).copyWith(fontSize: 13),
                ),
              ),
              SizedBox(height: 14.h),
              TextField(
                key: const ValueKey('adjust-pages-field'),
                controller: _pages,
                maxLength: 9,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 14,
                  color: t.ink,
                ),
                decoration: InputDecoration(
                  labelText: l10n.adjustPagesLabel,
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
              ),
              SizedBox(height: 10.h),
              TextField(
                key: const ValueKey('adjust-points-field'),
                controller: _points,
                maxLength: 9,
                enabled: !_busy && !autoActive,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 14,
                  color: t.ink,
                ),
                decoration: InputDecoration(
                  labelText: l10n.adjustPointsLabel,
                  helperText: autoActive ? l10n.adjustPointsAutoHint : null,
                  helperMaxLines: 3,
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('adjust-auto-points'),
                contentPadding: EdgeInsets.zero,
                value: autoActive,
                onChanged: _pagesReduction && !_busy
                    ? (value) => setState(() => _autoPoints = value)
                    : null,
                title: Text(
                  l10n.adjustAutoPoints,
                  style: KhatwaText.rowTitle(t.ink).copyWith(fontSize: 13.5),
                ),
                subtitle: Text(
                  l10n.adjustAutoPointsHint,
                  style: KhatwaText.rowSub(t.muted),
                ),
              ),
              TextField(
                key: const ValueKey('adjust-reason-field'),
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
                  labelText: l10n.adjustReasonHint,
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...<Widget>[
                SizedBox(height: 8.h),
                Text(_error!, style: KhatwaText.rowSub(t.danger)),
              ],
              SizedBox(height: 12.h),
              KhatwaButton(
                label: l10n.confirm,
                icon: Lu.check,
                expand: true,
                busy: _busy,
                busyLabel: l10n.saving,
                onPressed: _busy ? null : () => unawaited(_send()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
