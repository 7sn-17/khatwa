import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One global font control (affects every card). It is a single pill with a
/// clear `Aa` centre and obvious enabled / disabled ends.
class FontSizeControls extends StatelessWidget {
  const FontSizeControls({
    super.key,
    required this.palette,
    required this.onIncrease,
    required this.onDecrease,
    required this.canIncrease,
    required this.canDecrease,
  });

  final AdhkarPalette palette;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;
  final bool canIncrease;
  final bool canDecrease;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.progressTrack,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: palette.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: [
          _step(
            const ValueKey('font_decrease'),
            Lu.minus,
            canDecrease ? onDecrease : null,
            'تصغير الخط',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Text(
              'Aa',
              style: AdhkarStyles.footerLabel(palette).copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: palette.textPrimary,
                letterSpacing: 0.2,
              ),
            ),
          ),
          _step(
            const ValueKey('font_increase'),
            Lu.plus,
            canIncrease ? onIncrease : null,
            'تكبير الخط',
          ),
        ],
      ),
    );
  }

  Widget _step(Key key, IconData icon, VoidCallback? onTap, String tooltip) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: enabled ? palette.card : palette.progressTrack,
            border: Border.all(
              color: enabled
                  ? palette.goldHairline.withValues(alpha: 0.55)
                  : palette.divider,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: key,
              customBorder: const CircleBorder(),
              onTap: onTap,
              splashColor: palette.gold.withValues(alpha: 45 / 255),
              highlightColor: palette.gold.withValues(alpha: 25 / 255),
              child: Icon(
                icon,
                size: 20,
                color: enabled
                    ? palette.softGold
                    : palette.textMuted.withValues(alpha: 80 / 255),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
