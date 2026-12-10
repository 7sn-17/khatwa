/// One event in a group's log (maps `group_log`, PRD §9).
///
/// Events are recorded **by triggers**, so every real change is here even if a
/// write path forgets to log it. The server also resolves the two names and the
/// time, because neither can be trusted to the device:
///
/// * [actorName] is who did it, [subjectName] is who it happened to. A member
///   who left is no longer in the group's member list, so the screen could not
///   turn their id into a name on its own.
/// * [day], [dayOffset] and [clock] are Damascus facts. The device clock is
///   never the time authority (AGENTS.md), so a phone in another timezone still
///   groups last night's join under yesterday.
class GroupEvent {
  /// Creates one log event.
  const GroupEvent({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.day,
    required this.dayOffset,
    required this.clock,
    this.actorId,
    this.actorName,
    this.subjectName,
    this.data = const <String, Object?>{},
  });

  /// Decodes one `group_log` row.
  factory GroupEvent.fromJson(Map<String, Object?> json) => GroupEvent(
    id: (json['id']! as num).toInt(),
    kind: json['kind']! as String,
    actorId: json['actor_id'] as String?,
    actorName: json['actor_name'] as String?,
    subjectName: json['subject_name'] as String?,
    data:
        (json['data'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{},
    createdAt: DateTime.parse(json['created_at']! as String),
    day: DateTime.parse(json['day']! as String),
    dayOffset: (json['day_offset']! as num).toInt(),
    clock: json['clock']! as String,
  );

  /// The event's row id (the paging cursor is its time, this keeps order).
  final int id;

  /// What happened: `member_joined`, `group_renamed`, `bid_placed`, …
  final String kind;

  /// Who did it, when the event has an actor.
  final String? actorId;

  /// The actor's name at read time.
  final String? actorName;

  /// Who it happened to: the joining member, the kicked member, the bidder.
  final String? subjectName;

  /// The payload the trigger wrote (old → new values, pages, the day, …).
  final Map<String, Object?> data;

  /// The exact instant, in UTC.
  final DateTime createdAt;

  /// The Damascus calendar day the event happened on.
  final DateTime day;

  /// How many days ago that was, from the server's Damascus today.
  final int dayOffset;

  /// The Damascus wall clock as `HH:MM` (24-hour, formatted by the screen).
  final String clock;

  /// The member the event is about, falling back to whoever did it.
  String get person => subjectName ?? actorName ?? '';

  /// A payload value as text, or null when absent.
  String? text(String key) {
    final value = data[key];
    if (value == null) return null;
    return value.toString();
  }

  /// A payload value as an int, or null when absent or not a number.
  int? number(String key) {
    final value = data[key];
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}
