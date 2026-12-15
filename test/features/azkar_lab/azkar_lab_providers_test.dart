import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/application/azkar_lab_providers.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_data.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';

/// The module's own wiring, proven without the app: a bare `ProviderContainer`
/// is enough to initialize it, which is the point of the lab.
ProviderContainer makeContainer() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('the lab serves the demo records by default', () async {
    final container = makeContainer();
    final records = await container.read(azkarRecordsProvider.future);
    expect(records, hasLength(kDemoAzkarRecords.length));
    expect(
      records.every((zikr) => zikr.status == ContentStatus.placeholder),
      isTrue,
    );
  });

  test('the default filter shows every category', () async {
    final container = makeContainer();
    final records = await container.read(azkarFilteredRecordsProvider.future);
    expect(records, hasLength(kDemoAzkarRecords.length));
  });

  test('selecting a category narrows the list', () async {
    final container = makeContainer();
    // Keep the filter alive so an auto-disposed selection cannot be lost.
    final sub = container.listen(azkarFilteredRecordsProvider, (p, n) {});
    addTearDown(sub.close);

    final initial = await container.read(azkarFilteredRecordsProvider.future);
    expect(initial, hasLength(kDemoAzkarRecords.length));

    container
        .read(selectedAzkarCategoryProvider.notifier)
        .select(AzkarCategory.morning);

    final records = await container.read(azkarFilteredRecordsProvider.future);
    expect(records, isNotEmpty);
    expect(records.length, lessThan(kDemoAzkarRecords.length));
    expect(
      records.every((zikr) => zikr.category == AzkarCategory.morning),
      isTrue,
    );
  });

  test('the content check passes for the demo collection', () async {
    final container = makeContainer();
    final result = await container.read(azkarValidationProvider.future);
    expect(result.isValid, isTrue);
  });
}
