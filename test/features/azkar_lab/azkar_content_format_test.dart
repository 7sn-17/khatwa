import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/azkar_lab/data/azkar_content_format.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

import 'azkar_lab_test_support.dart';

void main() {
  const codec = AzkarContentCodec();
  const importer = AzkarContentImporter();

  List<Zikr> sampleRecords() => [
    testZikr(
      id: 'a',
      category: AzkarCategory.morning,
      text: 'نصّ أوّل',
      order: 1,
    ),
    testZikr(
      id: 'b',
      category: AzkarCategory.general,
      status: ContentStatus.verified,
      review: testReview(),
      order: 2,
    ),
  ];

  group('encode / decode round trip', () {
    test('preserves the Arabic text and every field', () {
      final records = sampleRecords();
      final decoded = codec.decode(codec.encode(records));
      expect(decoded.isSuccess, isTrue);
      expect(decoded.records, hasLength(2));

      final a = decoded.records!.firstWhere((record) => record.id == 'a');
      expect(a.text, 'نصّ أوّل');
      expect(a.reference, records.first.reference);

      final b = decoded.records!.firstWhere((record) => record.id == 'b');
      expect(b.status, ContentStatus.verified);
      expect(b.review, records.last.review);
    });

    test('writes the format identifier and schema version', () {
      final document = codec.encodeDocument(sampleRecords());
      expect(document['format'], kAzkarContentFormat);
      expect(document['schemaVersion'], kAzkarContentSchemaVersion);
    });
  });

  group('schema handling', () {
    test('rejects a different format identifier', () {
      final document = {...codec.encodeDocument(sampleRecords())};
      document['format'] = 'something.else';
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
      expect(result.records, isNull);
    });

    test('rejects a missing schemaVersion', () {
      final document = {...codec.encodeDocument(sampleRecords())}
        ..remove('schemaVersion');
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
      expect(result.errors.single.recordId, '(document)');
    });

    test('rejects an unsupported schemaVersion', () {
      final document = {...codec.encodeDocument(sampleRecords())};
      document['schemaVersion'] = kAzkarContentSchemaVersion + 1;
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
      expect(result.errors.single.message, contains('unsupported'));
    });

    test('rejects a non-list records field', () {
      final document = {...codec.encodeDocument(sampleRecords())};
      document['records'] = 'nope';
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
    });

    test('rejects invalid JSON text', () {
      final result = codec.decode('{ not json');
      expect(result.isSuccess, isFalse);
      expect(result.errors.single.recordId, '(document)');
    });
  });

  group('record errors are named, and nothing is partially accepted', () {
    test('unknown category', () {
      final document = _mutableDocument(codec);
      _firstRecord(document)['category'] = 'nope';
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
      expect(result.records, isNull);
      expect(result.errors.single.recordId, 'a');
    });

    test('unknown status', () {
      final document = _mutableDocument(codec);
      _firstRecord(document)['status'] = 'nope';
      final result = codec.decodeDocument(document);
      expect(result.errors.single.recordId, 'a');
    });

    test('missing text', () {
      final document = _mutableDocument(codec);
      _firstRecord(document).remove('text');
      final result = codec.decodeDocument(document);
      expect(result.errors.single.recordId, 'a');
    });

    test('a malformed reference URL', () {
      final document = _mutableDocument(codec);
      final reference =
          _firstRecord(document)['reference']! as Map<String, Object?>;
      reference['url'] = 'http://example.test/ref';
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
      expect(result.errors.single.recordId, 'a');
      expect(result.errors.single.message, contains('https'));
    });

    test('duplicate identifiers inside the import', () {
      final document = codec.encodeDocument([
        testZikr(id: 'dup'),
        testZikr(id: 'dup'),
      ]);
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
      expect(result.errors.map((error) => error.recordId), everyElement('dup'));
    });

    test('a verified record without review is rejected', () {
      final document = codec.encodeDocument([
        testZikr(id: 'v', status: ContentStatus.verified),
      ]);
      final result = codec.decodeDocument(document);
      expect(result.isSuccess, isFalse);
      expect(result.errors.single.recordId, 'v');
    });

    test('one invalid record rejects the whole import', () {
      final document = _mutableDocument(codec);
      _firstRecord(document)['category'] = 'nope';
      final result = codec.decodeDocument(document);
      // The valid record 'b' is not silently accepted alongside the bad one.
      expect(result.records, isNull);
      expect(result.errors, isNotEmpty);
    });
  });

  group('import conflict policy', () {
    test('appends new identifiers without touching the existing list', () {
      final existing = [testZikr(id: 'a')];
      final incoming = codec.encode([testZikr(id: 'b')]);
      final result = importer.importInto(existing: existing, json: incoming);
      expect(result.isSuccess, isTrue);
      expect(
        result.records!.map((record) => record.id),
        containsAll(['a', 'b']),
      );
      expect(existing, hasLength(1));
    });

    test('refuses an existing identifier by default', () {
      final existing = [testZikr(id: 'a', text: 'الأصل')];
      final incoming = codec.encode([testZikr(id: 'a', text: 'الجديد')]);
      final result = importer.importInto(existing: existing, json: incoming);
      expect(result.isSuccess, isFalse);
      expect(result.records, isNull);
      expect(result.errors.single.recordId, 'a');
    });

    test('replaces an existing identifier only when asked', () {
      final existing = [testZikr(id: 'a', text: 'الأصل')];
      final incoming = codec.encode([testZikr(id: 'a', text: 'الجديد')]);
      final result = importer.importInto(
        existing: existing,
        json: incoming,
        policy: AzkarConflictPolicy.replace,
      );
      expect(result.isSuccess, isTrue);
      expect(result.records!.single.text, 'الجديد');
    });

    test('an invalid document changes nothing', () {
      final existing = [testZikr(id: 'a')];
      final result = importer.importInto(existing: existing, json: '{oops');
      expect(result.isSuccess, isFalse);
      expect(result.records, isNull);
    });
  });
}

Map<String, Object?> _mutableDocument(AzkarContentCodec codec) => {
  ...codec.encodeDocument([
    testZikr(id: 'a', category: AzkarCategory.morning, order: 1),
    testZikr(
      id: 'b',
      category: AzkarCategory.general,
      status: ContentStatus.verified,
      review: testReview(),
      order: 2,
    ),
  ]),
};

Map<String, Object?> _firstRecord(Map<String, Object?> document) =>
    (document['records']! as List).first as Map<String, Object?>;
