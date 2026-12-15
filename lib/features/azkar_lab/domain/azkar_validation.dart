/// Content safety for the Azkar feature, kept apart from the UI.
///
/// Correctness of the *content* (is the text there, is it attributed, is the
/// id unique, is this record allowed to release?) is a separate question from
/// how the content is drawn, and from whether a human has *verified* it. This
/// file owns validation only. It can prove that a record is well formed; it
/// can never prove that a citation is authentic, and it does not claim to.
library;

import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/source_reference.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// One reason a record, a reference, or a whole collection is not fit to use.
enum AzkarContentIssue {
  /// The id is blank.
  emptyId,

  /// The id is not lowercase kebab-case (the stable form content is keyed by).
  invalidId,

  /// More than one record uses the same id.
  duplicateId,

  /// The text is blank.
  emptyText,

  /// The repetition count is missing or below one.
  nonPositiveRepeatCount,

  /// The sort position is negative.
  negativeOrder,

  /// No source reference was supplied at all.
  missingReference,

  /// A reference was supplied but is structurally incomplete or unusable.
  malformedReference,

  /// A record is marked `verified` without complete review evidence.
  verifiedWithoutReview,

  /// A record is not in a state that may be released.
  notReleaseReady,
}

/// A single problem found while checking content.
class AzkarValidationProblem {
  /// Creates a problem.
  const AzkarValidationProblem({
    required this.issue,
    required this.recordId,
    required this.detail,
  });

  /// What kind of problem this is.
  final AzkarContentIssue issue;

  /// The id of the record it concerns.
  final String recordId;

  /// A short, human-readable explanation.
  final String detail;

  @override
  String toString() => '${issue.name} ($recordId): $detail';
}

/// The outcome of a content check.
///
/// [problems] is copied to an unmodifiable list, so a result cannot be changed
/// after it is returned.
class AzkarValidationResult {
  /// Creates a result from its [problems].
  AzkarValidationResult(Iterable<AzkarValidationProblem> problems)
    : problems = List<AzkarValidationProblem>.unmodifiable(problems);

  /// A result with nothing wrong.
  static final AzkarValidationResult valid = AzkarValidationResult(
    const <AzkarValidationProblem>[],
  );

  /// Every problem found; empty when the content is clean.
  final List<AzkarValidationProblem> problems;

  /// Whether no problem was found.
  bool get isValid => problems.isEmpty;

  /// Whether at least one problem was found.
  bool get isInvalid => problems.isNotEmpty;

  @override
  String toString() =>
      isValid ? 'AzkarValidationResult.ok' : 'AzkarValidationResult($problems)';
}

/// The content rules, applied the same way to any collection.
///
/// The methods build up from the cheapest check to the strictest:
///
/// * [validateZikr] / [validateAll] — structure and unique ids, used when a
///   source is loaded (a broken file must fail fast);
/// * [validateReference] — a citation's shape, used on its own by the workflow
///   and by import;
/// * [validateForImport] — structure, references and lifecycle consistency,
///   used before any imported content is accepted;
/// * [validateForRelease] — everything above, plus the rule that only
///   `verified` records may ship.
class AzkarContentValidator {
  /// Creates a validator.
  const AzkarContentValidator();

  /// Ids are lowercase kebab-case, so they are stable keys a source file, a
  /// stored preference and a future server row can all agree on.
  static final RegExp _idPattern = RegExp(r'^[a-z0-9][a-z0-9-]*$');

  /// Checks a single record's own fields.
  AzkarValidationResult validateZikr(Zikr zikr) {
    final problems = <AzkarValidationProblem>[];
    final id = zikr.id.trim();
    if (id.isEmpty) {
      problems.add(
        _problem(AzkarContentIssue.emptyId, zikr.id, 'the id is empty'),
      );
    } else if (!_idPattern.hasMatch(id)) {
      problems.add(
        _problem(
          AzkarContentIssue.invalidId,
          id,
          'ids are lowercase kebab-case (a-z, 0-9, "-")',
        ),
      );
    }
    if (zikr.text.trim().isEmpty) {
      problems.add(
        _problem(AzkarContentIssue.emptyText, id, 'the text is empty'),
      );
    }
    if (zikr.repeatCount < 1) {
      problems.add(
        _problem(
          AzkarContentIssue.nonPositiveRepeatCount,
          id,
          'the repetition count must be at least 1',
        ),
      );
    }
    if (zikr.order < 0) {
      problems.add(
        _problem(AzkarContentIssue.negativeOrder, id, 'the order is negative'),
      );
    }
    return AzkarValidationResult(problems);
  }

