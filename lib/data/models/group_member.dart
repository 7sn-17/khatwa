import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:khatwa/core/models/group_role.dart';

part 'group_member.freezed.dart';
part 'group_member.g.dart';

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
