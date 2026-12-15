import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';

import 'azkar_lab_test_support.dart';

void main() {
  const validator = AzkarContentValidator();

  group('validateZikr (structure)', () {
    test('accepts a well-formed record', () {
      expect(validator.validateZikr(testZikr()).isValid, isTrue);
    });

    test('rejects a blank id', () {
      final result = validator.validateZikr(testZikr(id: '   '));
      expect(result.problems.single.issue, AzkarContentIssue.emptyId);
    });

    test('rejects an id that is not lowercase kebab-case', () {
      final result = validator.validateZikr(testZikr(id: 'Morning_1'));
      expect(result.problems.single.issue, AzkarContentIssue.invalidId);
    });

    test('rejects blank text', () {
      final result = validator.validateZikr(testZikr(text: '  '));
      expect(result.problems.single.issue, AzkarContentIssue.emptyText);
    });

    test('rejects a repeat count below one', () {
      final result = validator.validateZikr(testZikr(repeatCount: 0));
      expect(
        result.problems.single.issue,
        AzkarContentIssue.nonPositiveRepeatCount,
      );
    });

    test('rejects a negative order', () {
      final result = validator.validateZikr(testZikr(order: -1));
      expect(result.problems.single.issue, AzkarContentIssue.negativeOrder);
    });
  });

  group('validateAll (unique ids)', () {
    test('accepts unique records', () {
      final records = [testZikr(), testZikr(id: 'ok-2')];
      expect(validator.validateAll(records).isValid, isTrue);
    });

    test('reports a duplicated id, once, by name', () {
      final records = [testZikr(id: 'same'), testZikr(id: 'same')];
      final result = validator.validateAll(records);
      expect(result.problems.single.issue, AzkarContentIssue.duplicateId);
      expect(result.problems.single.recordId, 'same');
    });
  });

  group('validateReference (shape only)', () {
    test('a missing reference is its own issue', () {
      final result = validator.validateReference(null, recordId: 'r1');
      expect(result.problems.single.issue, AzkarContentIssue.missingReference);
      expect(result.problems.single.recordId, 'r1');
    });

    test('accepts a Quran-style citation with a location', () {
      expect(validator.validateReference(testReference()).isValid, isTrue);
    });

    test('accepts a citation that only has the owner wording', () {
      final reference = testReference(location: null, attribution: 'كما ورد');
      expect(validator.validateReference(reference).isValid, isTrue);
    });

    test('accepts an https reference URL', () {
      final reference = testReference(url: 'https://example.test/ref');
      expect(validator.validateReference(reference).isValid, isTrue);
    });

    test('flags an empty collection as malformed', () {
      final result = validator.validateReference(
        testReference(collection: ' '),
      );
      expect(
        result.problems.single.issue,
        AzkarContentIssue.malformedReference,
      );
    });

    test('flags a citation with no location and no wording as malformed', () {
      final reference = testReference(location: null);
      final result = validator.validateReference(reference);
      expect(
        result.problems.single.issue,
        AzkarContentIssue.malformedReference,
      );
    });

    test('flags a non-https URL as malformed', () {
      final reference = testReference(url: 'http://example.test/ref');
      final result = validator.validateReference(reference);
      expect(
        result.problems.single.issue,
        AzkarContentIssue.malformedReference,
      );
    });

    test('flags a blank verbatim attribution as malformed', () {
      final reference = testReference(attribution: '   ');
      final result = validator.validateReference(reference);
      expect(
        result.problems.single.issue,
        AzkarContentIssue.malformedReference,
      );
    });
  });

  group('validateLifecycle', () {
    test('accepts a verified record with complete review evidence', () {
      final zikr = testZikr(
        status: ContentStatus.verified,
        review: testReview(),
      );
      expect(validator.validateLifecycle(zikr).isValid, isTrue);
    });

    test('refuses verified content with no review', () {
      final zikr = testZikr(status: ContentStatus.verified);
      final result = validator.validateLifecycle(zikr);
      expect(
        result.problems.single.issue,
        AzkarContentIssue.verifiedWithoutReview,
      );
    });

    test('refuses verified content with a blank reviewer', () {
      final zikr = testZikr(
        status: ContentStatus.verified,
        review: testReview(reviewer: '  '),
      );
      final result = validator.validateLifecycle(zikr);
      expect(
        result.problems.single.issue,
        AzkarContentIssue.verifiedWithoutReview,
      );
    });

    test('a draft needs no review', () {
      expect(validator.validateLifecycle(testZikr()).isValid, isTrue);
    });
  });

  group('validateForImport', () {
    test('accepts a draft with a valid reference', () {
      expect(validator.validateForImport([testZikr()]).isValid, isTrue);
    });

    test('refuses a draft with no reference', () {
      final result = validator.validateForImport([testZikr(reference: null)]);
      expect(result.problems.single.issue, AzkarContentIssue.missingReference);
    });

    test('refuses a verified claim with no review', () {
      final zikr = testZikr(status: ContentStatus.verified);
      final result = validator.validateForImport([zikr]);
      expect(
        result.problems.single.issue,
        AzkarContentIssue.verifiedWithoutReview,
      );
    });
  });

  group('validateForRelease', () {
    test('accepts only verified content with evidence and a reference', () {
      final records = [
        testZikr(
          id: 'ok-1',
          status: ContentStatus.verified,
          review: testReview(),
        ),
        testZikr(
          id: 'ok-2',
          status: ContentStatus.verified,
          review: testReview(),
        ),
      ];
      expect(validator.validateForRelease(records).isValid, isTrue);
    });

    for (final status in [
      ContentStatus.placeholder,
      ContentStatus.draft,
      ContentStatus.pendingReview,
      ContentStatus.rejected,
    ]) {
      test('refuses a ${status.id} record', () {
        final result = validator.validateForRelease([testZikr(status: status)]);
        expect(result.isInvalid, isTrue);
        expect(
          result.problems.map((problem) => problem.issue),
          contains(AzkarContentIssue.notReleaseReady),
        );
      });
    }

    test('refuses a verified record whose review is missing', () {
      final result = validator.validateForRelease([
        testZikr(status: ContentStatus.verified),
      ]);
      expect(
        result.problems.map((problem) => problem.issue),
        contains(AzkarContentIssue.verifiedWithoutReview),
      );
    });

    test('an empty collection is release-valid', () {
      expect(validator.validateForRelease(const <Never>[]).isValid, isTrue);
    });
  });
}
