/// The screen's **one** progress bar, shown in the fixed bottom bar.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:material_ui/material_ui.dart';

/// «تم إنجاز X من Y» with one bar and the percentage.
class OverallProgress extends StatelessWidget {
  /// Creates the progress block.
  const OverallProgress({required this.done, required this.total, super.key});

  /// The key a test finds the single bar by.
  static const Key barKey = ValueKey<String>('adhkarOverallProgress');

  /// How many cards are complete.
  final int done;

  /// How many cards the collection has.
  final int total;

  /// The completed fraction, clamped to `0..1`.
  double get value {
    if (total <= 0) return 0;
    return (done / total).clamp(0.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final percent = (value * 100).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Flexible(
              child: Text(
                'تم إنجاز $done من $total',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AdhkarStyles.progressCount(AdhkarColors.muted(t)),
              ),
            ),
            const Spacer(),
            Text(
              '$percent%',
              style: AdhkarStyles.progressPercent(AdhkarColors.goldText(t)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            key: barKey,
            value: value,
            minHeight: 6,
            backgroundColor: AdhkarColors.progressTrack(t),
            color: AdhkarColors.progressFill(t),
          ),
        ),
      ],
    );
  }
}
