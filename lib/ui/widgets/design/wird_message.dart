import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// One clean sentence for a wird write the server refused (PRD §7).
///
/// The three surfaces that can write a wird — اليوم, a group's الورد tab, and
/// the reader — all say it the same way, so the same refusal can never sound
/// like two different problems.
String wirdErrorMessage(AppLocalizations l10n, WirdError error) =>
    switch (error) {
      WirdError.notYours => l10n.errorWirdNotYours,
      WirdError.wrongDay => l10n.errorWirdWrongDay,
      WirdError.undoAfterMidnight => l10n.errorWirdUndoAfterMidnight,
      WirdError.invalidKey => l10n.errorWirdInvalidKey,
      WirdError.notAuthenticated => l10n.errorWirdNotAuthenticated,
      WirdError.suspended => l10n.accountSuspended,
      WirdError.unknown => l10n.errorGeneric,
    };
