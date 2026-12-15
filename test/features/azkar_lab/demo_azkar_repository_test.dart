import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/data/azkar_repository.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_data.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_repository.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

import 'azkar_lab_test_support.dart';

void main() {
  group('demo source', () {
    test('serves every demo record', () async {
      final all = await InMemoryAzkarRepository().all();
      expect(all, hasLength(kDemoAzkarRecords.length));
      expect(all, isNotEmpty);
    });

    test('every demo record is a placeholder with a reference', () async {
      final all = await InMemoryAzkarRepository().all();
      expect(
        all.every((zikr) => zikr.status == ContentStatus.placeholder),
        isTrue,
      );
      expect(all.every((zikr) => zikr.reference != null), isTrue);
    });

    test(
      'the demo collection is valid to import but never release-ready',
      () async {
        final all = await InMemoryAzkarRepository().all();
        const validator = AzkarContentValidator();
        expect(validator.validateAll(all).isValid, isTrue);
        expect(validator.validateForImport(all).isValid, isTrue);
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
      final broken = [testZikr(id: 'duplicate'), testZikr(id: 'duplicate')];
      expect(
        () => InMemoryAzkarRepository(records: broken),
        throwsA(isA<AzkarContentException>()),
      );
    });
  });

  group('ordering', () {
    test('all() orders by category, then order, then id', () async {
      final repository = InMemoryAzkarRepository(
        records: [
          testZikr(id: 'b', category: AzkarCategory.general, order: 1),
          testZikr(id: 'a', category: AzkarCategory.general, order: 1),
          testZikr(id: 'c', category: AzkarCategory.general, order: 0),
          testZikr(id: 'd', category: AzkarCategory.morning, order: 5),
        ],
      );
      final all = await repository.all();
      expect(all.map((zikr) => zikr.id).toList(), ['d', 'c', 'a', 'b']);
    });

    test('byCategory() orders by order, then id', () async {
      final repository = InMemoryAzkarRepository(
        records: [
          testZikr(id: 'b', category: AzkarCategory.general, order: 1),
          testZikr(id: 'a', category: AzkarCategory.general, order: 1),
          testZikr(id: 'c', category: AzkarCategory.general, order: 0),
        ],
      );
      final general = await repository.byCategory(AzkarCategory.general);
      expect(general.map((zikr) => zikr.id).toList(), ['c', 'a', 'b']);
    });

    test('equal order values are broken deterministically by id', () async {
      final forward = await InMemoryAzkarRepository(
        records: [
          testZikr(id: 'a', order: 7),
          testZikr(id: 'b', order: 7),
        ],
      ).all();
      final reverse = await InMemoryAzkarRepository(
        records: [
          testZikr(id: 'b', order: 7),
          testZikr(id: 'a', order: 7),
        ],
      ).all();
      expect(forward.map((zikr) => zikr.id).toList(), ['a', 'b']);
      expect(reverse.map((zikr) => zikr.id).toList(), ['a', 'b']);
    });
  });

  group('immutability', () {
    test('all() returns an unmodifiable list', () async {
      final all = await InMemoryAzkarRepository().all();
      expect(() => all.add(testZikr(id: 'x')), throwsUnsupportedError);
    });

    test('byCategory() returns an unmodifiable list', () async {
      final morning = await InMemoryAzkarRepository().byCategory(
        AzkarCategory.morning,
      );
      expect(() => morning.clear(), throwsUnsupportedError);
    });

    test('mutating the input list does not change the repository', () async {
      final input = [testZikr(id: 'a')];
      final repository = InMemoryAzkarRepository(records: input);
      input.add(testZikr(id: 'b'));
      expect(await repository.all(), hasLength(1));
    });
  });
}
