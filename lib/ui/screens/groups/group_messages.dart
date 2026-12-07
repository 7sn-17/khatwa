import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// Maps a [GroupError] to a localized message.
String groupErrorText(AppLocalizations l10n, GroupError error) =>
    switch (error) {
      GroupError.invalidCode => l10n.errorInvalidCode,
      GroupError.groupFull => l10n.errorGroupFull,
      GroupError.tooManyGroups => l10n.errorTooManyGroups,
      GroupError.tooManyAdminGroups => l10n.errorTooManyAdminGroups,
      GroupError.notAdmin => l10n.errorNotAdmin,
      GroupError.notMember => l10n.errorNotMember,
      GroupError.invalidName => l10n.errorInvalidName,
      GroupError.invalidPages => l10n.errorInvalidPages,
      GroupError.unknown => l10n.errorGeneric,
    };
