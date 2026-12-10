import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'selected_group_provider.g.dart';

/// The group the day screens are showing, kept across launches.
///
/// The approved design puts a group chooser on the Today screen (the pill on
/// the wird card) and the Group screen follows the same choice. A member of
/// several groups must not be sent back to their first group on every cold
/// start, so the pick is persisted.
///
/// This holds only the *stored id*. [currentGroupProvider] resolves it against
/// the member's real groups, so a group they have left can never be shown.
@Riverpod(keepAlive: true)
class SelectedGroupId extends _$SelectedGroupId {
  /// Shared-preferences key holding the chosen group id.
  static const String key = 'selected_group_id';

  @override
  String? build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final value = prefs.getString(key);
    return value == null || value.isEmpty ? null : value;
  }

  /// Persists [groupId] as the shown group; a null or empty id clears it, so
  /// the screens fall back to the member's first group.
  Future<void> select(String? groupId) async {
    final value = groupId == null || groupId.isEmpty ? null : groupId;
    state = value;
    final prefs = ref.read(sharedPreferencesProvider);
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }
}

/// The group the day screens show right now.
///
/// The stored choice wins while it is still one of the member's groups;
/// otherwise it falls back to their first **active** group (an ended group is
/// history and is never the day's group), and to null when they are in none.
///
/// The stored id is deliberately *not* rewritten here: resolving is a read, and
/// a provider should not write. Picking a group in the UI calls
/// [SelectedGroupId.select], which is what makes the choice stick.
@riverpod
Future<Group?> currentGroup(Ref ref) async {
  final chosen = ref.watch(selectedGroupIdProvider);
  final groups = await ref.watch(myGroupsProvider.future);
  if (groups.isEmpty) return null;

  final active = <Group>[
    for (final g in groups)
      if (!g.isEnded) g,
  ];
  final pool = active.isEmpty ? groups : active;
  for (final group in pool) {
    if (group.id == chosen) return group;
  }
  return pool.first;
}
