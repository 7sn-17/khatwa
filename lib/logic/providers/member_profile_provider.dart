import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/data/repositories/member_profile_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'member_profile_provider.g.dart';

/// The member-profile read.
@riverpod
MemberProfileRepository memberProfileRepository(Ref ref) =>
    MemberProfileRepository();

/// One member's profile, scoped to a group when one is named.
///
/// Keyed on **both** ids, so the same member opened from Ranking (no group) and
/// from a group's roster is two different answers and neither can be served the
/// other's — the group-scoped facts are not the app-wide ones.
///
/// Auto-disposed: a sheet is opened, read and closed, and holding every profile
/// a member ever looked at would be a cache nobody asked for.
@riverpod
Future<MemberProfileSummary> memberProfile(
  Ref ref,
  ({String userId, String? groupId}) key,
) => ref
    .watch(memberProfileRepositoryProvider)
    .fetch(userId: key.userId, groupId: key.groupId);
