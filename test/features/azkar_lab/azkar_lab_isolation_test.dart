import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The guard that keeps the Azkar Lab isolated, mechanically rather than in
/// prose:
///
///   * nothing inside the lab reaches for production code or a cloud SDK;
///   * nothing in the production app imports the lab.
///
/// If either ever changes, this test fails the build — which is the point of an
/// isolated feature that must stay disconnected until the owner approves
/// integration (see `docs/azkar-lab.md`).
const String _labDir = 'lib/features/azkar_lab';

/// `import '…';` at the start of a line, single or double quoted.
final RegExp _importLine = RegExp(
  r'''^\s*import\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// Third-party packages the lab must never reach for: the production backend,
/// auth, native config and messaging.
const List<String> _forbiddenPrefixes = <String>[
  'package:supabase_flutter/',
  'package:firebase_',
  'package:google_sign_in/',
  'package:flutter_dotenv/',
];

List<File> _dartFilesIn(String directory) =>
    Directory(directory)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList(growable: false);

void main() {
  test('the lab imports no production Khatwa code', () {
    final offenders = <String>[];
    for (final file in _dartFilesIn(_labDir)) {
      for (final match in _importLine.allMatches(file.readAsStringSync())) {
        final uri = match.group(1)!;
        final isKhatwa = uri.startsWith('package:khatwa/');
        final isLab = uri.startsWith('package:khatwa/features/azkar_lab/');
        final isRelative =
            !uri.startsWith('package:') && !uri.startsWith('dart:');
        final isForbidden = _forbiddenPrefixes.any(uri.startsWith);
        if (isForbidden || (isKhatwa && !isLab) || isRelative) {
          offenders.add('${file.path} imports $uri');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'The lab must use absolute imports and touch no production code '
          'or cloud SDK. Offenders:\n${offenders.join('\n')}',
    );
  });

  test('no production file imports the lab', () {
    final offenders = <String>[];
    for (final file in _dartFilesIn('lib')) {
      if (file.path.startsWith('$_labDir/')) continue;
      if (file.readAsStringSync().contains('azkar_lab')) {
        offenders.add(file.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Nothing in the production app may import the Azkar Lab, and the '
          'lab may not register itself anywhere. Offenders:\n'
          '${offenders.join('\n')}',
    );
  });
}
