import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// Builds a record that is valid by default, so each test can break exactly one
/// rule.
Zikr zikr({
  String id = 'ok-1',
  AzkarCategory category = AzkarCategory.general,
  String text = 'نصّ',
  int repeatCount = 1,
  String source = 'مصدر',
  bool isPlaceholder = false,
  int order = 0,
}) => Zikr(
  id: id,
  category: category,
  text: text,
  repeatCount: repeatCount,
  source: source,
  isPlaceholder: isPlaceholder,
  order: order,
);

void main() {
  const validator = AzkarContentValidator();

  group('validateZikr', () {
    test('accepts a well-formed record', () {
      expect(validator.validateZikr(zikr()).isValid, isTrue);
    });

    test('rejects a blank id', () {
      final result = validator.validateZikr(zikr(id: '   '));
      expect(result.problems.single.issue, AzkarContentIssue.emptyId);
    });

    test('rejects an id that is not lowercase kebab-case', () {
      final result = validator.validateZikr(zikr(id: 'Morning_1'));
      expect(result.problems.single.issue, AzkarContentIssue.invalidId);
    });

    test('rejects blank text', () {
      final result = validator.validateZikr(zikr(text: '  '));
      expect(result.problems.single.issue, AzkarContentIssue.emptyText);
    });

    test('rejects a repeat count below one', () {
      final result = validator.validateZikr(zikr(repeatCount: 0));
      expect(
        result.problems.single.issue,
        AzkarContentIssue.nonPositiveRepeatCount,
      );
    });

    test('rejects a missing source', () {
      final result = validator.validateZikr(zikr(source: ' '));
      expect(result.problems.single.issue, AzkarContentIssue.missingSource);
    });

    test('rejects a negative order', () {
      final result = validator.validateZikr(zikr(order: -1));
      expect(result.problems.single.issue, AzkarContentIssue.negativeOrder);
    });
  });

  group('validateAll', () {
    test('accepts records with unique ids', () {
      final records = <Zikr>[zikr(), zikr(id: 'ok-2')];
      expect(validator.validateAll(records).isValid, isTrue);
    });

    test('reports a duplicated id, once, by name', () {
      final records = <Zikr>[zikr(id: 'same'), zikr(id: 'same')];
      final result = validator.validateAll(records);
      expect(result.isInvalid, isTrue);
      expect(result.problems.single.issue, AzkarContentIssue.duplicateId);
      expect(result.problems.single.recordId, 'same');
    });
  });

  group('validateForRelease', () {
    test('accepts verified records', () {
      final records = <Zikr>[zikr(), zikr(id: 'ok-2')];
      expect(validator.validateForRelease(records).isValid, isTrue);
    });

    test('refuses a placeholder even when it is structurally valid', () {
      final result = validator.validateForRelease(<Zikr>[
        zikr(isPlaceholder: true),
      ]);
      expect(result.isInvalid, isTrue);
      expect(
        result.problems.single.issue,
        AzkarContentIssue.placeholderInRelease,
      );
    });
  });
}
