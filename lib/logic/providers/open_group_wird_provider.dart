import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'open_group_wird_provider.g.dart';

/// The group whose wird the app was asked to open from outside itself, or null.
///
/// A tapped notification is **not** a URL: a group's wird lives inside the
/// shell's Today tab, and *which* group that tab shows is state there
/// (`SelectedGroupId` holds the choice, `currentGroupProvider` resolves it
/// against the member's real groups). So the request travels as a value the
/// shell consumes, not as a route it navigates to — which also makes it work on
/// a cold start, where the tap is handled before the shell exists at all.
///
/// Kept alive on purpose: the request has to outlive whichever widget asked for
/// it, and the shell may not be built yet.
@Riverpod(keepAlive: true)
class OpenGroupWird extends _$OpenGroupWird {
  @override
  String? build() => null;

  /// Asks the shell to show [groupId]'s wird.
  void request(String groupId) => state = groupId;

  /// The shell has shown it, so it must not be applied a second time.
  void consumed() => state = null;
}
