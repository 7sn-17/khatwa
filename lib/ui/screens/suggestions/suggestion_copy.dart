import 'package:khatwa/core/errors/suggestion_exception.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// The badge's name for a kind.
String suggestionCategoryLabel(
  AppLocalizations l10n,
  SuggestionCategory category,
) => switch (category) {
  SuggestionCategory.newFeature => l10n.suggestionsCategoryNew,
  SuggestionCategory.improvement => l10n.suggestionsCategoryImprovement,
  SuggestionCategory.problem => l10n.suggestionsCategoryProblem,
  SuggestionCategory.other => l10n.suggestionsCategoryOther,
};

/// The badge's (and the admin control's) name for a state.
String suggestionStatusLabel(AppLocalizations l10n, SuggestionStatus status) =>
    switch (status) {
      SuggestionStatus.open => l10n.suggestionsStatusOpen,
      SuggestionStatus.inProgress => l10n.suggestionsStatusInProgress,
      SuggestionStatus.done => l10n.suggestionsStatusDone,
    };

/// One clean sentence for a refusal, in the app's own voice.
///
/// The server names the reason; the app never guesses. Anything it does not
/// recognise is the generic line, never a made-up one.
String suggestionErrorText(AppLocalizations l10n, Object error) {
  final kind = error is SuggestionException ? error.error : null;
  return switch (kind) {
    SuggestionError.rateLimited => l10n.suggestionsErrorRateLimited,
    SuggestionError.titleTooShort => l10n.suggestionsErrorTitleShort,
    SuggestionError.titleTooLong => l10n.suggestionsErrorTitleLong,
    SuggestionError.textTooLong => l10n.suggestionsErrorTextLong,
    SuggestionError.notFound => l10n.suggestionsErrorNotFound,
    _ => l10n.errorGeneric,
  };
}
