import 'package:khatwa/data/models/admin_member.dart';
import 'package:khatwa/data/models/admin_overview.dart';
import 'package:khatwa/data/models/admin_requests.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'admin_provider.g.dart';

/// The admin screen's one read: settings, counts and the caller's own limit
/// request (Stage D).
///
/// Auto-dispose: the screen is opened on demand, so every open re-reads the
/// truth instead of showing a draft that has drifted.
@riverpod
Future<AdminOverview> adminOverview(Ref ref, String groupId) =>
    ref.watch(groupRepositoryProvider).fetchAdminOverview(groupId);

/// The roster behind the Members tab and the transfer sheet.
@riverpod
Future<List<AdminMember>> adminMembers(Ref ref, String groupId) =>
    ref.watch(groupRepositoryProvider).fetchAdminMembers(groupId);

/// Pending join requests — loaded when the Members tab needs them.
@riverpod
Future<List<JoinRequestEntry>> adminJoinRequests(Ref ref, String groupId) =>
    ref.watch(groupRepositoryProvider).fetchJoinRequests(groupId);

/// Open reports — loaded when the Supervision tab needs them.
@riverpod
Future<List<ReportEntry>> adminReports(Ref ref, String groupId) =>
    ref.watch(groupRepositoryProvider).fetchReports(groupId);
