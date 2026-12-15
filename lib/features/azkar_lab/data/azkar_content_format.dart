import 'dart:convert';

import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/source_reference.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr_ordering.dart';

/// The identifier written into every content document this lab exports.
const String kAzkarContentFormat = 'khatwa.azkar_lab.content';

/// The one schema version this build reads and writes.
///
/// A document with any other version is rejected outright, never guessed at or
/// partially read.
const int kAzkarContentSchemaVersion = 1;

/// What to do when an imported record reuses an existing id.
enum AzkarConflictPolicy {
  /// Refuse the whole import — the default, so nothing is ever overwritten by
  /// accident.
  reject,

  /// Replace the existing record with the imported one. Opt in explicitly.
  replace,
}

/// One record-specific (or `(document)`-level) import error.
class AzkarImportError {
  /// Creates an error.
  const AzkarImportError({required this.recordId, required this.message});

  /// The id of the record it concerns, or `(document)`.
  final String recordId;

  /// A short, human-readable explanation.
  final String message;

  @override
  String toString() => '$recordId: $message';
}

/// The outcome of decoding or importing content.
///
/// [records] is non-null **only** when the whole operation succeeded, so an
/// invalid import never yields a partial list: nothing is silently accepted or
/// dropped.
class AzkarImportResult {
  /// Creates a result.
  AzkarImportResult({
    required List<Zikr>? records,
    required List<AzkarImportError> errors,
  }) : records = records == null ? null : List<Zikr>.unmodifiable(records),
       errors = List<AzkarImportError>.unmodifiable(errors);

  /// The accepted (or merged) records, or null when the operation failed.
  final List<Zikr>? records;

  /// Every problem found; empty when the operation succeeded.
  final List<AzkarImportError> errors;

  /// Whether the operation produced records and no errors.
  bool get isSuccess => records != null && errors.isEmpty;
}

/// Reads and writes the lab's versioned JSON content documents.
///
/// The format is intentionally small and explicit. It carries the record's
/// identity, category, text, repeat count, ordering, lifecycle state, review
/// evidence and structured citation. Reminder schedules are **not** part of
/// schema v1 (see `docs/azkar-lab.md` → *Import / export*).
class AzkarContentCodec {
  /// Creates a codec.
  const AzkarContentCodec();

  /// Encodes [records] as an indented JSON document.
  String encode(Iterable<Zikr> records) =>
      const JsonEncoder.withIndent('  ').convert(encodeDocument(records));

  /// Encodes [records] as a JSON-ready map.
  Map<String, Object?> encodeDocument(Iterable<Zikr> records) => {
    'format': kAzkarContentFormat,
    'schemaVersion': kAzkarContentSchemaVersion,
    'records': [for (final record in records) encodeRecord(record)],
  };

  /// Encodes a single record as a JSON-ready map.
  Map<String, Object?> encodeRecord(Zikr zikr) => {
    'id': zikr.id,
    'category': zikr.category.id,
    'text': zikr.text,
    'repeatCount': zikr.repeatCount,
    'status': zikr.status.id,
    'order': zikr.order,
    if (zikr.title != null) 'title': zikr.title,
    if (zikr.reference != null) 'reference': encodeReference(zikr.reference!),
    if (zikr.review != null) 'review': encodeReview(zikr.review!),
  };

  /// Encodes a citation as a JSON-ready map.
  Map<String, Object?> encodeReference(SourceReference reference) => {
    'kind': reference.kind.id,
    'collection': reference.collection,
    if (reference.location != null) 'location': reference.location,
    if (reference.attribution != null) 'attribution': reference.attribution,
    if (reference.author != null) 'author': reference.author,
    if (reference.edition != null) 'edition': reference.edition,
    if (reference.url != null) 'url': reference.url,
  };

  /// Encodes review evidence as a JSON-ready map.
  Map<String, Object?> encodeReview(ContentReview review) => {
    'reviewer': review.reviewer,
    'reviewedAt': review.reviewedAt.toIso8601String(),
    if (review.note != null) 'note': review.note,
  };

  /// Decodes and fully validates a JSON document.
  AzkarImportResult decode(String source) {
    Object? raw;
    try {
      raw = jsonDecode(source);
    } on FormatException catch (error) {
      return _documentError('not valid JSON: ${error.message}');
    }
    return decodeDocument(raw);
  }

  /// Decodes and fully validates an already-parsed document.
  ///
  /// Every record is parsed and every problem is collected before anything is
  /// returned, so the caller always sees the whole picture — and never a
  /// partially accepted list.
  AzkarImportResult decodeDocument(Object? raw) {
    final document = _asStringMap(raw);
    if (document == null) {
      return _documentError('the document is not a JSON object');
    }
    if (document['format'] != kAzkarContentFormat) {
      return _documentError('unexpected format identifier');
    }
    final version = document['schemaVersion'];
    if (version is! int) {
      return _documentError('the schemaVersion is missing or not an integer');
    }
    if (version != kAzkarContentSchemaVersion) {
      return _documentError('unsupported schemaVersion $version');
    }
    final recordsField = document['records'];
    if (recordsField is! List) {
      return _documentError('the records field is not a list');
    }

    final errors = <AzkarImportError>[];
    final records = <Zikr>[];
    for (var index = 0; index < recordsField.length; index++) {
      final Object? element = recordsField[index];
      final recordId = _rawId(element) ?? 'records[$index]';
      final map = _asStringMap(element);
      if (map == null) {
        errors.add(
          AzkarImportError(recordId: recordId, message: 'not a JSON object'),
        );
        continue;
      }
      try {
        records.add(_decodeRecord(map));
      } on _AzkarFormatException catch (error) {
        errors.add(
          AzkarImportError(recordId: recordId, message: error.message),
        );
      }
    }
    if (errors.isNotEmpty) {
      return AzkarImportResult(records: null, errors: errors);
    }

    final validation = const AzkarContentValidator().validateForImport(records);
    if (validation.isInvalid) {
      return AzkarImportResult(
        records: null,
        errors: [
          for (final problem in validation.problems)
            AzkarImportError(
              recordId: problem.recordId,
              message: problem.detail,
            ),
        ],
      );
    }
    return AzkarImportResult(
      records: records,
      errors: const <AzkarImportError>[],
    );
  }

