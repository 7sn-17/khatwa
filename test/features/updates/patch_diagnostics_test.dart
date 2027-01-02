import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/application/patch_diagnostics.dart';
import 'package:khatwa/features/updates/application/patch_engine.dart';

void main() {
  test(
    'classifies rollback, missing file, missing patch and healthy boots',
    () {
      expect(
        classifyPatchBoot(
          boot: const PatchBootReport(
            status: 'droppedCircuitBreaker',
            patchSeq: 900,
            healthy: false,
            crashCount: 3,
          ),
          lastKnownSeq: 900,
          hadPending: false,
          stagedFilePresent: true,
        ),
        PatchBootReason.circuitBreaker,
      );
      expect(
        classifyPatchBoot(
          boot: const PatchBootReport(
            status: 'soBootFailed',
            patchSeq: 900,
            healthy: false,
            crashCount: 1,
          ),
          lastKnownSeq: 900,
          hadPending: true,
          stagedFilePresent: false,
        ),
        PatchBootReason.bootFailed,
      );
      expect(
        classifyPatchBoot(
          boot: const PatchBootReport(status: 'patched', patchSeq: 900),
          lastKnownSeq: 900,
          hadPending: false,
          stagedFilePresent: false,
        ),
        PatchBootReason.missingFile,
      );
      expect(
        classifyPatchBoot(
          boot: const PatchBootReport(status: 'noPatch'),
          lastKnownSeq: 900,
          hadPending: false,
          stagedFilePresent: null,
        ),
        PatchBootReason.missingPatch,
      );
      expect(
        classifyPatchBoot(
          boot: const PatchBootReport(status: 'noPatch'),
          lastKnownSeq: 0,
          hadPending: false,
          stagedFilePresent: null,
        ),
        PatchBootReason.noPatch,
      );
      expect(
        classifyPatchBoot(
          boot: const PatchBootReport(status: 'patched', patchSeq: 900),
          lastKnownSeq: 900,
          hadPending: false,
          stagedFilePresent: true,
        ),
        PatchBootReason.healthy,
      );
      expect(patchReasonNeedsRecovery(PatchBootReason.healthy), isFalse);
      expect(patchReasonNeedsRecovery(PatchBootReason.noPatch), isFalse);
      expect(patchReasonNeedsRecovery(PatchBootReason.circuitBreaker), isTrue);
      expect(patchReasonNeedsRecovery(PatchBootReason.missingFile), isTrue);
    },
  );

  test('diagnostic JSON round-trips the persisted boot and recovery facts', () {
    final diagnostic = PatchDiagnostic(
      bootStatus: 'droppedCircuitBreaker',
      bootHealthy: false,
      bootPatchSeq: 900,
      bootMessage: 'startup failed',
      bootCrashCount: 3,
      bootRecordedAt: DateTime(2026, 12, 31, 20, 15),
      bootReason: PatchBootReason.circuitBreaker,
      stagedFilePresent: false,
      bootSeenAt: DateTime(2026, 12, 31, 20, 16),
      lastKnownSeq: 900,
      recoveryPending: true,
      recoveryReason: PatchBootReason.circuitBreaker,
      recoveryAt: DateTime(2026, 12, 31, 20, 17),
      recoveryResult: 'installed:900',
      recoverySucceeded: true,
    );

    final restored = PatchDiagnostic.fromJson(diagnostic.toJson());
    expect(restored.bootStatus, 'droppedCircuitBreaker');
    expect(restored.bootHealthy, isFalse);
    expect(restored.bootPatchSeq, 900);
    expect(restored.bootCrashCount, 3);
    expect(restored.bootReason, PatchBootReason.circuitBreaker);
    expect(restored.stagedFilePresent, isFalse);
    expect(restored.recoveryPending, isTrue);
    expect(restored.recoveryResult, 'installed:900');
    expect(restored.recoverySucceeded, isTrue);
  });
}
