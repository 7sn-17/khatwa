/// The single global font-size control: «Aa» with a minus and a plus.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_geometry.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The global dhikr-size control.
class FontSizeControls extends StatelessWidget {
  /// Creates the control.
  const FontSizeControls({
    required this.size,
    required this.onDecrease,
    required this.onIncrease,
    super.key,
  });

  /// The key a test finds the smaller control by.
  static const Key decreaseKey = ValueKey<String>('adhkarFontDecrease');

  /// The key a test finds the larger control by.
  static const Key increaseKey = ValueKey<String>('adhkarFontIncrease');

  /// The current size.
  final double size;

  /// Called to go one step smaller.
  final VoidCallback onDecrease;

  /// Called to go one step larger.
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _StepButton(
          buttonKey: decreaseKey,
          icon: Lu.minus,
          onTap: size > AdhkarGeometry.fontMin ? onDecrease : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Aa',
            style: AdhkarStyles.fontGlyph(AdhkarColors.text(t)),
          ),
        ),
        _StepButton(
          buttonKey: increaseKey,
          icon: Lu.plus,
          onTap: size < AdhkarGeometry.fontMax ? onIncrease : null,
        ),
      ],
    );
  }
}

/// One round step button.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.buttonKey,
    required this.icon,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final enabled = onTap != null;
    return Material(
      color: AdhkarColors.progressTrack(t),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: buttonKey,
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(
            icon,
            size: 18,
            color: enabled
                ? AdhkarColors.text(t)
                : AdhkarColors.muted(t).withValues(alpha: 0.5),
          ),
        ),
      ),
    );
  }
}
