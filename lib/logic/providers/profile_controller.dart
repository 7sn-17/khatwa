import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/logic/providers/adhkar_reminder_provider.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/avatar_cache.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/mazayada_provider.dart';
import 'package:khatwa/logic/providers/name_cache.dart';
import 'package:khatwa/logic/providers/notification_provider.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/logic/providers/return_reminder_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_controller.g.dart';

/// The signed-in user's profile.
///
/// Loads it, seeds it from the Google identity when the database trigger has
/// not, and edits it. Widgets talk to this controller only — never to Supabase.
@riverpod
class ProfileController extends _$ProfileController {
  @override
  Future<Profile?> build() async {
    final account = ref.watch(accountUserProvider);
    if (account == null) return null;

    final repository = ref.watch(profileRepositoryProvider);
    final existing = await repository.fetchProfile(account.id);
    final profile =
        existing ??
        await repository.upsertProfile(
          id: account.id,
          displayName: account.name,
          avatarUrl: account.avatarUrl,
        );
    // Remember the effective photo so the next cold start draws it at once,
    // before this profile has finished loading (and so a removed photo
    // clears the cache).
    await ref
        .read(avatarCacheProvider.notifier)
        .set(profile.avatarUrl ?? account.avatarUrl);
    // Same for the name: the next cold start draws the saved name on its first
    // frame instead of showing Google's and swapping a moment later.
    await ref.read(nameCacheProvider.notifier).set(profile.displayName);
    return profile;
  }

  /// Saves a new display name (trimmed) and updates the local state.
  ///
  /// The name also lives on every row the server renders for this member — the
  /// day view, both rankings, the log, the bidders — so those reads are
  /// invalidated here. Without this a rename showed up on the profile card and
  /// nowhere else until the app was restarted.
  Future<void> rename(String rawName) async {
    final name = rawName.trim();
    final account = ref.read(accountUserProvider);
    if (account == null || name.isEmpty) return;

    final updated = await ref
        .read(profileRepositoryProvider)
        .updateDisplayName(account.id, name);
    await ref.read(nameCacheProvider.notifier).set(updated.displayName);
    state = AsyncData(updated);
    _invalidateNameReads(account.id);
  }

  /// Saves a new avatar URL (or clears it) and updates the local state.
  ///
  /// The new picture shows immediately: the UI is updated optimistically while
  /// the row is written, and the image itself is already in the disk cache.
  Future<void> setAvatar(String? url) async {
    final account = ref.read(accountUserProvider);
    if (account == null) return;
    final previous = state;
    state = AsyncData(previous.value?.copyWith(avatarUrl: url));
    try {
      final updated = await ref
          .read(profileRepositoryProvider)
          .updateAvatar(account.id, url);
      state = AsyncData(updated);
      // Keep the launch cache in step, so the new photo survives a restart.
      await ref
          .read(avatarCacheProvider.notifier)
          .set(updated.avatarUrl ?? account.avatarUrl);
      _invalidateNameReads(account.id);
    } on Object {
      state = previous;
      rethrow;
    }
  }

  /// Re-reads every provider that renders this member's name or picture.
  ///
  /// The profile card is not the only place the member is drawn: the Today
  /// header, the group's members list, both rankings, the log and the bidders
  /// all carry their own copy of the name and avatar, read from the server.
  /// One edit must reach all of them at once — never a restart — so all of
  /// those families are invalidated together. Each is a handful of small,
  /// already-cached reads, and a rename or a photo is rare, so the burst is
  /// cheap; a family with no live instance costs nothing.
  void _invalidateNameReads(String userId) =>
      KhatwaInvalidation.afterIdentity(ref.invalidate, userId);

  /// Signs the user out.
  ///
  /// First forgets this device's notification registration, so the account
  /// stops reaching it, and clears the local caches so the next account
  /// does not see them (PRD §12.5, §15.4). Signing out must work offline too.
  Future<void> signOut() async {
    final tokens = ref.read(deviceTokenStoreProvider);
    final token = tokens.read();
    if (token != null) {
      try {
        await ref.read(notificationRepositoryProvider).unregisterDevice(token);
      } on Object {
        // Best effort: never block signing out.
      }
      await tokens.clear();
    }
    await ref.read(groupDayStoreProvider).clear();
    // The queues and the shown group belong to the account that just left, so
    // the next one must not inherit them (owner's report, 2026-12-15).
    await ref.read(pendingWirdStoreProvider).clear();
    await ref.read(mazayadaSessionStoreProvider).clearAll();
    await ref.read(offlineQueueStoreProvider).clear();
    await ref.read(offlineWorkSchedulerProvider).syncSchedule(0);
    await ref.read(selectedGroupIdProvider.notifier).select(null);
    await _clearReminders();
    await ref.read(authRepositoryProvider).signOut();
    // Everything the server had already told this account is dropped with it,
    // so the next sign-in starts from its own reads (KhatwaInvalidation).
    KhatwaInvalidation.afterSignOut(ref.invalidate);
  }

  /// Deletes the account server-side and clears the session (PRD §5.3).
  ///
  /// Also clears the local notification registration and caches so nothing of
  /// this account is left on the device.
  Future<void> deleteAccount() async {
    await ref.read(authRepositoryProvider).deleteAccount();
    await ref.read(deviceTokenStoreProvider).clear();
    await ref.read(groupDayStoreProvider).clear();
    await ref.read(pendingWirdStoreProvider).clear();
    await ref.read(mazayadaSessionStoreProvider).clearAll();
    await ref.read(offlineQueueStoreProvider).clear();
    await ref.read(offlineWorkSchedulerProvider).syncSchedule(0);
    await ref.read(selectedGroupIdProvider.notifier).select(null);
    await _clearReminders();
    KhatwaInvalidation.afterSignOut(ref.invalidate);
  }

  /// Clears this device's own reminders: the scheduled notifications and the
  /// settings behind them (Stage C, 3.7). They belong to the account that just
  /// left, so the next one must not inherit them.
  Future<void> _clearReminders() async {
    await ref.read(reminderServiceProvider).cancelAll();
    await ref.read(adhkarReminderServiceProvider).cancelAll();
    await ref.read(returnReminderServiceProvider).cancelAll();
    await ref.read(reminderPrefsStoreProvider).clearAll();
  }
}
