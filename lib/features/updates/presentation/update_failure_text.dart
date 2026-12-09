import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// The single, honest sentence shown when a check could not run.
///
/// It says nothing about mirrors, tiers, hosts or HTTP codes: the user only
/// needs to know what they can act on, and the fallback must stay invisible.
String updateFailureText(AppLocalizations l10n, UpdateFailureKind kind) =>
    switch (kind) {
      UpdateFailureKind.offline => l10n.updateErrorOffline,
      UpdateFailureKind.timeout => l10n.updateErrorTimeout,
      UpdateFailureKind.server => l10n.updateErrorServer,
      UpdateFailureKind.malformed => l10n.updateErrorMalformed,
      UpdateFailureKind.unknown => l10n.updateErrorUnknown,
    };
