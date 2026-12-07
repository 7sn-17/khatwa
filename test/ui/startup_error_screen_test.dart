import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/bootstrap/startup_error_screen.dart';
import 'package:khatwa/core/bootstrap/startup_failure.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the failure details and retries', (tester) async {
    var retried = false;

    await tester.pumpWidget(
      StartupErrorScreen(
        failures: const [
          StartupFailure(
            step: 'firebase',
            critical: false,
            message: 'google_app_id missing',
          ),
        ],
        onRetry: () => retried = true,
        onContinue: () {},
      ),
    );

    final selectable = tester.widget<SelectableText>(
      find.byType(SelectableText),
    );
    expect(selectable.data, contains('google_app_id missing'));

    await tester.tap(find.byIcon(Icons.refresh));
    expect(retried, isTrue);
  });

  testWidgets('a critical failure has no continue action', (tester) async {
    await tester.pumpWidget(
      StartupErrorScreen(
        failures: const [
          StartupFailure(step: 'supabase', critical: true, message: 'boom'),
        ],
        onRetry: () {},
      ),
    );

    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });
}
