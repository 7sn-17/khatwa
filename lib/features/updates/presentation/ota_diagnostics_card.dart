import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/clock_label.dart';
import 'package:khatwa/core/time/gregorian_date.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/patch_diagnostics.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/verification_badge_provider.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Local OTA diagnostics shown in Profile **only to the app owner** (the
/// server's gold owner badge), so a silent rollback, a blacklisted patch or a
/// missing patch file can be understood without guessing and never appears to
/// ordinary members.
///
/// The important boot/recovery facts stay visible; engine details (catalog URL,
/// strategy, last check, native message) expand on demand. Everything here
/// reads the persisted [PatchController] state.
class OtaDiagnosticsCard extends ConsumerStatefulWidget {
  /// Creates the diagnostics card.
  const OtaDiagnosticsCard({super.key});

  @override
  ConsumerState<OtaDiagnosticsCard> createState() => _OtaDiagnosticsCardState();
}

class _OtaDiagnosticsCardState extends ConsumerState<OtaDiagnosticsCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final ownerId = ref.watch(accountUserProvider)?.id;
    final tiers = ownerId == null
        ? null
        : ref.watch(verificationBadgesProvider).value?[ownerId];
    if (tiers == null || !tiers.contains(VerificationBadgeTier.gold)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final patch = ref.watch(patchControllerProvider);
    final installed = ref.watch(installedVersionProvider).value;
    final healthy = patch.bootHealthy ?? true;
    final reason = patch.bootReason;
    final recoveryReason = patch.lastRecoveryReason;
    final installedText = installed == null
        ? (patch.installedBuild?.toString() ?? l10n.otaNone)
        : '${installed.label} (${installed.build})';

    return Container(
      key: const ValueKey<String>('ota-diagnostics-card'),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 9),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                healthy ? Lu.circleCheck : Lu.circleAlert,
                size: 18,
                color: healthy ? t.ok : t.warn,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.otaDiagnosticsTitle,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (patch.busy || patch.silent)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: t.pri,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _DiagRow(label: l10n.otaInstalled, value: installedText),
          _DiagRow(
            label: l10n.otaRunningPatch,
            value: patch.runningSeq?.toString() ?? l10n.otaNone,
          ),
          _DiagRow(
            label: l10n.otaAcceptedSeq,
            value: patch.acceptedSeq?.toString() ?? l10n.otaNone,
          ),
          _DiagRow(
            label: l10n.otaLastKnownSeq,
            value: patch.lastKnownSeq?.toString() ?? l10n.otaNone,
          ),
          _DiagRow(
            label: l10n.otaBootStatus,
            value: patch.bootStatus ?? l10n.otaNone,
            valueColor: healthy ? t.ok : t.warn,
          ),
          _DiagRow(
            label: l10n.otaBootReason,
            value: _reasonLabel(l10n, reason),
            valueColor: reason == null || reason == PatchBootReason.healthy
                ? null
                : t.warn,
          ),
          if (patch.bootCrashCount != null)
            _DiagRow(
              label: l10n.otaBootCrashCount,
              value: patch.bootCrashCount.toString(),
            ),
          _DiagRow(
            label: l10n.otaPatchFile,
            value: _fileLabel(l10n, patch.patchFilePresent),
          ),
          _DiagRow(
            label: l10n.otaRecoveryReason,
            value: recoveryReason == null
                ? l10n.otaRecoveryNone
                : _reasonLabel(l10n, recoveryReason),
          ),
          _DiagRow(
            label: l10n.otaRecoveryResult,
            value: _recoveryResultLabel(l10n, patch),
            valueColor: patch.lastRecoverySucceeded == false ? t.warn : null,
          ),
          if (patch.lastRecoveryAt != null)
            _DiagRow(
              label: l10n.otaRecoveryAt,
              value: _timeLabel(patch.lastRecoveryAt!, l10n),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(
                _expanded ? Lu.chevronDown : Lu.chevronRight,
                size: 15,
                color: t.pri,
              ),
              label: Text(
                _expanded ? l10n.otaDetailsHide : l10n.otaDetails,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: t.pri,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 4),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
          if (_expanded) ...<Widget>[
            if (patch.bootRecordedAt != null)
              _DiagRow(
                label: l10n.otaBootRecordedAt,
                value: _timeLabel(patch.bootRecordedAt!, l10n),
              ),
            if ((patch.bootMessage ?? '').trim().isNotEmpty)
              _DiagRow(
                label: l10n.otaBootMessage,
                value: patch.bootMessage!.trim(),
                ltr: true,
              ),
            _DiagRow(
              label: l10n.otaEngine,
              value: patch.supported
                  ? l10n.otaEngineReady
                  : l10n.otaEngineUnavailable,
            ),
            if (patch.strategy != null)
              _DiagRow(label: l10n.otaStrategy, value: patch.strategy!),
            if (patch.supported)
              _DiagRow(
                label: l10n.otaSigned,
                value: patch.signed ? l10n.otaSignedYes : l10n.otaSignedNo,
              ),
            _DiagRow(
              label: l10n.otaLastCheck,
              value: patch.checkedAt == null
                  ? l10n.otaNone
                  : _timeLabel(patch.checkedAt!, l10n),
            ),
            _DiagRow(
              label: l10n.otaNextCheck,
              value: patch.nextCheckAt == null
                  ? l10n.otaNone
                  : _timeLabel(patch.nextCheckAt!, l10n),
            ),
            _DiagRow(
              label: l10n.otaLastResult,
              value: patch.result ?? patch.error ?? l10n.otaNone,
            ),
            _DiagRow(
              label: l10n.otaLastInstall,
              value: patch.applyResult ?? l10n.otaNone,
              ltr: true,
            ),
            if ((patch.catalogUrl ?? '').isNotEmpty)
              _DiagRow(
                label: l10n.otaCatalogUrl,
                value: patch.catalogUrl!,
                ltr: true,
              ),
          ],
        ],
      ),
    );
  }

  String _reasonLabel(AppLocalizations l10n, PatchBootReason? reason) {
    return switch (reason) {
      null => l10n.otaNone,
      PatchBootReason.healthy => l10n.otaBootReasonHealthy,
      PatchBootReason.noPatch => l10n.otaBootReasonNoPatch,
      PatchBootReason.missingPatch => l10n.otaBootReasonMissingPatch,
      PatchBootReason.missingFile => l10n.otaBootReasonMissingFile,
      PatchBootReason.circuitBreaker => l10n.otaBootReasonCircuitBreaker,
      PatchBootReason.bootFailed => l10n.otaBootReasonBootFailed,
      PatchBootReason.hookFailed => l10n.otaBootReasonHookFailed,
      PatchBootReason.versionMismatch => l10n.otaBootReasonVersionMismatch,
      PatchBootReason.unknown => l10n.otaBootReasonUnknown,
    };
  }

  String _fileLabel(AppLocalizations l10n, bool? present) {
    if (present == null) return l10n.otaPatchFileUnknown;
    return present ? l10n.otaPatchFilePresent : l10n.otaPatchFileMissing;
  }

  String _recoveryResultLabel(AppLocalizations l10n, PatchState patch) {
    if (patch.lastRecoveryResult == null) return l10n.otaRecoveryNone;
    if (patch.lastRecoverySucceeded == true) return l10n.otaRecoverySuccess;
    if (patch.lastRecoveryResult == 'noPatch' ||
        patch.lastRecoveryResult == 'noCatalog') {
      return l10n.otaRecoveryNoPatch;
    }
    return l10n.otaRecoveryFailed;
  }

  String _timeLabel(DateTime at, AppLocalizations l10n) {
    final local = at.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${GregorianDate.fullDate(local)} • ${clockLabel('$hh:$mm', l10n)}';
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.ltr = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                color: t.muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.end,
              textDirection: ltr ? TextDirection.ltr : null,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: valueColor ?? t.ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
