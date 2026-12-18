import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// ONE global font control (affects every card). Lives beside the progress.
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.rtl,
      children: [
        _btn(
          const ValueKey('font_increase'),
          Lu.plus,
          canIncrease ? onIncrease : null,
          'تكبير الخط',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Aa',
            style: AdhkarStyles.footerLabel(palette)
                .copyWith(fontSize: 16, color: palette.softGold),
          ),
        ),
        _btn(
          const ValueKey('font_decrease'),
          Lu.minus,
          canDecrease ? onDecrease : null,
          'تصغير الخط',
        ),
      ],
    );
  }

  Widget _btn(Key key, IconData icon, VoidCallback? onTap, String tooltip) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.progressTrack,
        shape: CircleBorder(
          side: BorderSide(color: palette.divider, width: 0.8),
        ),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              icon,
              size: 20,
              color: enabled
                  ? palette.softGold
                  : palette.textMuted.withValues(alpha: 90 / 255),
            ),
          ),
        ),
      ),
    );
  }
}
