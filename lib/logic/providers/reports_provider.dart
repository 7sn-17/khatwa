import 'package:khatwa/data/models/admin_report.dart';
import 'package:khatwa/data/models/my_sanction_state.dart';
import 'package:khatwa/data/repositories/reports_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reports_provider.g.dart';

/// The reports-and-penalties repository.
@Riverpod(keepAlive: true)
ReportsRepository reportsRepository(Ref ref) => ReportsRepository();

/// The key a queue read is addressed by: the group (null for an app admin's
/// all-groups view) and the status filter.
typedef ReportsKey = ({String? groupId, String? status});

/// One page of the queue.
///
/// Auto-disposed: the screen is opened to decide something, and a queue that
/// outlives the decision is a queue that shows a report already settled. Keyed
/// on **both** the group and the filter, so one group's rows can never answer
/// another's question.
@riverpod
Future<List<AdminReport>> adminReportList(Ref ref, ReportsKey key) => ref
    .watch(reportsRepositoryProvider)
    .fetchReports(groupId: key.groupId, status: key.status);

/// The penalties for one group, or for one member inside it.
typedef PenaltiesKey = ({String? groupId, String? userId, bool? activeOnly});

/// One page of the penalties.
@riverpod
Future<List<AdminPenalty>> adminPenaltyList(Ref ref, PenaltiesKey key) => ref
    .watch(reportsRepositoryProvider)
    .fetchPenalties(
      groupId: key.groupId,
      userId: key.userId,
      activeOnly: key.activeOnly,
    );

/// The caller's **own** sanction state — one small read, used to explain a
/// blocked action kindly (title, reason, and a countdown against the server's
/// clock). Auto-disposed, so opening the screen re-reads the truth rather than
/// a stale "you are fine".
@riverpod
Future<MySanctionState> mySanctionState(Ref ref) =>
    ref.watch(reportsRepositoryProvider).fetchMySanctionState();
