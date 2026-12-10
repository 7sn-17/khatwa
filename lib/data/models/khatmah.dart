/// One finished khatmah round of a group (maps `group_khatmahs`, PRD §9).
///
/// A group reads the Quran in rounds («حلقة الختمة»): when it reaches page 604
/// the round is settled, archived with its day and certificate payload, and the
/// next round starts from page 1 with `groups.khatmah_number` incremented. This
/// is the archive entry the group's khatmah section lists; the live round is read
/// off the group row (`khatmahNumber`, `currentGroupPage`, `pagesPerDay`).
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
}
