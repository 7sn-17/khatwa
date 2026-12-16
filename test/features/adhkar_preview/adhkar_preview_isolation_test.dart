import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The guard that keeps the Adhkar preview isolated — mechanically, not in
/// prose.
///
/// The preview is a throwaway harness whose whole point is to drive the
/// **real** screen with the **real** theme and tokens. So it must reach exactly
/// that and nothing else: no router, no shell, no bottom bar, no provider, no
/// repository, no cloud SDK. And nothing in the production app may import it,
/// so deleting `lib/features/adhkar_preview/` plus the two test files under
/// `test/features/adhkar_preview/` leaves the app byte-for-byte as it was.
/// See `docs/adhkar-preview.md`.
const String _previewDir = 'lib/features/adhkar_preview';

/// The production Adhkar *pieces* the lab composes with (its images, its
/// reminder strip, its overlay palette, its day/night rule) — the lab writes
/// its own design, but it never re-invents those.
const String _screenPrefix = 'package:khatwa/ui/screens/adhkar/';

/// Third-party packages the preview must never reach for.
const List<String> _forbiddenPackages = <String>[
  'package:supabase_flutter/',
  'package:firebase_',
  'package:google_sign_in/',
  'package:flutter_dotenv/',
];

/// `package:khatwa/…` paths that are production *wiring* rather than
/// presentation: the entry point, the router/shell, the data and logic layers,
/// the bottom bar and the tab pager.
const List<String> _forbiddenKhatwa = <String>[
  'package:khatwa/app.dart',
  'package:khatwa/core/router/',
  'package:khatwa/data/',
  'package:khatwa/logic/',
  'package:khatwa/ui/widgets/navigation_and_feedback.dart',
  'package:khatwa/ui/widgets/tab_pager.dart',
];

/// `import '…';` at the start of a line, single or double quoted.
final RegExp _importLine = RegExp(
  r'''^\s*import\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

List<File> _dartFilesIn(String directory) =>
    Directory(directory)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList(growable: false);

void main() {
  test('the lab composes the real pieces and is nothing production-wired', () {
    final offenders = <String>[];
    var reachesTheScreen = false;

    for (final file in _dartFilesIn(_previewDir)) {
      for (final match in _importLine.allMatches(file.readAsStringSync())) {
        final uri = match.group(1)!;
        if (uri.startsWith(_screenPrefix)) reachesTheScreen = true;

        final isRelative =
            !uri.startsWith('package:') && !uri.startsWith('dart:');
        final isOtherScreen =
            uri.startsWith('package:khatwa/ui/screens/') &&
            !uri.startsWith(_screenPrefix);
        final isForbidden =
            _forbiddenPackages.any(uri.startsWith) ||
            _forbiddenKhatwa.any(uri.startsWith) ||
            isOtherScreen ||
            isRelative;

        if (isForbidden) offenders.add('${file.path} imports $uri');
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'The preview must use absolute imports, may reach only the Adhkar '
          'screen, the theme/tokens, l10n and shared design widgets, and must '
          'touch no router, shell, provider, repository or cloud SDK. '
          'Offenders:\n${offenders.join('\n')}',
    );
    expect(
      reachesTheScreen,
      isTrue,
      reason:
          'The lab must reuse the production Adhkar pieces; it has to import '
          '$_screenPrefix.',
    );
  });

  test('no production file imports the preview', () {
    final offenders = <String>[];
    for (final file in _dartFilesIn('lib')) {
      if (file.path.startsWith('$_previewDir/')) continue;
      if (file.readAsStringSync().contains('adhkar_preview')) {
        offenders.add(file.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Nothing in the production app may import the preview, and the '
          'preview may not register itself anywhere (no route, no provider, '
          'no shell entry). Offenders:\n${offenders.join('\n')}',
    );
  });
}
