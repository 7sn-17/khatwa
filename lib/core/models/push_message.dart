/// A notification, reduced to what the app shows and routes on. Lives in `core`
/// so screens never import Firebase types (PRD §12).
class PushMessage {
  /// Creates a push message.
  const PushMessage({
    this.title,
    this.body,
    this.data = const <String, String>{},
  });

  /// The notification title, if any.
  final String? title;

  /// The notification body, if any.
  final String? body;

  /// The data payload (`type`, `group_id`) used to open the right screen.
  final Map<String, String> data;

  /// The notification kind, from the sender (`wird`, `friend_finished`, ...).
  String? get type => _nonEmpty(data['type']);

  /// The group the notification is about, when there is one.
  String? get groupId => _nonEmpty(data['group_id']);

  /// The suggestion this notice is about, when it names one.
  ///
  /// A reply to a suggestion, a like on one, and a new-suggestion alert for an
  /// admin all carry it — which is what turns a tap into «رأيك مسموع» instead
  /// of some group's wird.
  String? get suggestionId => _nonEmpty(data['suggestion_id']);

  /// The server's own row id for this notice, when the sender included it.
  ///
  /// It is what lets a tap on a notification mark exactly that card read, so a
  /// tap from the system and a tap inside the inbox leave the same count.
  int? get notificationId => int.tryParse(data['notification_id'] ?? '');

  /// One line for a snackbar: the non-empty parts joined with a dash.
  String get text => [
    title,
    body,
  ].whereType<String>().where((part) => part.isNotEmpty).join(' — ');

  static String? _nonEmpty(String? value) =>
      value == null || value.isEmpty ? null : value;
}
