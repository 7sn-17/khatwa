import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';

void main() {
  group('AppVersion', () {
    test('parses a v-prefixed version with a build number', () {
      final version = AppVersion.tryParse('v1.2.3+45');
      expect(version, isNotNull);
      expect(version!.major, 1);
      expect(version.minor, 2);
      expect(version.patch, 3);
      expect(version.build, 45);
    });

    test('compares semantically, then breaks ties on the build number', () {
      final installed = AppVersion.tryParse('0.1.0+1')!;

      expect(AppVersion.tryParse('0.1.0+2')!.isNewerThan(installed), isTrue);
      expect(AppVersion.tryParse('0.1.1')!.isNewerThan(installed), isTrue);
      expect(AppVersion.tryParse('0.2.0')!.isNewerThan(installed), isTrue);
      expect(AppVersion.tryParse('0.1.0+1')!.isNewerThan(installed), isFalse);
      expect(AppVersion.tryParse('0.0.9+9')!.isNewerThan(installed), isFalse);
    });

    test('rejects non-version strings', () {
      expect(AppVersion.tryParse('latest'), isNull);
      expect(AppVersion.tryParse('v1.2'), isNull);
    });
  });
}
