import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'open_suggestion_provider.g.dart';

/// A request, from outside the app, to open «رأيك مسموع» on one suggestion.
///
/// A notice about a suggestion — a reply from «الإدارة», a like, a new idea for
/// an admin — has nothing to do with any group's wird, so it must not travel
/// the Today road. It follows the same rule the Today request does: a placed
/// link is a **value**, not a route. The board is a pushed sub-screen whose
/// state lives in the shell, so the shell consumes this and opens it; that also
/// makes it work on a cold start, where the tap is handled before the shell
/// exists at all.
///
/// Kept alive on purpose: the request has to outlive whichever widget asked for
/// it, and the shell may not be built yet.
@Riverpod(keepAlive: true)
class OpenSuggestion extends _$OpenSuggestion {
  @override
  String? build() => null;

  /// Asks for the suggestion with [suggestionId], highlighted on the board.
  ///
  /// The newest request is the one the member just tapped, so it replaces an
  /// older one; repeating the request that is already waiting is a no-op — it
  /// is about to be shown, and the shell must not be woken twice for it.
  void request(String suggestionId) {
    if (suggestionId.isEmpty || state == suggestionId) return;
    state = suggestionId;
  }

  /// Asks for the board itself, with nothing highlighted.
  ///
  /// An inbox row is the one road that cannot name a suggestion: the inbox
  /// returns the notice, not its payload, so the board opens on the list. The
  /// empty string is the state that means exactly that — the shell hands it on
  /// as "no focus", which the board already understands.
  void requestBoard() {
    if (state == '') return;
    state = '';
  }

  /// The shell has shown it, so it must not be applied a second time.
  void consumed() => state = null;
}
