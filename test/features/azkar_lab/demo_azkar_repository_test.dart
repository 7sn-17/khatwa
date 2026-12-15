import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/data/azkar_repository.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_data.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_repository.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

void main() {
  test('serves every demo record', () async {
    final all = await InMemoryAzkarRepository().all();
    expect(all, hasLength(kDemoAzkarRecords.length));
    expect(all, isNotEmpty);
  });

  test('every demo record is an explicit placeholder', () async {
    final all = await InMemoryAzkarRepository().all();
    expect(all.every((zikr) => zikr.isPlaceholder), isTrue);
  });

  test(
    'the demo collection is structurally valid but never release-ready',
    () async {
      final all = await InMemoryAzkarRepository().all();
      const validator = AzkarContentValidator();
      expect(validator.validateAll(all).isValid, isTrue);
      expect(validator.validateForRelease(all).isInvalid, isTrue);
    },
  );

  test('filters to exactly one category', () async {
    final repository = InMemoryAzkarRepository();
    final morning = await repository.byCategory(AzkarCategory.morning);
    expect(morning, isNotEmpty);
    expect(
      morning.every((zikr) => zikr.category == AzkarCategory.morning),
      isTrue,
    );
  });

  test(
    'every category the model defines has at least one demo record',
    () async {
      final repository = InMemoryAzkarRepository();
      for (final category in AzkarCategory.values) {
        expect(await repository.byCategory(category), isNotEmpty);
      }
    },
  );

  test('an empty collection is structurally valid', () async {
    final repository = InMemoryAzkarRepository(records: const <Zikr>[]);
    expect(await repository.all(), isEmpty);
  });

  test('refuses to load a collection that breaks the content rules', () {
    const broken = <Zikr>[
      Zikr(
        id: 'duplicate',
        category: AzkarCategory.general,
        text: 'أ',
        repeatCount: 1,
        source: 's',
        isPlaceholder: true,
      ),
      Zikr(
        id: 'duplicate',
        category: AzkarCategory.general,
        text: 'ب',
        repeatCount: 1,
        source: 's',
        isPlaceholder: true,
      ),
    ];
    expect(
      () => InMemoryAzkarRepository(records: broken),
      throwsA(isA<AzkarContentException>()),
    );
  });
}
