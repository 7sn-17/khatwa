import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/application/whats_new.dart';

void main() {
  group('shouldAnnouncePatch', () {
    test('announces a freshly installed patch that is now running', () {
      expect(
        shouldAnnouncePatch(
          hasLaunchedBefore: true,
          bootedSeq: 900,
          pendingSeq: 900,
          announcedSeq: 0,
          bootHealthy: true,
        ),
        isTrue,
      );
    });

    test('never announces on a fresh install', () {
      expect(
        shouldAnnouncePatch(
          hasLaunchedBefore: false,
          bootedSeq: 900,
          pendingSeq: 900,
          announcedSeq: 0,
          bootHealthy: true,
        ),
        isFalse,
      );
    });

    test('does not announce the same patch twice', () {
      expect(
        shouldAnnouncePatch(
          hasLaunchedBefore: true,
          bootedSeq: 900,
          pendingSeq: 900,
          announcedSeq: 900,
          bootHealthy: true,
        ),
        isFalse,
      );
    });

    test('does not announce a patch that was rolled back', () {
      expect(
        shouldAnnouncePatch(
          hasLaunchedBefore: true,
          bootedSeq: 4, // the built-in code, not our patch
          pendingSeq: 900,
          announcedSeq: 0,
          bootHealthy: true,
        ),
        isFalse,
      );
    });

    test('does not announce while the boot is unhealthy', () {
      expect(
        shouldAnnouncePatch(
          hasLaunchedBefore: true,
          bootedSeq: 900,
          pendingSeq: 900,
          announcedSeq: 0,
          bootHealthy: false,
        ),
        isFalse,
      );
    });

    test('does nothing without a pending or running patch', () {
      expect(
        shouldAnnouncePatch(
          hasLaunchedBefore: true,
          bootedSeq: null,
          pendingSeq: 0,
          announcedSeq: 0,
          bootHealthy: true,
        ),
        isFalse,
      );
    });
  });

  group('whatsNewLines', () {
    test('drops blanks and a leading bullet marker', () {
      expect(
        whatsNewLines('\n- fix the header\n\n• faster sync\nplain line\n'),
        <String>['fix the header', 'faster sync', 'plain line'],
      );
    });

    test('null notes yield nothing', () {
      expect(whatsNewLines(null), isEmpty);
    });
  });
}
