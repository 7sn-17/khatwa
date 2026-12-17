/// The gold check that appears at a card's top-right when its count reaches
/// zero.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_geometry.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The completion badge.
class AdhkarCompletionMark extends StatelessWidget {
  /// Creates the badge.
  const AdhkarCompletionMark({super.key});

  /// The key a test finds the badge by.
  static const Key markKey = ValueKey<String>('adhkarCompletionMark');

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      key: markKey,
      width: AdhkarGeometry.markSize,
      height: AdhkarGeometry.markSize,
      decoration: BoxDecoration(
        color: AdhkarColors.gold(t),
        shape: BoxShape.circle,
      ),
      child: Icon(Lu.check, size: 17, color: AdhkarColors.headerScrim(t)),
    );
  }
}
