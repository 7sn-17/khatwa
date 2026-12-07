/// A notification that arrived while the app was open, reduced to what the UI
/// shows. Lives in `core` so screens never import Firebase types.
class PushMessage {
  /// Creates a push message.
  const PushMessage({this.title, this.body});

  /// The notification title, if any.
  final String? title;

  /// The notification body, if any.
  final String? body;

  /// One line for a snackbar: the non-empty parts joined with a dash.
  String get text => [
    title,
    body,
  ].whereType<String>().where((part) => part.isNotEmpty).join(' — ');
}
