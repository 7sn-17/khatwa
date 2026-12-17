import 'dart:async';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Asks the app admin for the one thing a reply is: some words, in public.
///
/// It **returns the text** and writes nothing — the board's own controller owns
/// the write, so a refusal can keep what was typed and say why. [previous] is
/// the reply already there, so it can be corrected rather than retyped.
Future<String?> showSuggestionReplySheet(
  BuildContext context, {
  required String title,
  String? previous,
}) => showKhatwaModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
  ),
  builder: (_) => SuggestionReplySheet(title: title, previous: previous),
);

/// The reply form itself.
class SuggestionReplySheet extends StatefulWidget {
  /// Creates the form.
  const SuggestionReplySheet({required this.title, this.previous, super.key});

  /// The suggestion's own title, so the admin sees what they are answering.
  final String title;

  /// A reply already published, when one exists.
  final String? previous;

  @override
  State<SuggestionReplySheet> createState() => _SuggestionReplySheetState();
}

class _SuggestionReplySheetState extends State<SuggestionReplySheet> {
  late final TextEditingController _reply = TextEditingController(
    text: widget.previous ?? '',
  );

  @override
  void initState() {
    super.initState();
    _reply.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  bool get _canSend => _reply.text.trim().isNotEmpty;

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
            Icon(LucideIcons.messageCircle, size: 26, color: t.pri),
            SizedBox(height: 10.h),
            Text(
              l10n.suggestionsReplyTitle,
              textAlign: TextAlign.center,
              style: KhatwaText.dialogTitle(t.ink),
            ),
            SizedBox(height: 5.h),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: KhatwaText.rowTitle(t.ink),
            ),
            SizedBox(height: 6.h),
            Text(
              l10n.suggestionsReplyBody,
              textAlign: TextAlign.center,
              style: KhatwaText.rowSub(t.muted),
            ),
            SizedBox(height: 14.h),
            TextField(
              controller: _reply,
              maxLines: 4,
              maxLength: 500,
              autofocus: true,
              textInputAction: TextInputAction.newline,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 14,
                color: t.ink,
              ),
              decoration: InputDecoration(
                labelText: l10n.suggestionsReplyHint,
                counterText: '',
                border: const OutlineInputBorder(),
              ),
            ),
            SizedBox(height: 16.h),
            KhatwaButton(
              label: l10n.confirm,
              icon: LucideIcons.send,
              expand: true,
              onPressed: _canSend
                  ? () => Navigator.of(context).pop(_reply.text.trim())
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
