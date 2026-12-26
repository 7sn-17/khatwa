import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:material_ui/material_ui.dart';

/// The ONE overall progress indicator for the whole collection.
class OverallProgress extends StatelessWidget {
  const OverallProgress({
    super.key,
    required this.completed,
    required this.total,
    required this.palette,
  });

  final int completed;
  final int total;
  final AdhkarPalette palette;

  @override
  Widget build(BuildContext context) {
    final value = total == 0 ? 0.0 : completed / total;
    final percent = (value * 100).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          textDirection: TextDirection.rtl,
          children: [
            Expanded(
              child: Text(
                'تم إنجاز $completed من $total',
                key: const ValueKey('progress_text'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AdhkarStyles.footerLabel(palette).copyWith(fontSize: 14),
              ),
            ),
            Text(
              '$percent%',
              key: const ValueKey('progress_percent'),
              style: AdhkarStyles.footerCount(palette).copyWith(fontSize: 14),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value),
            duration: (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            builder: (context, value, child) => LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: palette.progressTrack,
              valueColor: AlwaysStoppedAnimation(palette.progressFill),
            ),
          ),
        ),
      ],
    );
  }
}
