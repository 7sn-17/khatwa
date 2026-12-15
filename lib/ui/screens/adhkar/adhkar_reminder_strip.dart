import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_ornament.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The quiet sentence the design closes the Adhkar screen with: a bulb, the
/// words, and the same gold ornament the hero uses.
///
/// It is a reminder, not a control: it writes nothing and is not tappable. Its
/// surface follows the **active theme** (`t.card` / `t.line` / `t.goldText`) —
/// it is not on a photo, so it must not borrow the photo overlay palette.
class AdhkarReminderStrip extends StatelessWidget {
  /// Creates the strip.
  const AdhkarReminderStrip({required this.text, super.key});

  /// The sentence to show.
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(KhatwaRadii.card),
        border: Border.all(color: t.line),
      ),
      child: Row(
        children: <Widget>[
          Icon(AdhkarIcons.reminder, size: 22, color: t.goldText),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  text,
                  textAlign: TextAlign.start,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: 6),
                AdhkarOrnamentDivider(
                  color: t.gold2,
                  lineAlpha: 0.5,
                  diamondSize: 5,
                  width: 60,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
