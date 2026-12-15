import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/suggestions_provider.dart';
import 'package:khatwa/ui/screens/suggestions/suggestion_copy.dart';
import 'package:khatwa/ui/widgets/design/khatwa_megaphone.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The send sheet: the four kinds, two fields, the counters and the one button.
///
/// It keeps its draft while it is open — a refusal leaves every letter exactly
/// where the member typed it — and it closes **itself** only after the server
/// confirms, handing the created suggestion back so the board can show it
/// without a reload.
class SendSuggestionSheet extends ConsumerStatefulWidget {
  /// Creates the sheet's state.
  const SendSuggestionSheet({super.key, this.onSubmit});

  /// The sheet's submit, when a test drives it without a backend. Production
  /// leaves it null and the repository provider is used.
  ///
  /// A seam exists at all because overriding the provider in a widget test
  /// trips `riverpod_lint`'s scoped-provider rule, and weakening the test would
  /// be worse than one optional field.
  final Future<Suggestion> Function({
    required String title,
    required String body,
    required SuggestionCategory category,
  })?
  onSubmit;

  /// Opens the sheet and returns what was created, or null if it was closed.
  static Future<Suggestion?> show(
    BuildContext context, {
    Future<Suggestion> Function({
      required String title,
      required String body,
      required SuggestionCategory category,
    })?
    onSubmit,
  }) => showKhatwaSheet<Suggestion>(
    context,
    builder: (_) => SendSuggestionSheet(onSubmit: onSubmit),
  );

  @override
  ConsumerState<SendSuggestionSheet> createState() =>
      _SendSuggestionSheetState();
}

class _SendSuggestionSheetState extends ConsumerState<SendSuggestionSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _body = TextEditingController();
  SuggestionCategory _category = SuggestionCategory.newFeature;
  bool _sending = false;
  String? _error;

  /// Whether the title already satisfies the server's own minimum (8
  /// characters, trimmed). It drives the hint beside the button, **not** the
  /// button itself: a tap that is refused must say why, never do nothing.
  bool get _ready => _title.text.trim().length >= 8;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final l10n = AppLocalizations.of(context);
    // The server's rule, stated before the request rather than answered by it:
    // a button that silently does nothing reads as broken, and that is exactly
    // how it was reported.
    if (_title.text.trim().length < 8) {
      setState(() => _error = l10n.suggestionsErrorTitleShort);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final submit = widget.onSubmit;
    try {
      final created = submit != null
          ? await submit(
              title: _title.text.trim(),
              body: _body.text.trim(),
              category: _category,
            )
          : await ref
                .read(suggestionsRepositoryProvider)
                .create(
                  title: _title.text.trim(),
                  body: _body.text.trim(),
                  category: _category,
                );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        // The draft stays: a refusal must not cost the member their words.
        _error = suggestionErrorText(l10n, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = t.isDark;
    final onGreen = isDark ? const Color(0xFF07332B) : Colors.white;
    // The button answers every tap: it is dead only while its own request is
    // in flight, which is the one state where a second post would be a bug.
    final enabled = !_sending;
    return PopScope(
      // The server has not answered yet: neither the barrier nor the back
      // button may close the sheet under the request.
      canPop: !_sending,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              KhatwaMegaphone(color: t.pri, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.suggestionsSendTitle,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            l10n.suggestionsSendBody,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.85,
              color: t.muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final category in SuggestionCategory.values)
                _CategoryChip(
                  label: suggestionCategoryLabel(l10n, category),
                  selected: _category == category,
                  onTap: () => setState(() => _category = category),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _Label(text: l10n.suggestionsTitleField),
          const SizedBox(height: 6),
          TextField(
            controller: _title,
            maxLength: 60,
            textInputAction: TextInputAction.next,
            style: _fieldStyle(t),
            cursorColor: t.pri,
            onChanged: (_) => setState(() => _error = null),
            decoration: _decoration(
              t,
              hint: l10n.suggestionsTitleHint,
              // 21px line + 2×17 padding ≈ the design's 54dp floor.
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 17),
            ),
          ),
          const SizedBox(height: 4),
          _Label(text: l10n.suggestionsBodyField),
          const SizedBox(height: 6),
          TextField(
            controller: _body,
            maxLength: 300,
            minLines: 4,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            style: _fieldStyle(t),
            cursorColor: t.pri,
            onChanged: (_) => setState(() => _error = null),
            decoration: _decoration(
              t,
              hint: l10n.suggestionsBodyHint,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Icon(
                _ready ? LucideIcons.circleCheck : LucideIcons.info,
                size: 13,
                color: _ready ? t.pri : t.muted,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  _ready ? l10n.suggestionsReady : l10n.suggestionsNotReady,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.7,
                    color: _ready ? t.pri : t.muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(
                fontSize: 12,
                height: 1.7,
                color: KhatwaColors.danger,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          const SizedBox(height: 12),
          KhatwaPressScale(
            pressedScale: 0.96,
            child: GestureDetector(
              onTap: enabled ? () => unawaited(_submit()) : null,
              behavior: HitTestBehavior.opaque,
              child: Opacity(
                opacity: enabled ? 1 : 0.45,
                child: Container(
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.pri,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (_sending)
                        KhatwaSpinner(color: onGreen, size: 19)
                      else
                        Icon(LucideIcons.send, size: 18, color: onGreen),
                      const SizedBox(width: 8),
                      Text(
                        _sending
                            ? l10n.suggestionsSending
                            : l10n.suggestionsSubmit,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: onGreen,
                          fontFamily: AppTheme.fontFamily,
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
    );
  }

  static TextStyle _fieldStyle(KhatwaTokens t) => TextStyle(
    fontSize: 15,
    height: 1.5,
    color: t.ink,
    fontFamily: AppTheme.fontFamily,
  );

  static InputDecoration _decoration(
    KhatwaTokens t, {
    required String hint,
    required EdgeInsets padding,
  }) => InputDecoration(
    hintText: hint,
    hintMaxLines: 2,
    hintStyle: TextStyle(
      fontSize: 13.5,
      color: t.muted.withValues(alpha: 0.8),
      fontFamily: AppTheme.fontFamily,
    ),
    filled: true,
    fillColor: t.bg,
    contentPadding: padding,
    counterStyle: TextStyle(
      fontSize: 10.5,
      color: t.muted,
      fontFamily: AppTheme.fontFamily,
    ),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide(color: t.line, width: 1.5),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide(color: t.line, width: 1.5),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide(color: t.pri, width: 1.5),
    ),
  );
}

/// A small field label above its box.
class _Label extends StatelessWidget {
  const _Label({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: t.ink,
        fontFamily: AppTheme.fontFamily,
      ),
    );
  }
}

/// One of the four kinds. Selected is filled green; the rest are outlined.
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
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
    final onGreen = t.isDark ? const Color(0xFF07332B) : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? t.pri : t.bg,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: selected ? t.pri : t.line, width: 1.5),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? onGreen : t.muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ),
      ),
    );
  }
}
