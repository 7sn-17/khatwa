import 'package:freezed_annotation/freezed_annotation.dart';

part 'group.freezed.dart';
part 'group.g.dart';

/// Whether a group is invite-only or discoverable (PRD §6.3).
enum GroupType { private, public }

/// Lifecycle state of a group (PRD §14.2).
enum GroupStatus { active, finished, deleted }

/// A group and its group-wide page pointer (maps `groups`, PRD §14.2).
@freezed
abstract class Group with _$Group {
  const Group._();

  /// Creates a group.
  const factory Group({
    required String id,
    required String name,
    required GroupType type,
    required String inviteCode,
    required int pagesPerDay,
    required int currentGroupPage,
    // Null only if the admin's profile was removed without a hand-over; the
    // normal flows always transfer first (PRD §5.3, §6.5).
    required String? adminId,
    required GroupStatus status,
  }) = _Group;

  /// Decodes a `groups` row.
  factory Group.fromJson(Map<String, Object?> json) => _$GroupFromJson(json);

  /// Whether the group has been ended. An ended group is history: it is no
  /// longer distributed to, but an admin can still delete it (PRD §6.5).
  bool get isEnded => status == GroupStatus.finished;
}
