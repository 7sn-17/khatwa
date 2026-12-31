import 'dart:async';

import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/reading_activity_sync.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reading_activity_provider.g.dart';

/// The app-wide anti-cheat write queue for adhkar completions and page
/// displays. One instance for the process.
@Riverpod(keepAlive: true)
ReadingActivitySync readingActivitySync(Ref ref) => ReadingActivitySync(
  ref.watch(sharedPreferencesProvider),
  ReadingActivityRepository(),
  (groupId) {
    KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
    ref.read(offlineRevisionProvider.notifier).bump();
    unawaited(
      ref
          .read(offlineWorkSchedulerProvider)
          .syncSchedule(ref.read(offlineSyncProvider).pendingCount),
    );
  },
);
