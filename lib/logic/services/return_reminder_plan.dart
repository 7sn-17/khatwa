import 'package:flutter/foundation.dart';

/// How many reminders one batch arms at app open.
///
/// The app arms the whole series at once; if it is never opened again the
/// device cannot schedule another after the last one fires. Thirty covers the
/// next three months (2 days, then every 3 days), and every app open cancels
/// the batch and starts again from the first text.
const int kReturnReminderCount = 30;

/// The first reminder waits this many calendar days after the last app open.
const int kReturnReminderFirstDelayDays = 2;

/// Every later reminder is this many calendar days after the one before it.
const int kReturnReminderIntervalDays = 3;

/// The local wall-clock hour every return reminder fires at (6:00 PM).
const int kReturnReminderHour = 18;

/// A reserved block of notification ids, separate from every other local
/// reminder. Ids are fixed per slot so one open can cancel exactly the batch it
/// armed before and schedule the next batch over the same ids.
const int kReturnReminderIdBase = 0x7FFD0000;

/// The stable notification id for reminder [index] in the batch.
int returnReminderId(int index) => kReturnReminderIdBase + index;

/// One fixed Arabic message for the return reminder.
@immutable
class ReturnReminderCopy {
  /// Creates a return-reminder message.
  const ReturnReminderCopy({required this.title, required this.body});

  /// Notification title, used verbatim.
  final String title;

  /// Notification body, used verbatim.
  final String body;
}

/// The three messages, shown in this order and repeating forever.
const List<ReturnReminderCopy> kReturnReminderCopies = <ReturnReminderCopy>[
  ReturnReminderCopy(
    title: 'وينك؟ من زمان ما شفناك',
    body: 'افتح خطوة وكمل وردك من مطرح ما وقفت.',
  ),
  ReturnReminderCopy(
    title: 'لسا وردك ناطرك، وينك؟',
    body: 'لا تخليه يتراكم عليك أكثر.',
  ),
  ReturnReminderCopy(title: 'طولت الغيبة علينا', body: 'افتح خطوة وكمل وردك.'),
];

/// One scheduled return reminder: its slot, fire instant and exact copy.
@immutable
class ReturnReminderOccurrence {
  /// Creates an occurrence.
  const ReturnReminderOccurrence({
    required this.index,
    required this.id,
    required this.at,
    required this.title,
    required this.body,
  });

  /// Position in the batch, from 0.
  final int index;

  /// Stable notification id for this slot.
  final int id;

  /// Fire instant in the device's local time.
  final DateTime at;

  /// The exact notification title.
  final String title;

  /// The exact notification body.
  final String body;
}

/// Plans the full batch of return reminders from the moment the app is opened.
///
/// The first fires two calendar days after [now] at 6:00 PM device time, then
/// every three calendar days. Texts cycle 1 → 2 → 3 → 1 from the first slot,
/// so an app open always restarts the rotation at the first message. Uses the
/// device's own local `DateTime`, so DST follows the phone's wall clock and
/// never Damascus time.
List<ReturnReminderOccurrence> planReturnReminders({
  required DateTime now,
  int count = kReturnReminderCount,
}) {
  if (count <= 0) return const <ReturnReminderOccurrence>[];
  return <ReturnReminderOccurrence>[
    for (var index = 0; index < count; index++)
      _occurrence(now: now, index: index),
  ];
}

ReturnReminderOccurrence _occurrence({
  required DateTime now,
  required int index,
}) {
  final copy = kReturnReminderCopies[index % kReturnReminderCopies.length];
  final days =
      kReturnReminderFirstDelayDays + index * kReturnReminderIntervalDays;
  final at = DateTime(now.year, now.month, now.day + days, kReturnReminderHour);
  return ReturnReminderOccurrence(
    index: index,
    id: returnReminderId(index),
    at: at,
    title: copy.title,
    body: copy.body,
  );
}
