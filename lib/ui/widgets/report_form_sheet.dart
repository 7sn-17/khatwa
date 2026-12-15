import 'dart:async';

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the one report form the app has.
///
/// The reported member's name is shown as context («الإبلاغ عن {name}») and is
/// never asked for, because the reporter already tapped that member; only what
/// is unknown is asked — the category the reporter picks, the reason, and the
/// details. Nothing is sent until the form is valid, and a refusal keeps what
/// was typed.
///
/// The same form serves both scopes: a report inside a group (`report_member`,
/// which reaches that group's admin) and a report against a member the caller
/// shares no group with (`report_user_global`, which only the app admin reads).
/// The scope lives in the caller's [onSubmit], never in the form.
Future<void> showReportFormSheet(
  BuildContext context, {
  required String userId,
  required String memberName,
  required Future<bool> Function(String category, String reason, String details)
  onSubmit,
  String? avatarUrl,
}) => showKhatwaModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => ReportFormSheet(
    userId: userId,
    memberName: memberName,
    avatarUrl: avatarUrl,
    onSubmit: onSubmit,
  ),
);

/// The report form itself: category, reason, details, and one submit.
class ReportFormSheet extends StatefulWidget {
  /// Creates the form.
  const ReportFormSheet({
    required this.userId,
    required this.memberName,
    required this.onSubmit,
    this.avatarUrl,
    super.key,
  });

  /// Who is being reported — used only for their own colour when they have no
  /// photo, and as the id the caller's submit needs.
  final String userId;

  /// The name shown as context, never asked for.
  final String memberName;

  /// Their photo, if they have one.
  final String? avatarUrl;

  /// Called with (category, reason, details) when the form is valid.
  final Future<bool> Function(String category, String reason, String details)
  onSubmit;

  @override
  State<ReportFormSheet> createState() => ReportFormSheetState();
}

