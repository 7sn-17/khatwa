import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/suggestions/suggestion_copy.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The admin's tools under one card: the state control and the delete.
///
/// This widget is only ever built for the app admin, and only while admin mode
/// is on, so a regular member's tree has no trace of it — not a disabled
/// button, not a gap.
class AdminSuggestionControls extends StatelessWidget {
  /// Builds the tools for one suggestion.
  const AdminSuggestionControls({
    required this.suggestion,
    required this.onStatus,
    required this.onReply,
    required this.onDelete,
    this.busy = false,
    super.key,
  });

  /// The suggestion these tools act on.
  final Suggestion suggestion;

  /// Asks for a new state. The current one is never sent.
  final ValueChanged<SuggestionStatus> onStatus;

  /// Asks for a reply — the words the whole board will read.
  final VoidCallback onReply;

  /// Asks for a delete (the screen confirms first).
  final VoidCallback onDelete;

  /// A write for this card is in flight: every control is dead until the
  /// server answers, so two changes cannot race.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 380;
    final wash = Color.alphaBlend(
      KhatwaColors.gold.withValues(alpha: t.isDark ? 0.12 : 0.07),
      t.card,
    );
    return Opacity(
      opacity: busy ? 0.6 : 1,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: wash,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.gold2.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(LucideIcons.shield, size: 14, color: t.goldText),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    l10n.suggestionsAdminAction,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: t.goldText,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.suggestionsAdminStatus(
                      suggestionStatusLabel(l10n, suggestion.status),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 11,
                      color: t.muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: <Widget>[
                Expanded(
                  child: _StatusOption(
                    status: SuggestionStatus.open,
                    icon: LucideIcons.clock,
                    current: suggestion.status,
                    narrow: narrow,
                    onTap: busy ? null : onStatus,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: _StatusOption(
                    status: SuggestionStatus.inProgress,
                    icon: LucideIcons.wrench,
                    current: suggestion.status,
                    narrow: narrow,
                    onTap: busy ? null : onStatus,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: _StatusOption(
                    status: SuggestionStatus.done,
                    icon: LucideIcons.check,
                    current: suggestion.status,
                    narrow: narrow,
                    onTap: busy ? null : onStatus,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // The reply is the board's own voice: it lands on every member's
            // card, so it sits beside the state control rather than under the
            // delete button.
            KhatwaButton(
              label: l10n.suggestionsReplyAction,
              icon: LucideIcons.messageCircle,
              kind: KhatwaButtonKind.soft,
              expand: true,
              height: 44,
              onPressed: busy ? null : onReply,
            ),
            const SizedBox(height: 8),
            KhatwaDeleteButton(
              label: l10n.suggestionsAdminDelete,
              onPressed: busy ? null : onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the three states. The selected one carries its own colour — soft
/// green for new, gold for in progress, emerald for implemented — and the tap
/// on it does nothing.
class _StatusOption extends StatelessWidget {
  const _StatusOption({
    required this.status,
    required this.icon,
    required this.current,
    required this.narrow,
    required this.onTap,
  });

  final SuggestionStatus status;
  final IconData icon;
  final SuggestionStatus current;
  final bool narrow;
  final ValueChanged<SuggestionStatus>? onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final selected = status == current;
    final (Color background, Color ink, Color border) = switch (status) {
      SuggestionStatus.open => (
        selected ? t.soft : Colors.transparent,
        selected ? t.pri : t.muted,
        selected ? t.pri.withValues(alpha: 0.4) : t.line,
      ),
      SuggestionStatus.inProgress => (
        selected ? KhatwaColors.gold : Colors.transparent,
        selected ? const Color(0xFF1B1405) : t.muted,
        selected ? KhatwaColors.gold : t.line,
      ),
      SuggestionStatus.done => (
        selected ? t.pri : Colors.transparent,
        selected
            ? (t.isDark ? const Color(0xFF07332B) : Colors.white)
            : t.muted,
        selected ? t.pri : t.line,
      ),
    };
    final label = suggestionStatusLabel(l10n, status);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: KhatwaPressScale(
        pressedScale: 0.96,
        child: GestureDetector(
          // Tapping the state it already is does nothing at all.
          onTap: selected || onTap == null ? null : () => onTap!(status),
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: narrow ? 14 : 16, color: ink),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: narrow ? 11.5 : 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: ink,
                      fontFamily: AppTheme.fontFamily,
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
}

/// The admin's red delete, full width under the state control.
class KhatwaDeleteButton extends StatelessWidget {
  /// Builds the button.
  const KhatwaDeleteButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  /// «حذف الاقتراح».
  final String label;

  /// Null while a write is in flight: the button is then dead, never "coming
  /// soon".
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final live = onPressed != null;
    return Opacity(
      opacity: live ? 1 : 0.5,
      child: KhatwaPressScale(
        child: GestureDetector(
          onTap: onPressed,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.isDark
                  ? const Color(0xFF331A16)
                  : const Color(0xFFFDECEA),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: KhatwaColors.danger.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const Icon(
                  LucideIcons.trash2,
                  size: 16,
                  color: KhatwaColors.danger,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: KhatwaColors.danger,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
