import 'package:khatwa/data/models/admin_member.dart';
import 'package:khatwa/data/models/admin_overview.dart';
import 'package:khatwa/data/models/admin_requests.dart';
import 'package:khatwa/data/models/support_ticket.dart';
import 'package:khatwa/data/repositories/group_repository.dart';
import 'package:khatwa/data/repositories/support_repository.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'admin_provider.g.dart';

/// The support repository (one-way tickets and replies).
@Riverpod(keepAlive: true)
SupportRepository supportRepository(Ref ref) => SupportRepository();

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

/// The caller's support tickets, newest activity first.
@riverpod
Future<List<SupportTicketSummary>> supportTickets(Ref ref) =>
    ref.watch(supportRepositoryProvider).fetchTickets();

/// The Support tab's red badge: unread replies, counted by the server.
@riverpod
Future<int> unreadSupport(Ref ref) =>
    ref.watch(supportRepositoryProvider).fetchUnreadCount();

/// One ticket with its replies — one call when a card is opened.
@riverpod
Future<SupportTicketDetail> supportTicket(Ref ref, String ticketId) =>
    ref.watch(supportRepositoryProvider).fetchTicket(ticketId);
