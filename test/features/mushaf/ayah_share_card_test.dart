import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/presentation/share_ayah_card.dart';
import 'package:material_ui/material_ui.dart';

const TextStyle _style = TextStyle(
  fontFamily: 'IBM Plex Sans Arabic',
  fontSize: MushafAyahCard.glyphSize,
  height: 1.95,
  color: MushafAyahCard.ink,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the card grows with the ayah, and never collapses', () {
    final short = MushafAyahCard.heightFor('قل هو الله أحد', _style);
    final long = MushafAyahCard.heightFor(
      'الله لا إله إلا هو الحي القيوم لا تأخذه سنة ولا نوم له ما في '
      'السماوات وما في الأرض من ذا الذي يشفع عنده إلا بإذنه يعلم ما بين '
      'أيديهم وما خلفهم ولا يحيطون بشيء من علمه إلا بما شاء',
      _style,
    );
    expect(long, greaterThan(short));
    // Even a one-word ayah keeps a card, not a strip — and a short one is not
    // pushed up the card with a void under it: the composition is centred.
    expect(
      MushafAyahCard.heightFor('مدهامتان', _style),
      greaterThanOrEqualTo(MushafAyahCard.minHeight),
    );
    expect(MushafAyahCard.minHeight, greaterThan(600));
  });

  test('the card is wide, and its paper is not its accent', () {
    expect(MushafAyahCard.width, 1080);
    expect(MushafAyahCard.paper, isNot(MushafAyahCard.accent));
    // A shared card is read in someone else's chat: the ground is paper, not a
    // deep green that could vanish on a dark theme.
    expect(MushafAyahCard.paper.computeLuminance(), greaterThan(0.8));
  });
}
