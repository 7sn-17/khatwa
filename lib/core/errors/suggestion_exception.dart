/// Why a «رأيك مسموع» call was refused.
///
/// The server owns every rule — the text lengths, the category, the daily
/// limit, who may change a state or delete — and answers with a named refusal
/// (see `supabase/migrations/*_batch_7_suggestions.sql`). This is only the name
/// the UI needs to say **one clean sentence** in the sheet or card it came
/// from.
enum SuggestionError {
  /// No session: the caller must be signed in.
  notSignedIn,

  /// The title is under eight characters once trimmed.
  titleTooShort,

  /// The title is over sixty characters.
  titleTooLong,

  /// The body is over three hundred characters.
  textTooLong,

  /// The category is not one of the four.
  invalidCategory,

  /// The member has reached the day's suggestion limit.
  rateLimited,

  /// The suggestion is gone (deleted, or never there).
  notFound,

  /// The caller is not the app admin.
  notAppAdmin,

  /// Anything else the server said.
  unknown,
}

/// A refused suggestion call, carrying only the reason the UI needs.
class SuggestionException implements Exception {
  /// Creates a refusal.
  const SuggestionException(this.error);

  /// The named reason.
  final SuggestionError error;

  @override
  String toString() => 'SuggestionException($error)';
}
