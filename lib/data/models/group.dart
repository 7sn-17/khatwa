import 'package:freezed_annotation/freezed_annotation.dart';

part 'group.freezed.dart';
part 'group.g.dart';

/// Whether a group is invite-only or discoverable (PRD §6.3).
enum GroupType { private, public }

/// Who can join a group (PRD §6.3): `open` (anyone), `approval` (a moderator
/// must accept the request — the default for a private group), or `code` (the
/// invite code alone is enough). The DB column is `join_policy`.
enum JoinPolicy { open, approval, code }

/// Lifecycle state of a group (PRD §14.2).
enum GroupStatus { active, finished, deleted }

/// A group and its group-wide page pointer (maps `groups`, PRD §14.2).
@freezed
abstract class Group with _$Group {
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
    // Defaults to `approval` only as a decode fallback; every server row
    // carries the real `join_policy`.
    @Default(JoinPolicy.approval) JoinPolicy joinPolicy,
    // The group's streak: successful days since the last break, maintained by
    // `recompute_streaks` on the group row. Null only when the column was not
    // returned, so the card can show nothing rather than a made-up 0.
    int? groupStreak,
    // The current khatmah round: the group's page pointer is inside round
    // `khatmahNumber`. When the pointer reaches 604 the round is settled and
    // archived, and this number goes up by one (PRD §9).
    @Default(1) int khatmahNumber,
    // When the current round started (Damascus time, from the server).
    DateTime? khatmahStartedAt,
    // Per-group feature switches (PRD §6.4). Off means the group refuses the
    // feature on the server *and* the app hides it. They default to on, so a
    // decode of an older row never changes what a group gets.
    @Default(true) bool encourageOn,
    @Default(true) bool biddingOn,
    @Default(true) bool freezeOn,
    @Default(true) bool rankingOn,
    // The group's chosen look. Null on a group created before the columns
    // existed (and on one whose admin never picked), so the mapper keeps its
    // id-derived icon and gradient for exactly that case.
    String? iconName,
    // An index into the app's cover palette; the mapper clamps it into range.
    int? cover,
    // The ImageKit HTTPS URL of the group picture, or null for none.
    String? pictureUrl,
    // The cached count of active members, maintained by a trigger on the
    // server. The app needs it for one reason: the cost tiers. A group above
    // 30 members carries no Realtime stream, so its screens refresh by hand.
    @Default(0) int memberCount,
  }) = _Group;

  const Group._();

  /// Decodes a `groups` row.
  factory Group.fromJson(Map<String, Object?> json) => _$GroupFromJson(json);

  /// Whether the group has been ended. An ended group is history: it is no
  /// longer distributed to, but an admin can still delete it (PRD §6.5).
  bool get isEnded => status == GroupStatus.finished;
}
