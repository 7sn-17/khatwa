import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/ui/widgets/design/fit_name.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget host({
    required String name,
    required double width,
    double textScale = 1.6,
  }) => MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Center(
          child: SizedBox(
            width: width,
            child: KhatwaFitName(
              name,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'long Arabic and Latin names fit their column at a large text scale',
    (tester) async {
      for (final name in <String>[
        'Farah Mohammed Alabdullah',
        'عبد الرحمن محمد الأنصاري',
        'Alexandria Bartholomew Farah',
      ]) {
        await tester.pumpWidget(host(name: name, width: 132));
        await tester.pump();
        final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
        expect(paragraph.didExceedMaxLines, isFalse, reason: name);
        final text = tester.widget<Text>(find.text(name));
        expect(text.maxLines, lessThanOrEqualTo(2), reason: name);
        expect(text.style!.fontSize!, lessThan(16), reason: name);
      }
    },
  );

  testWidgets('an extreme name still respects the two-line readable floor', (
    tester,
  ) async {
    const extreme = 'Farah Mohammed Alabdullah Al-Hasani Al-Qurashi Al-Omari';
    await tester.pumpWidget(host(name: extreme, width: 132));
    await tester.pump();
    final text = tester.widget<Text>(find.text(extreme));
    expect(text.maxLines, 2);
    expect(text.style!.fontSize!, lessThanOrEqualTo(16));
    // The minimum effective size is 10 px at 1.6 scale: 6.25 logical px.
    expect(text.style!.fontSize!, greaterThanOrEqualTo(6.2));
  });
}
