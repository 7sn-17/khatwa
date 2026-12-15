import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';

import 'azkar_lab_test_support.dart';

void main() {
  group('ContentLifecycle.canTransition', () {
    test('a draft may be submitted for review', () {
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.draft,
          ContentStatus.pendingReview,
        ),
        isTrue,
      );
    });

    test('a draft cannot jump straight to verified', () {
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.draft,
          ContentStatus.verified,
        ),
        isFalse,
      );
    });

    test('a placeholder can never become verified', () {
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.placeholder,
          ContentStatus.verified,
        ),
        isFalse,
      );
    });

    test('a placeholder can be promoted to draft', () {
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.placeholder,
          ContentStatus.draft,
        ),
        isTrue,
      );
    });

    test('a review can approve or reject', () {
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.pendingReview,
          ContentStatus.verified,
        ),
        isTrue,
      );
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.pendingReview,
          ContentStatus.rejected,
        ),
        isTrue,
      );
    });

    test('an approval can be revoked, but a rejection cannot self-approve', () {
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.verified,
          ContentStatus.rejected,
        ),
        isTrue,
      );
      expect(
        ContentLifecycle.canTransition(
          ContentStatus.rejected,
          ContentStatus.verified,
        ),
        isFalse,
      );
    });
  });

  group('Zikr.transitionTo', () {
    test('moves a draft to review', () {
      final moved = testZikr().transitionTo(ContentStatus.pendingReview);
      expect(moved.status, ContentStatus.pendingReview);
    });

    test('refuses a draft that jumps to verified', () {
      expect(
        () => testZikr().transitionTo(ContentStatus.verified),
        throwsA(isA<ContentTransitionException>()),
      );
    });

    test('refuses a placeholder that jumps to verified with evidence', () {
      final placeholder = testZikr(status: ContentStatus.placeholder);
      expect(
        () => placeholder.transitionTo(
          ContentStatus.verified,
          review: testReview(),
        ),
        throwsA(isA<ContentTransitionException>()),
      );
    });

    test('refuses verification without review evidence', () {
      final pending = testZikr(status: ContentStatus.pendingReview);
      expect(
        () => pending.transitionTo(ContentStatus.verified),
        throwsA(isA<ContentTransitionException>()),
      );
    });

    test('refuses verification with a blank reviewer', () {
      final pending = testZikr(status: ContentStatus.pendingReview);
      expect(
        () => pending.transitionTo(
          ContentStatus.verified,
          review: testReview(reviewer: '   '),
        ),
        throwsA(isA<ContentTransitionException>()),
      );
    });

    test('verifies a pending record with complete evidence', () {
      final reviewed = testZikr(status: ContentStatus.pendingReview)
          .transitionTo(ContentStatus.verified, review: testReview());
      expect(reviewed.status, ContentStatus.verified);
      expect(reviewed.review, isNotNull);
      expect(reviewed.review!.reviewer, 'مراجع الاختبار');
    });
  });

  group('approval bypass attempts', () {
    test('copyWith cannot change the status or the review', () {
      final reviewed = testZikr(
        status: ContentStatus.verified,
        review: testReview(),
      );
      final edited = reviewed.copyWith(text: 'نصّ معدّل');
      expect(edited.status, ContentStatus.verified);
      expect(edited.review, reviewed.review);
    });

    test('a hand-built verified record with no review fails release', () {
      final forged = testZikr(status: ContentStatus.verified);
      final result = const AzkarContentValidator().validateForRelease([forged]);
      expect(
        result.problems.map((problem) => problem.issue),
        contains(AzkarContentIssue.verifiedWithoutReview),
      );
    });

    test(
      'a hand-built verified record with a blank reviewer fails release',
      () {
        final forged = testZikr(
          status: ContentStatus.verified,
          review: testReview(reviewer: ' '),
        );
        final result = const AzkarContentValidator().validateForRelease([
          forged,
        ]);
        expect(
          result.problems.map((problem) => problem.issue),
          contains(AzkarContentIssue.verifiedWithoutReview),
        );
      },
    );
  });
}
