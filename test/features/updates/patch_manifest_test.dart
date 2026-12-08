import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/domain/patch_manifest.dart';

void main() {
  group('PatchCatalog.fromJson', () {
    test('parses the canonical {"patches": {...}} shape', () {
      final catalog = PatchCatalog.fromJson(<String, dynamic>{
        'patches': <String, dynamic>{
          '18': <String, dynamic>{
            'baseVersionCode': 18,
            'seq': 100,
            'url': 'https://e/18-arm64-v8a.fptc',
            'size': 1234,
            'notes': 'fix',
          },
        },
      });

      final patch = catalog.patches[18];
      expect(patch, isNotNull);
      expect(patch!.seq, 100);
      expect(patch.size, 1234);
      expect(patch.notes, 'fix');
      expect(patch.uri?.scheme, 'https');
    });

    test('uses the map key when an entry omits its build number', () {
      final catalog = PatchCatalog.fromJson(<String, dynamic>{
        '19': <String, dynamic>{'seq': 5, 'url': 'https://e/x.fptc'},
      });
      expect(catalog.patches[19]?.baseVersionCode, 19);
    });

    test('skips malformed entries but keeps the good ones', () {
      final catalog = PatchCatalog.fromJson(<String, dynamic>{
        'patches': <String, dynamic>{
          '18': <String, dynamic>{'seq': 1, 'url': 'https://e/a.fptc'},
          '19': <String, dynamic>{'url': 'https://e/b.fptc'}, // no seq
          'nope': <String, dynamic>{'seq': 2, 'url': 'https://e/c.fptc'},
        },
      });
      expect(catalog.patches.keys, <int>[18]);
    });

    test('a non-map answer is an empty catalog', () {
      expect(PatchCatalog.fromJson('nope').patches, isEmpty);
      expect(PatchCatalog.fromJson(null).patches, isEmpty);
    });
  });

  group('candidateFor', () {
    final catalog = PatchCatalog.fromJson(<String, dynamic>{
      'patches': <String, dynamic>{
        '18': <String, dynamic>{
          'baseVersionCode': 18,
          'seq': 500,
          'url': 'https://e/18.fptc',
        },
        '19': <String, dynamic>{
          'baseVersionCode': 19,
          'seq': 100,
          'url': 'http://insecure/19.fptc',
        },
      },
    });

    test('returns the patch for the exact installed build', () {
      expect(
        catalog.candidateFor(installedVersionCode: 18, acceptedSeq: 0)?.seq,
        500,
      );
    });

    test('returns nothing for a different build', () {
      expect(
        catalog.candidateFor(installedVersionCode: 17, acceptedSeq: 0),
        isNull,
      );
    });

    test('returns nothing when the sequence is not newer', () {
      expect(
        catalog.candidateFor(installedVersionCode: 18, acceptedSeq: 500),
        isNull,
      );
    });

    test('never offers a non-https patch', () {
      expect(
        catalog.candidateFor(installedVersionCode: 19, acceptedSeq: 0),
        isNull,
      );
    });
  });
}
