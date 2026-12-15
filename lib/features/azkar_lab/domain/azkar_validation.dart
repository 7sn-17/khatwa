/// Content safety for the Azkar feature, kept apart from the UI.
///
/// Correctness of the *content* (is the text there, is it attributed, is the id
/// unique, is this record allowed to ship?) is a separate question from how the
/// content is drawn. This file owns the first question only, so a screen can be
/// rebuilt freely without the rules moving, and a rule can change without a
/// screen being touched.
library;

import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// One reason a record, or a whole collection, is not fit to publish.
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

  /// No source/attribution was given.
  missingSource,

  /// The sort position is negative.
  negativeOrder,

  /// A demo record was offered as release-ready content.
  placeholderInRelease,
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

  /// The id of the record it concerns, or `(collection)` for a collection-wide
  /// problem.
  final String recordId;

  /// A short, human-readable explanation.
  final String detail;

  @override
  String toString() => '${issue.name} ($recordId): $detail';
}

/// The outcome of a content check.
class AzkarValidationResult {
  /// Creates a result from its [problems].
  const AzkarValidationResult(this.problems);

  /// A result with nothing wrong.
  static const AzkarValidationResult valid = AzkarValidationResult(
    <AzkarValidationProblem>[],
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
/// [validateAll] checks structure (fields and unique ids). [validateForRelease]
/// adds the release gate: a placeholder record may never ship, so demo
/// scaffolding can never be mistaken for verified content.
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
    if (zikr.source.trim().isEmpty) {
      problems.add(
        _problem(AzkarContentIssue.missingSource, id, 'the source is empty'),
      );
    }
    if (zikr.order < 0) {
      problems.add(
        _problem(AzkarContentIssue.negativeOrder, id, 'the order is negative'),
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

  /// Everything [validateAll] checks, plus the release gate: no placeholders.
  ///
  /// This is the boundary that keeps demo scaffolding out of a shipped app. A
  /// collection that passes [validateAll] may still fail here, which is the
  /// state of the lab's own demo data.
  AzkarValidationResult validateForRelease(Iterable<Zikr> records) {
    final problems = <AzkarValidationProblem>[...validateAll(records).problems];
    for (final zikr in records) {
      if (zikr.isPlaceholder) {
        problems.add(
          _problem(
            AzkarContentIssue.placeholderInRelease,
            zikr.id,
            'a placeholder record may never ship',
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