class ReportFormSheetState extends State<ReportFormSheet> {
  /// All preset reasons, "أخرى" last — the same wording the
  /// admin sees next to the reported name in the Reports list.
  List<String> _reasons(AppLocalizations l10n) => <String>[
    l10n.reportReasonBadName,
    l10n.reportReasonAnnoyingMembers,
    l10n.reportReasonRuleViolation,
    l10n.reportReasonInappropriateContent,
    l10n.reportReasonSpam,
    l10n.reportReasonImpersonation,
    l10n.reportReasonHarassingMember,
    l10n.reportReasonDisrespectingWird,
    l10n.reportReasonHarmfulLinks,
    l10n.reportReasonOther,
  ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _detailsController = TextEditingController();
  String? _reason;

  /// The category the reporter picked. The queue groups and labels by it, so
  /// it is the reporter's own choice — never derived from the reason here.
  String? _category;

  /// The five categories the schema allows.
  static const List<String> _categoryValues = <String>[
    'inappropriate',
    'harassment',
    'spam',
    'cheating',
    'other',
  ];

  String _categoryLabel(AppLocalizations l10n, String value) => switch (value) {
    'inappropriate' => l10n.categoryInappropriate,
    'harassment' => l10n.categoryHarassment,
    'spam' => l10n.categorySpam,
    'cheating' => l10n.categoryCheating,
    _ => l10n.categoryOther,
  };

  /// The report is with the server: the button is dead until it answers.
  bool _sending = false;

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  /// The sheet closes and celebrates only once the server accepted it; a
  /// refusal stays on this sheet with the typed details kept.
  Future<void> _submit() async {
    if (_sending) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final category = _category!;
    final reason = _reason!;
    final details = _detailsController.text;
    setState(() => _sending = true);
    final accepted = await widget.onSubmit(category, reason, details);
    if (!mounted) return;
    setState(() => _sending = false);
    if (!accepted) return;
    final l10n = AppLocalizations.of(context);
    KhatwaToast.show(
      context,
      title: l10n.reportSentTitle,
      detail: l10n.reportSentMessage(widget.memberName),
      type: ToastType.success,
      // HTML: the report toast carries the flag icon.
      icon: LucideIcons.flag,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final fill = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final isOther = _reason == l10n.reportReasonOther;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? KhatwaColors.darkCard : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          22 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const _SheetGrabHandle(),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    KhatwaAvatar(
                      name: widget.memberName,
                      backgroundColor: uiMemberColor(widget.userId),
                      imageUrl: widget.avatarUrl,
                      size: 48,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          // Name shown as context only — never asked.
                          Text(
                            l10n.reportFormTitle(widget.memberName),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: ink,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.reportFormMessage(widget.memberName),
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.7,
                              color: muted,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                // The category is the reporter's own choice, and the queue
                // groups and labels by it. It is required, and it is what the
                // server stores — «أخرى» is kept only when it was picked.
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: InputDecoration(
                    labelText: l10n.reportCategoryLabel,
                    filled: true,
                    fillColor: fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                  style: TextStyle(
                    fontSize: 15,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                  icon: const Icon(LucideIcons.chevronDown, size: 20),
                  // The field must give the selected label the width and let it
                  // ellipsise: without `isExpanded` the longest category (and
                  // the longest reason) overflow the row by ~20px on a phone,
                  // and an overflow is stripes, not a clipped label.
                  isExpanded: true,
                  items: _categoryValues
                      .map(
                        (value) => DropdownMenuItem<String>(
                          value: value,
                          child: Text(
                            _categoryLabel(l10n, value),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    setState(() => _category = value);
                  },
                  validator: (value) =>
                      value == null ? l10n.reportCategoryRequired : null,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _reason,
                  decoration: InputDecoration(
                    labelText: l10n.reportReasonLabel,
                    hintText: l10n.reportReasonHint,
                    filled: true,
                    fillColor: fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                  style: TextStyle(
                    fontSize: 15,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                  icon: const Icon(LucideIcons.chevronDown, size: 20),
                  isExpanded: true,
                  items: _reasons(l10n)
                      .map(
                        (reason) => DropdownMenuItem<String>(
                          value: reason,
                          child: Text(reason, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    setState(() => _reason = value);
                  },
                  validator: (value) =>
                      value == null ? l10n.reportReasonRequired : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _detailsController,
                  minLines: 3,
                  maxLines: 5,
                  style: TextStyle(
                    fontSize: 15,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                  decoration: InputDecoration(
                    labelText: isOther
                        ? l10n.reportDetailsRequiredLabel
                        : l10n.reportDetailsOptionalLabel,
                    hintText: isOther
                        ? l10n.reportDetailsHint
                        : l10n.reportDetailsOptionalHint,
                    filled: true,
                    fillColor: fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: line),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                  validator: (value) {
                    // Details are OPTIONAL for the preset reasons,
                    // REQUIRED only when the reason is "أخرى".
                    if (isOther && (value == null || value.trim().isEmpty)) {
                      return l10n.reportDetailsRequired;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 18),
                KhatwaGoldButton(
                  label: l10n.reportSubmitLabel,
                  icon: LucideIcons.send,
                  onPressed: _sending ? null : () => unawaited(_submit()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The quiet row that opens the report form for one member.
///
/// A row rather than a filled button on purpose: reporting is an escape hatch,
/// not the point of the screen. It is drawn only where a report is possible —
/// the caller decides that, and the server refuses the rest.
class ReportMemberAction extends StatelessWidget {
  /// Creates the row.
  const ReportMemberAction({required this.onPressed, super.key});

  /// What a tap does; null while something is in flight.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(LucideIcons.flag, size: 18),
      label: Text(AppLocalizations.of(context).reportMemberAction),
      style: TextButton.styleFrom(
        foregroundColor: isDark
            ? KhatwaColors.darkMuted
            : KhatwaColors.lightMuted,
        textStyle: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          fontFamily: AppTheme.fontFamily,
        ),
        padding: const EdgeInsets.symmetric(vertical: 10),
      ),
    );
  }
}

/// The sheet's grab handle.
class _SheetGrabHandle extends StatelessWidget {
  const _SheetGrabHandle();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Container(
        width: 44,
        height: 5,
        decoration: BoxDecoration(
          color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}