  /// Checks the shape of a citation.
  ///
  /// "Missing" (no reference at all) and "malformed" (a reference that is
  /// structurally incomplete or carries an unusable URL) are deliberately
  /// different issues. Passing this check is **not** a claim that the citation
  /// is real: only a human review can say that.
  AzkarValidationResult validateReference(
    SourceReference? reference, {
    String recordId = '(record)',
  }) {
    final problems = <AzkarValidationProblem>[];
    if (reference == null) {
      problems.add(
        _problem(
          AzkarContentIssue.missingReference,
          recordId,
          'no source reference was supplied',
        ),
      );
      return AzkarValidationResult(problems);
    }
    if (reference.collection.trim().isEmpty) {
      problems.add(
        _problem(
          AzkarContentIssue.malformedReference,
          recordId,
          'the collection name is empty',
        ),
      );
    }
    if (!reference.hasAnchor) {
      problems.add(
        _problem(
          AzkarContentIssue.malformedReference,
          recordId,
          'no location or verbatim attribution was supplied',
        ),
      );
    }
    final attribution = reference.attribution;
    if (attribution != null && attribution.trim().isEmpty) {
      problems.add(
        _problem(
          AzkarContentIssue.malformedReference,
          recordId,
          'the verbatim attribution is blank',
        ),
      );
    }
    final url = reference.url;
    if (url != null && url.trim().isNotEmpty && !reference.hasUsableUrl) {
      problems.add(
        _problem(
          AzkarContentIssue.malformedReference,
          recordId,
          'the reference URL is not a usable https address',
        ),
      );
    }
    return AzkarValidationResult(problems);
  }

  /// Checks that a record's status is consistent with its evidence.
  ///
  /// `verified` without a complete review fails closed. Nothing here can make a
  /// record *more* verified; it can only refuse a claim that is unsupported.
  AzkarValidationResult validateLifecycle(Zikr zikr) {
    final problems = <AzkarValidationProblem>[];
    final review = zikr.review;
    if (zikr.status == ContentStatus.verified &&
        (review == null || !review.isComplete)) {
      problems.add(
        _problem(
          AzkarContentIssue.verifiedWithoutReview,
          zikr.id,
          'a verified record needs complete review evidence',
        ),
      );
    }
    return AzkarValidationResult(problems);
  }

  /// Checks a whole collection: every record's fields, plus id uniqueness.
  AzkarValidationResult validateAll(Iterable<Zikr> records) {
    final problems = <AzkarValidationProblem>[];
    final seen = <String>{};
    for (final zikr in records) {
      problems.addAll(validateZikr(zikr).problems);
      final id = zikr.id.trim();
      if (id.isNotEmpty && !seen.add(id)) {
        problems.add(
          _problem(
            AzkarContentIssue.duplicateId,
            id,
            'the id is used more than once',
          ),
        );
      }
    }
    return AzkarValidationResult(problems);
  }

  /// Everything [validateAll] checks, plus every reference and lifecycle.
  ///
  /// This is the validation an import must pass *before* any record is
  /// accepted. It allows drafts and placeholders (they are legitimate working
  /// states) but refuses a `verified` claim with no review behind it.
  AzkarValidationResult validateForImport(Iterable<Zikr> records) {
    final problems = <AzkarValidationProblem>[...validateAll(records).problems];
    for (final zikr in records) {
      problems.addAll(
        validateReference(zikr.reference, recordId: zikr.id).problems,
      );
      problems.addAll(validateLifecycle(zikr).problems);
    }
    return AzkarValidationResult(problems);
  }

  /// Everything [validateForImport] checks, plus the release gate: only
  /// `verified` content may ship.
  ///
  /// Placeholders, drafts, rejected records and anything still awaiting review
  /// are all refused by [AzkarContentIssue.notReleaseReady].
  AzkarValidationResult validateForRelease(Iterable<Zikr> records) {
    final problems = <AzkarValidationProblem>[
      ...validateForImport(records).problems,
    ];
    for (final zikr in records) {
      if (!zikr.status.isReleaseReady) {
        problems.add(
          _problem(
            AzkarContentIssue.notReleaseReady,
            zikr.id,
            'content in state "${zikr.status.id}" may not be released',
          ),
        );
      }
    }
    return AzkarValidationResult(problems);
  }

  AzkarValidationProblem _problem(
    AzkarContentIssue issue,
    String recordId,
    String detail,
  ) => AzkarValidationProblem(issue: issue, recordId: recordId, detail: detail);
}
