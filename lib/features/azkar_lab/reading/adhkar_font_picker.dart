import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_fonts.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The font-type button that lives in the floating reading bar.
class AdhkarFontButton extends StatelessWidget {
  const AdhkarFontButton({
    super.key,
    required this.palette,
    required this.family,
    required this.onTap,
  });

  final AdhkarPalette palette;
  final String family;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final option = adhkarFontOptionFor(family);
    return Tooltip(
      message: l10n.adhkarFontPicker,
      child: Semantics(
        button: true,
        label: l10n.adhkarFontPicker,
        child: Material(
          color: palette.progressTrack,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: const ValueKey('font_family'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              constraints: const BoxConstraints(minHeight: 42),
              padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 8, 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: palette.divider),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Lu.type, size: 17, color: palette.softGold),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AdhkarStyles.footerLabel(palette)
                          .copyWith(fontSize: 13, height: 1.2),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Lu.chevronDown, size: 15, color: palette.textMuted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the font-type picker. A tap applies the font immediately and persists
/// it through the reading screen's progress service.
Future<void> showAdhkarFontPicker(
  BuildContext context, {
  required String selected,
  required ValueChanged<String> onSelected,
}) {
  final l10n = AppLocalizations.of(context);
  return showKhatwaDialog<void>(
    context,
    barrierLabel: l10n.close,
    builder: (dialogContext) {
      final palette = AdhkarPalette.fromTokens(KhatwaTokens.of(dialogContext));
      return Directionality(
        textDirection: TextDirection.rtl,
        child: KhatwaDialogCard(
          icon: Lu.type,
          title: l10n.adhkarFontTitle,
          subtitle: l10n.adhkarFontSubtitle,
          onClose: () => Navigator.of(dialogContext).pop(),
          closeLabel: l10n.close,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final option in kAdhkarFontOptions) ...<Widget>[
                _FontOptionTile(
                  option: option,
                  selected: option.family == selected,
                  palette: palette,
                  sample: l10n.adhkarFontPreview,
                  onTap: () {
                    Navigator.of(dialogContext).pop();
                    onSelected(option.family);
                  },
                ),
                if (option != kAdhkarFontOptions.last)
                  const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _FontOptionTile extends StatelessWidget {
  const _FontOptionTile({
    required this.option,
    required this.selected,
    required this.palette,
    required this.sample,
    required this.onTap,
  });

  final AdhkarFontOption option;
  final bool selected;
  final AdhkarPalette palette;
  final String sample;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.cardCompleted : palette.progressTrack,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: ValueKey('font_option_${option.family}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? palette.gold
                  : palette.divider.withValues(alpha: 0.8),
              width: selected ? 1.3 : 0.8,
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      sample,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.rtl,
                      style: AdhkarStyles.adhkarText(
                        palette,
                        fontSize: 22,
                        completed: false,
                        fontFamily: option.family,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AdhkarStyles.footerLabel(palette)
                          .copyWith(fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Lu.circleCheck,
                size: 20,
                color: selected ? palette.gold : Colors.transparent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
