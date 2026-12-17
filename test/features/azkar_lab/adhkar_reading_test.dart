/// Widget tests for the Azkar Lab's reading screen.
///
/// They exercise the behaviours the design fixes: the repeat counter never goes
/// below zero, the completion mark appears at zero while the text stays, share
/// never changes a count, the global font control moves every card, there is
/// exactly one progress bar, the bottom bar never covers the last card, and the
/// footer puts repetition on the physical right.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card_footer.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_completion_mark.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/features/azkar_lab/reading/font_size_controls.dart';
import 'package:khatwa/features/azkar_lab/reading/overall_progress.dart';
import 'package:material_ui/material_ui.dart';

const String _first = 'سُبْحَانَ اللَّهِ';
const String _second = 'الْحَمْدُ لِلَّهِ';

AdhkarCollection _collection({int repeat = 3, String? longText}) =>
    AdhkarCollection(
      id: 'test',
      title: 'عنوان المجموعة',
      subtitle: 'وصف المجموعة',
      items: <AdhkarItem>[
        AdhkarItem(
          id: 'a',
          collectionId: 'test',
          text: longText ?? _first,
          repeat: repeat,
        ),
        const AdhkarItem(
          id: 'b',
          collectionId: 'test',
          text: _second,
          repeat: 1,
        ),
      ],
    );

Future<void> _pump(
  WidgetTester tester,
  AdhkarCollection collection, {
  ValueChanged<String>? onShare,
  double fontSize = 26,
  Size size = const Size(392.73, 800.73),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: AdhkarReadingScreen(
        collection: collection,
        onShareText: onShare,
        initialFontSize: fontSize,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('repeat decrements, stops at zero, marks completion', (
    tester,
  ) async {
    await _pump(tester, _collection(repeat: 3));

    expect(find.byKey(AdhkarCompletionMark.markKey), findsNothing);
    expect(find.text(_first), findsOneWidget);

    final repeatHalf = find.byKey(AdhkarCardFooter.repeatKey).first;
    await tester.tap(repeatHalf);
    await tester.pump();
    await tester.tap(repeatHalf);
    await tester.pump();
    expect(find.byKey(AdhkarCompletionMark.markKey), findsNothing);

    await tester.tap(repeatHalf);
    await tester.pump();
    expect(find.byKey(AdhkarCompletionMark.markKey), findsOneWidget);
    expect(find.text(_first), findsOneWidget);

    // A fourth tap cannot push the count below zero.
    await tester.tap(repeatHalf);
    await tester.pump();
    expect(find.byKey(AdhkarCompletionMark.markKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('share reports the text and never changes the count', (
    tester,
  ) async {
    String? shared;
    await _pump(
      tester,
      _collection(repeat: 2),
      onShare: (text) => shared = text,
    );

    await tester.tap(find.byKey(AdhkarCardFooter.shareKey).first);
    await tester.pump();

    expect(shared, _first);
    expect(find.byKey(AdhkarCompletionMark.markKey), findsNothing);
  });

  testWidgets('one global font control resizes every card', (tester) async {
    await _pump(tester, _collection());

    TextStyle styleOf(String text) =>
        tester.widget<Text>(find.text(text)).style!;

    expect(styleOf(_first).fontSize, 26);
    expect(styleOf(_second).fontSize, 26);

    await tester.tap(find.byKey(FontSizeControls.increaseKey));
    await tester.pump();

    expect(styleOf(_first).fontSize, 28);
    expect(styleOf(_second).fontSize, 28);

    await tester.tap(find.byKey(FontSizeControls.decreaseKey));
    await tester.tap(find.byKey(FontSizeControls.decreaseKey));
    await tester.pump();

    expect(styleOf(_first).fontSize, 24);
  });

  testWidgets('exactly one progress bar, and it counts completions', (
    tester,
  ) async {
    await _pump(tester, _collection(repeat: 1));

    expect(find.byKey(OverallProgress.barKey), findsOneWidget);
    expect(find.text('تم إنجاز 0 من 2'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);

    await tester.tap(find.byKey(AdhkarCardFooter.repeatKey).at(0));
    await tester.pump();
    await tester.tap(find.byKey(AdhkarCardFooter.repeatKey).at(1));
    await tester.pump();

    expect(find.text('تم إنجاز 2 من 2'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('the bottom bar sits below the scroll view', (tester) async {
    await _pump(tester, _collection());

    final listBottom = tester.getBottomLeft(find.byType(ListView)).dy;
    final barTop = tester.getTopLeft(find.byType(OverallProgress)).dy;
    expect(listBottom, lessThanOrEqualTo(barTop));
  });

  testWidgets('repetition is the right-hand footer half', (tester) async {
    await _pump(tester, _collection());

    final repeatX = tester
        .getCenter(find.byKey(AdhkarCardFooter.repeatKey).first)
        .dx;
    final shareX = tester
        .getCenter(find.byKey(AdhkarCardFooter.shareKey).first)
        .dx;
    expect(repeatX, greaterThan(shareX));
  });

  testWidgets('a long remembrance does not overflow at the largest size', (
    tester,
  ) async {
    final long = List<String>.filled(40, 'ذِكْرٌ').join(' ');
    await _pump(
      tester,
      _collection(longText: long),
      fontSize: 40,
      size: const Size(360, 740),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(long), findsOneWidget);
  });
}
