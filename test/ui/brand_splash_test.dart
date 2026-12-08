import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/ui/screens/splash/brand_splash.dart';

void main() {
  testWidgets('writes the word, then calls onFinished', (tester) async {
    var finished = false;

    await tester.pumpWidget(BrandSplash(onFinished: () => finished = true));

    // The word is revealed by the gradient mask, so it is present throughout.
    expect(find.text('خطوة'), findsOneWidget);
    expect(finished, isFalse);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump();

    expect(finished, isTrue);
  });
}