  Zikr _decodeRecord(Map<String, Object?> map) {
    final categoryId = _requireString(map, 'category');
    final category = AzkarCategory.fromId(categoryId);
    if (category == null) {
      throw _AzkarFormatException('unknown category "$categoryId"');
    }
    final statusId = _requireString(map, 'status');
    final status = ContentStatus.fromId(statusId);
    if (status == null) {
      throw _AzkarFormatException('unknown status "$statusId"');
    }
    final referenceField = map['reference'];
    final reviewField = map['review'];
    return Zikr(
      id: _requireString(map, 'id'),
      category: category,
      text: _requireString(map, 'text'),
      repeatCount: _requireInt(map, 'repeatCount'),
      status: status,
      reference: referenceField == null
          ? null
          : _decodeReference(referenceField),
      review: reviewField == null ? null : _decodeReview(reviewField),
      title: _optionalString(map, 'title'),
      order: _optionalInt(map, 'order') ?? 0,
    );
  }

  SourceReference _decodeReference(Object? field) {
    final map = _asStringMap(field);
    if (map == null) {
      throw const _AzkarFormatException('the reference is not an object');
    }
    final kindId = _requireString(map, 'kind');
    final kind = SourceKind.fromId(kindId);
    if (kind == null) {
      throw _AzkarFormatException('unknown source kind "$kindId"');
    }
    return SourceReference(
      kind: kind,
      collection: _requireString(map, 'collection'),
      location: _optionalString(map, 'location'),
      attribution: _optionalString(map, 'attribution'),
      author: _optionalString(map, 'author'),
      edition: _optionalString(map, 'edition'),
      url: _optionalString(map, 'url'),
    );
  }

  ContentReview _decodeReview(Object? field) {
    final map = _asStringMap(field);
    if (map == null) {
      throw const _AzkarFormatException('the review is not an object');
    }
    final reviewedAt = DateTime.tryParse(_requireString(map, 'reviewedAt'));
    if (reviewedAt == null) {
      throw const _AzkarFormatException(
        'reviewedAt is not a valid ISO-8601 date',
      );
    }
    return ContentReview(
      reviewer: _requireString(map, 'reviewer'),
      reviewedAt: reviewedAt,
      note: _optionalString(map, 'note'),
    );
  }

  String _requireString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) return value;
    throw _AzkarFormatException('"$key" is missing or not a string');
  }

  int _requireInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value is int) return value;
    throw _AzkarFormatException('"$key" is missing or not an integer');
  }

  String? _optionalString(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value == null) return null;
    if (value is String) return value;
    throw _AzkarFormatException('"$key" is not a string');
  }

  int? _optionalInt(Map<String, Object?> map, String key) {
    final value = map[key];
    if (value == null) return null;
    if (value is int) return value;
    throw _AzkarFormatException('"$key" is not an integer');
  }

  String? _rawId(Object? element) {
    final map = _asStringMap(element);
    final id = map?['id'];
    return id is String && id.trim().isNotEmpty ? id.trim() : null;
  }

  AzkarImportResult _documentError(String message) => AzkarImportResult(
    records: null,
    errors: [AzkarImportError(recordId: '(document)', message: message)],
  );
}

/// Merges a decoded document into an existing collection, local only.
///
/// The whole document is validated before anything is merged. The default
/// conflict policy is [AzkarConflictPolicy.reject], so an import can never
/// overwrite existing content unless the caller opts into it explicitly.
class AzkarContentImporter {
  /// Creates an importer.
  const AzkarContentImporter({this.codec = const AzkarContentCodec()});

  /// The codec used to read the document.
  final AzkarContentCodec codec;

  /// Decodes [json], then merges it into [existing] under [policy].
  ///
  /// [existing] is never mutated. On any failure the result carries no
  /// records, so a partially valid import can never be applied.
  AzkarImportResult importInto({
    required List<Zikr> existing,
    required String json,
    AzkarConflictPolicy policy = AzkarConflictPolicy.reject,
  }) {
    final decoded = codec.decode(json);
    if (!decoded.isSuccess) return decoded;

    final incoming = decoded.records!;
    final existingIds = {for (final record in existing) record.id};
    final conflicts = [
      for (final record in incoming)
        if (existingIds.contains(record.id)) record,
    ];
    if (conflicts.isNotEmpty && policy == AzkarConflictPolicy.reject) {
      return AzkarImportResult(
        records: null,
        errors: [
          for (final record in conflicts)
            AzkarImportError(
              recordId: record.id,
              message: 'the id already exists (conflict policy: reject)',
            ),
        ],
      );
    }

    final byId = <String, Zikr>{
      for (final record in existing) record.id: record,
    };
    for (final record in incoming) {
      byId[record.id] = record;
    }
    final merged = byId.values.toList()..sort(compareZikrForDisplay);
    return AzkarImportResult(
      records: merged,
      errors: const <AzkarImportError>[],
    );
  }
}

class _AzkarFormatException implements Exception {
  const _AzkarFormatException(this.message);

  final String message;
}

Map<String, Object?>? _asStringMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) return null;
      out[key] = entry.value;
    }
    return out;
  }
  return null;
}
