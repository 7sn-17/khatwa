import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// Maps a [WirdError] to a localized message.
String wirdErrorText(AppLocalizations l10n, WirdError error) => switch (error) {
  WirdError.notYours => l10n.errorWirdNotYours,
  WirdError.wrongDay => l10n.errorWirdWrongDay,
  WirdError.undoAfterMidnight => l10n.errorWirdUndoAfterMidnight,
  WirdError.invalidKey => l10n.errorWirdInvalidKey,
  WirdError.notAuthenticated => l10n.errorWirdNotAuthenticated,
  WirdError.unknown => l10n.errorGeneric,
};
