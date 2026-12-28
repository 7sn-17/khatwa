import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One completed dhikr item waiting for (or sent to) the server.
class AdhkarItemEvent {
  /// Creates the event.
  const AdhkarItemEvent({
    required this.category,
    required this.itemId,
    required this.repeat,
    required this.totalItems,
    required this.startedAt,
    required this.completedAt,
  });

  /// Decodes a queued event.
  factory AdhkarItemEvent.fromJson(Map<String, Object?> json) =>
      AdhkarItemEvent(
        category: (json['category'] as String?) ?? '',
        itemId: (json['item_id'] as String?) ?? '',
        repeat: (json['repeat'] as num?)?.toInt() ?? 1,
        totalItems: (json['total_items'] as num?)?.toInt() ?? 1,
        startedAt: DateTime.tryParse('${json['started_at']}') ?? DateTime.now(),
        completedAt:
            DateTime.tryParse('${json['completed_at']}') ?? DateTime.now(),
      );

  /// Category key.
  final String category;

  /// Item id.
  final String itemId;

  /// Required repeats.
  final int repeat;

  /// Items in the category.
  final int totalItems;

  /// When the first tap on this item happened.
  final DateTime startedAt;

  /// When the required count completed.
  final DateTime completedAt;

  /// Encodes for the offline queue.
  Map<String, Object?> toJson() => <String, Object?>{
    'category': category,
    'item_id': itemId,
    'repeat': repeat,
    'total_items': totalItems,
    'started_at': startedAt.toUtc().toIso8601String(),
    'completed_at': completedAt.toUtc().toIso8601String(),
  };
}

/// One 30-second page display waiting for (or sent to) the server.
class PageReadEvent {
  /// Creates the event.
  const PageReadEvent({
    required this.page,
    required this.shownAt,
    required this.completedAt,
    this.groupId,
    this.assignmentId,
  });

  /// Decodes a queued event.
  factory PageReadEvent.fromJson(Map<String, Object?> json) => PageReadEvent(
    page: (json['page'] as num?)?.toInt() ?? 1,
    shownAt: DateTime.tryParse('${json['shown_at']}') ?? DateTime.now(),
    completedAt: DateTime.tryParse('${json['completed_at']}') ?? DateTime.now(),
    groupId: json['group_id'] as String?,
    assignmentId: json['assignment_id'] as String?,
  );

  /// Mushaf page number.
  final int page;

  /// When the page settled on screen.
  final DateTime shownAt;

  /// When it was recorded (kept for the legacy queue shape).
  final DateTime completedAt;

  /// The group session, when one is open.
  final String? groupId;

  /// The daily assignment whose page this is, when reading a wird.
  final String? assignmentId;

  /// Encodes for the offline queue.
  Map<String, Object?> toJson() => <String, Object?>{
    'page': page,
    'shown_at': shownAt.toUtc().toIso8601String(),
    'completed_at': completedAt.toUtc().toIso8601String(),
    'group_id': groupId,
    if (assignmentId != null) 'assignment_id': assignmentId,
  };
}

/// The server rejected an event for good (too fast, too old, malformed). It
/// must be dropped rather than retried forever.
class ReadingActivityRejected implements Exception {
  /// Creates a rejection.
  const ReadingActivityRejected(this.code);

  /// Short server error code.
  final String code;
}

/// The two anti-cheat server writes.
class ReadingActivityRepository {
  /// Records one completed dhikr item.
  Future<void> recordAdhkarItem(AdhkarItemEvent event) async {
    try {
      await SupabaseService.client.rpc<Object?>(
        'record_adhkar_item',
        params: <String, Object?>{
          'p_category': event.category,
          'p_item_id': event.itemId,
          'p_repeat': event.repeat,
          'p_total_items': event.totalItems,
          'p_started_at': event.startedAt.toUtc().toIso8601String(),
          'p_completed_at': event.completedAt.toUtc().toIso8601String(),
        },
      );
    } on PostgrestException catch (error) {
      if (_permanent(error.message)) {
        throw ReadingActivityRejected(error.message);
      }
      rethrow;
    }
  }

  /// Records one page actually shown inside today's assignment.
  ///
  /// The server validates ownership, day, assignment range and frozen state;
  /// the call is idempotent per page.
  Future<bool> recordReadingPage({
    required String assignmentId,
    required int page,
    DateTime? shownAt,
  }) async {
    try {
      final result = await SupabaseService.client.rpc<Object?>(
        'record_reading_page',
        params: <String, Object?>{
          'p_assignment': assignmentId,
          'p_page': page,
          if (shownAt != null) 'p_seen_at': shownAt.toUtc().toIso8601String(),
        },
      );
      return result == true;
    } on PostgrestException catch (error) {
      if (_permanent(error.message)) {
        throw ReadingActivityRejected(error.message);
      }
      rethrow;
    }
  }

  /// Legacy page-display event kept for old queued records only.
  Future<void> recordPageDisplay(PageReadEvent event) async {
    try {
      await SupabaseService.client.rpc<Object?>(
        'record_page_display',
        params: <String, Object?>{
          'p_page': event.page,
          'p_shown_at': event.shownAt.toUtc().toIso8601String(),
          'p_completed_at': event.completedAt.toUtc().toIso8601String(),
          'p_group_id': event.groupId,
        },
      );
    } on PostgrestException catch (error) {
      if (_permanent(error.message)) {
        throw ReadingActivityRejected(error.message);
      }
      rethrow;
    }
  }

  static bool _permanent(String message) =>
      message.contains('too_fast') ||
      message.contains('too_old') ||
      message.contains('too_short') ||
      message.contains('invalid_') ||
      message.contains('not_authenticated');
}
