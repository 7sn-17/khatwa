import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Small soft-gold check badge. Shown only when an item is completed.
class AdhkarCompletionMark extends StatelessWidget {
  const AdhkarCompletionMark({
    super.key,
    required this.palette,
    required this.visible,
  });

  final AdhkarPalette palette;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, anim) => ScaleTransition(
        scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
        child: FadeTransition(opacity: anim, child: child),
      ),
      child: visible
          ? Container(
              key: const ValueKey('done'),
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: palette.checkFill,
                shape: BoxShape.circle,
                border: Border.all(color: palette.gold, width: 0.8),
              ),
              child: Icon(Lu.check, size: 18, color: palette.checkIcon),
            )
          : const SizedBox(key: ValueKey('pending'), width: 28, height: 28),
    );
  }
}
