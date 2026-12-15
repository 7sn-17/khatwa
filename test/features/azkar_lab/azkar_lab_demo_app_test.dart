import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_data.dart';
import 'package:khatwa/features/azkar_lab/demo/azkar_lab_demo_app.dart';
import 'package:khatwa/features/azkar_lab/presentation/azkar_lab_strings.dart';

/// The module initializes, and paints, on its own — no Khatwa app, no backend,
/// no credential. This is the "it launches independently" proof.
void main() {
  testWidgets('the lab initializes and shows its demo banner', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: AzkarLabDemoApp()));
    await tester.pumpAndSettle();

    expect(find.text('مختبر الأذكار'), findsOneWidget);
    expect(find.text(kDemoDataNotice), findsOneWidget);
  });

  testWidgets('the demo records show their lifecycle status', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: AzkarLabDemoApp()));
    await tester.pumpAndSettle();

    expect(find.text(kDemoAzkarRecords.first.text), findsOneWidget);
    // Every demo record is a placeholder, so the badge reads its status id.
    expect(find.text('placeholder'), findsWidgets);
  });

  testWidgets('choosing a category filters the list', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: AzkarLabDemoApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('أذكار الصباح'));
    await tester.pumpAndSettle();

    // Only morning entries remain, so an evening entry has left the list.
    expect(find.text('عنصر تجريبي ١'), findsOneWidget);
    expect(find.text('عنصر تجريبي ٣'), findsNothing);
  });
}
