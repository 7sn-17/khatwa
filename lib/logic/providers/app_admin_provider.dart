import 'package:khatwa/data/models/admin_limit_request.dart';
import 'package:khatwa/data/repositories/app_admin_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_admin_provider.g.dart';

/// The app admin's repository (one small queue read + one write per decision).
@Riverpod(keepAlive: true)
AppAdminRepository appAdminRepository(Ref ref) => AppAdminRepository();

/// Whether the signed-in user is the platform app admin — a **server** fact
/// (`my_app_admin`), so the entry point can never be drawn from local state.
///
/// The screen tolerates a failure: an unreadable flag means "not the admin",
/// and no row appears, which is the honest default.
@riverpod
Future<bool> myAppAdmin(Ref ref) =>
    ref.watch(appAdminRepositoryProvider).isAppAdmin();

/// The member-limit requests waiting for the app admin, oldest first.
///
/// Read once when the screen opens, and invalidated after a decision writes —
/// never polled, never refreshed on a timer.
@riverpod
Future<List<AdminLimitRequest>> appAdminLimitRequests(Ref ref) =>
    ref.watch(appAdminRepositoryProvider).fetchLimitRequests();
