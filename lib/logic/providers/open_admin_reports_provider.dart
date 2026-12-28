import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'open_admin_reports_provider.g.dart';

/// A request, from the inbox, to open the app administration's reports desk.
///
/// A new-report notice reaches application administrators only; tapping it
/// opens the reports section of the admin dashboard. The destination travels
/// as a **value** the shell consumes, never as a route pushed by the sheet —
/// the same rule as the Today and suggestion requests. That also makes a cold
/// start work, where the tap is handled before the shell exists.
@Riverpod(keepAlive: true)
class OpenAdminReports extends _$OpenAdminReports {
  @override
  int build() => 0;

  /// Asks the shell to open the app-admin reports section.
  ///
  /// Every request increments the token, so a notice tapped while the desk is
  /// already opening is not silently swallowed; the shell resets it to zero
  /// once consumed.
  void request() => state = state + 1;

  /// Clears the request after the shell has opened the destination.
  void consumed() => state = 0;
}
