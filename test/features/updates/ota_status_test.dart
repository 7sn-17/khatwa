import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/ota_status_row.dart';
import 'package:material_ui/material_ui.dart';

/// «التحديثات السريعة» says what the OTA channel last decided (owner's report,
/// 2026-12-13: a patch that was never applied looked exactly like one that had
/// been declined, because the only surface was the progress strip).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLocalizations ar;

  setUpAll(() async {
    ar = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  test('before anything has been checked, it says so', () {
    expect(otaStatusLine(ar, const PatchState()), ar.otaStatusNever);
  });

  test('a build that takes no patches says that, once it has looked', () {
    final state = PatchState(
      supported: false,
      checkedAt: DateTime(2026, 12, 13),
      result: 'هذه النسخة لا تدعم التحديثات السريعة.',
    );
    expect(otaStatusLine(ar, state), ar.otaStatusUnsupported);
  });

  test('a check that found nothing is not an error', () {
    final state = PatchState(
      supported: true,
      checkedAt: DateTime(2026, 12, 13),
      result: 'لا يوجد تحديث سريع لهذا الإصدار (7).',
    );
    expect(otaStatusLine(ar, state), ar.otaStatusIdle);
  });

  test(
    'a patch running right now is named — the version name does not move',
    () {
      final state = PatchState(
        supported: true,
        checkedAt: DateTime(2026, 12, 13),
        runningSeq: 1797192505,
      );
      expect(otaStatusLine(ar, state), ar.otaStatusApplied);
    },
  );

  test('the three working phases each say what they are doing', () {
    expect(
      otaStatusLine(ar, const PatchState(phase: PatchPhase.checking)),
      ar.otaStatusChecking,
    );
    expect(
      otaStatusLine(
        ar,
        const PatchState(
          phase: PatchPhase.downloading,
          received: 50,
          total: 100,
        ),
      ),
      contains('50%'),
    );
    expect(
      otaStatusLine(ar, const PatchState(phase: PatchPhase.applying)),
      ar.otaStatusApplying,
    );
    expect(
      otaStatusLine(ar, const PatchState(phase: PatchPhase.pendingRestart)),
      ar.otaStatusReady,
    );
  });

  test('a failure is stated, not hidden behind a spinner', () {
    expect(
      otaStatusLine(ar, const PatchState(phase: PatchPhase.failed)),
      ar.otaStatusFailed,
    );
  });
}
