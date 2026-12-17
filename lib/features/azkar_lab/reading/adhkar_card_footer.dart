/// A card's footer: the repetition control on the physical right and the share
/// control on the physical left, in two equal halves with a one-pixel divider.
///
/// The repetition half is **first** in the RTL row, which places it on the
/// right; the share half is second, on the left. Share never changes a count,
/// and the repetition half is inert once the count reaches zero.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_geometry.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One card's footer.
class AdhkarCardFooter extends StatelessWidget {
  /// Creates the footer.
  const AdhkarCardFooter({
    required this.remaining,
    required this.onRepeat,
    required this.onShare,
    super.key,
  });

  /// The key a test finds the repetition half by.
  static const Key repeatKey = ValueKey<String>('adhkarFooterRepeat');

  /// The key a test finds the share half by.
  static const Key shareKey = ValueKey<String>('adhkarFooterShare');

  /// How many repetitions are left.
  final int remaining;

  /// Called when the repetition half is tapped.
  final VoidCallback onRepeat;

  /// Called when the share half is tapped.
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final repeatEnabled = remaining > 0;
    return Container(
      height: AdhkarGeometry.footerHeight,
      decoration: BoxDecoration(
        color: AdhkarColors.footer(t),
        border: Border(
          top: BorderSide(color: AdhkarColors.divider(t), width: 0.8),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _Half(
              halfKey: repeatKey,
              icon: Lu.rotateCw,
              label: 'التكرار',
              trailing: remaining.toString(),
              enabled: repeatEnabled,
              onTap: repeatEnabled ? onRepeat : null,
            ),
          ),
          Container(width: 1, height: 24, color: AdhkarColors.divider(t)),
          Expanded(
            child: _Half(
              halfKey: shareKey,
              icon: Lu.share2,
              label: 'مشاركة',
              enabled: true,
              onTap: onShare,
            ),
          ),
        ],
      ),
    );
  }
}

/// One tappable half of the footer.
class _Half extends StatelessWidget {
  const _Half({
    required this.halfKey,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.trailing,
  });

  final Key halfKey;
  final IconData icon;
  final String label;
  final String? trailing;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final ink = AdhkarColors.muted(t);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: halfKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 17, color: ink),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AdhkarStyles.footerLabel(ink, enabled: enabled),
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: 6),
                _Count(text: trailing!, enabled: enabled),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The remaining repetitions, in a small gold pill.
class _Count extends StatelessWidget {
  const _Count({required this.text, required this.enabled});

  final String text;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AdhkarColors.gold(t).withValues(alpha: enabled ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: AdhkarStyles.footerLabel(
          AdhkarColors.goldText(t),
          enabled: enabled,
        ),
      ),
    );
  }
}
