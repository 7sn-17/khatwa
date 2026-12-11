import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'open_today_provider.g.dart';

/// A request, from outside the app, to open its Today screen — showing
/// `groupId`'s wird when the tap named a group.
typedef TodayRequest = ({String? groupId});

/// What the app was asked to open from outside itself, or null for nothing.
///
/// A tapped notification is **not** a URL: a group's wird lives inside the
/// shell's Today tab, and *which* group that tab shows is state there
/// (`SelectedGroupId` holds the choice, `currentGroupProvider` resolves it
/// against the member's real groups). So the request travels as a value the
/// shell consumes, not as a route it navigates to — which also makes it work on
/// a cold start, where the tap is handled before the shell exists at all.
///
/// A tap that names no group (a personal milestone, the weekly summary) is
/// still a request: it opens Today without changing which group is shown.
///
/// Kept alive on purpose: the request has to outlive whichever widget asked for
/// it, and the shell may not be built yet.
@Riverpod(keepAlive: true)
class OpenToday extends _$OpenToday {
  @override
  TodayRequest? build() => null;

  /// Asks for Today, choosing [groupId]'s wird when a group came with the tap.
  ///
  /// The newest request is the one the member just tapped, so it replaces an
  /// older one; repeating the request that is already waiting is a no-op — it
  /// is about to be shown, and the shell must not be woken twice for it.
  void request({String? groupId}) {
    if (state == (groupId: groupId)) return;
    state = (groupId: groupId);
  }

  /// The shell has shown it, so it must not be applied a second time.
  void consumed() => state = null;
}
