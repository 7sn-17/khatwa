/// One finished khatmah round of a group (maps `group_khatmahs`, PRD §9).
///
/// A group reads the Quran in rounds («حلقة الختمة»): when it reaches page 604
/// the round is settled, archived with its day and certificate payload, and a
/// new round starts from page 1 with `groups.khatmah_number` incremented. This
/// is the archive entry the group's khatmah section lists; the live round is
/// read off the group row (`khatmahNumber`, `currentGroupPage`, `pagesPerDay`).
class Khatmah {
  /// Creates one archived round.
  const Khatmah({
    required this.id,
    required this.number,
    required this.pages,
    required this.memberCount,
    this.groupName,
    this.finishedDay,
    this.finishedAt,
    this.certificate,
  });

  /// Decodes one `group_khatmahs` row.
  factory Khatmah.fromJson(Map<String, Object?> json) => Khatmah(
    id: json['id']! as String,
    number: (json['number'] as int?) ?? 1,
    pages: (json['pages'] as int?) ?? 604,
    memberCount: (json['member_count'] as int?) ?? 0,
    groupName: json['group_name'] as String?,
    finishedDay: json['finished_day'] == null
        ? null
        : DateTime.parse(json['finished_day']! as String),
    finishedAt: json['finished_at'] == null
        ? null
        : DateTime.parse(json['finished_at']! as String).toLocal(),
    certificate: KhatmahCertificate.tryParse(json['certificate']),
  );

  /// The archived round's id.
  final String id;

  /// The round number: 1 for the group's first khatmah, then 2, 3, …
  final int number;

  /// The pages the round covered (604 in a full khatmah).
  final int pages;

  /// How many members were in the group when it finished.
  final int memberCount;

  /// The group's name at the time of completion (it may have been renamed).
  final String? groupName;

  /// The Damascus day the round finished.
  final DateTime? finishedDay;

  /// When it was settled, in the device's local time for display.
  final DateTime? finishedAt;

  /// The certificate payload this round was archived with, or null when it
  /// carries none (an older row, or an empty payload). The certificate surface
  /// draws it; nothing else reads it.
  final KhatmahCertificate? certificate;
}

/// The certificate payload of one finished round
/// (`group_khatmahs.certificate`).
///
/// `settle_khatmah` builds it, so every fact here is the server's own: the
/// group's name at the time, the round number, the page count, the daily wird,
/// the day range, and one row per member who read in that round — including
/// members who have since left. An empty or unreadable payload decodes to
/// null, so a screen can say plainly that a round has no certificate instead of
/// drawing an empty one.
class KhatmahCertificate {
  /// Creates one certificate payload.
  const KhatmahCertificate({
    required this.group,
    required this.number,
    required this.pages,
    required this.pagesPerDay,
    required this.memberCount,
    required this.members,
    this.startedDay,
    this.finishedDay,
    this.finishedAt,
  });

  /// Decodes an archived round's `certificate` jsonb, or null when it carries
  /// nothing to draw.
  static KhatmahCertificate? tryParse(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final group = _string(raw['group']);
    final members = _members(raw['members']);
    // A round with no participants has no certificate to draw; the screen says
    // so plainly rather than painting an empty frame.
    if (group.isEmpty && members.isEmpty) return null;
    final pages = _int(raw['pages']);
    return KhatmahCertificate(
      group: group,
      number: _int(raw['khatmah']),
      pages: pages <= 0 ? 604 : pages,
      pagesPerDay: _int(raw['pages_per_day']),
      memberCount: _int(raw['member_count']),
      members: members,
      startedDay: _day(raw['started_day']),
      finishedDay: _day(raw['finished_day']),
      finishedAt: _instant(raw['finished_at']),
    );
  }

  /// The group's name when the round closed.
  final String group;

  /// The round number (`الختمة N`).
  final int number;

  /// The pages the round covered (604 in a full khatmah).
  final int pages;

  /// The group's daily wird during the round.
  final int pagesPerDay;

  /// How many members read in the round, as the server counted them.
  final int memberCount;

  /// Everyone who read in the round, with the pages each one read.
  final List<KhatmahCertificateMember> members;

  /// The Damascus day the round started.
  final DateTime? startedDay;

  /// The Damascus day the round finished.
  final DateTime? finishedDay;

  /// When the round was settled, in the device's local time.
  final DateTime? finishedAt;
}

/// One participant on a certificate: the name the server recorded, the pages
/// they read in the round, and whether they reached the end of the mushaf.
class KhatmahCertificateMember {
  /// Creates one participant row.
  const KhatmahCertificateMember({
    required this.name,
    required this.pagesRead,
    required this.completed,
  });

  /// The member's display name at the time the round closed.
  final String name;

  /// The pages they read in this round, as the server counted them.
  final int pagesRead;

  /// Whether their pointer reached the end of the mushaf in this round.
  final bool completed;
}

/// A payload's string member, or an empty string when it is missing.
String _string(Object? value) => value is String ? value : '';

/// A payload's integer member, or 0 when it is missing.
int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return 0;
}

/// A payload's `YYYY-MM-DD` date, or null when it is missing or unreadable.
DateTime? _day(Object? value) =>
    value is String && value.isNotEmpty ? DateTime.tryParse(value) : null;

/// A payload's timestamp in the device's local time, or null.
DateTime? _instant(Object? value) => value is String && value.isNotEmpty
    ? DateTime.tryParse(value)?.toLocal()
    : null;

/// The participants inside a payload, skipping rows with no name.
List<KhatmahCertificateMember> _members(Object? raw) {
  if (raw is! List<Object?>) return const <KhatmahCertificateMember>[];
  final members = <KhatmahCertificateMember>[];
  for (final item in raw) {
    if (item is! Map<Object?, Object?>) continue;
    final name = _string(item['name']);
    if (name.isEmpty) continue;
    members.add(
      KhatmahCertificateMember(
        name: name,
        pagesRead: _int(item['pages_read']),
        completed: item['completed'] == true,
      ),
    );
  }
  return members;
}
