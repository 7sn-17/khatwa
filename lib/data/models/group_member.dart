import 'package:freezed_annotation/freezed_annotation.dart';

part 'group_member.freezed.dart';
part 'group_member.g.dart';

/// A member's role within a group (PRD §14.3).
enum GroupRole { admin, member }

/// A membership row (maps `group_members`, PRD §14.3).
@freezed
abstract class GroupMember with _$GroupMember {
  /// Creates a membership.
  const factory GroupMember({
    required String groupId,
    required String userId,
    required GroupRole role,
    required int personalPagePointer,
    required int personalStreak,
    @Default(false) bool isBanned,
  }) = _GroupMember;

  /// Decodes a `group_members` row.
  factory GroupMember.fromJson(Map<String, Object?> json) =>
      _$GroupMemberFromJson(json);
}
