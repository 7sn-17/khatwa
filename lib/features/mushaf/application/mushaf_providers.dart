import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/application/mushaf_storage.dart';
import 'package:khatwa/features/mushaf/data/mushaf_downloader.dart';
import 'package:khatwa/features/mushaf/data/mushaf_page_store.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mushaf_providers.g.dart';

/// The one HTTP client the mushaf downloads use.
///
/// Kept alive and deliberately **never closed**: a provider comes and goes, the
/// process owns the client, and closing it while a page is in flight is what
/// produced `Bad state: Client is closed` in the update feature.
@Riverpod(keepAlive: true)
http.Client mushafHttpClient(Ref ref) => http.Client();

/// The permanent store of page images.
@Riverpod(keepAlive: true)
MushafPageStore mushafPageStore(Ref ref) => MushafPageStore(
  ref.watch(mushafPagesDirectoryProvider),
  client: ref.watch(mushafHttpClientProvider),
);

/// The background sweep that fills the phone with all 604 pages.
@Riverpod(keepAlive: true)
MushafDownloader mushafDownloader(Ref ref) =>
    MushafDownloader(ref.watch(mushafPageStoreProvider));

/// Bumps every time a page lands on the phone.
///
/// A screen that is waiting for a page watches this, so the page appears by
/// itself the moment it arrives — offline reads included: nothing has to be
/// retried by hand.
@Riverpod(keepAlive: true)
class MushafRevision extends _$MushafRevision {
  @override
  int build() {
    final downloader = ref.watch(mushafDownloaderProvider);
    void listener() => state++;
    downloader.revision.addListener(listener);
    ref.onDispose(() => downloader.revision.removeListener(listener));
    return 0;
  }
}

/// The saved file of [page], or null while it is not on the phone yet.
///
/// Synchronous on purpose: the store is ready at startup, so a cached page is
/// returned in the same frame the reader builds, and the reader never has to
/// flash a spinner for a page it already has. An uncached page returns null;
/// when it lands, [mushafRevisionProvider] changes and this rebuilds.
///
/// Asking for a download is the *screen's* job (the reader on open and on every
/// page turn, the Mushaf tab for the thumbnails it is actually showing), so a
/// provider rebuild never kicks off network work of its own.
@riverpod
File? mushafPageFile(Ref ref, int page) {
  final store = ref.watch(mushafPageStoreProvider);
  ref.watch(mushafRevisionProvider);
  return store.hasPage(page) ? store.fileFor(page) : null;
}

/// How the reader turns pages, persisted on the device.
///
/// Device-local by design: never synced to the server, never asked about with a
/// dialog, restored on launch. It changes the paging direction only — the page
/// order, the zoom and the printed page itself are untouched.
@Riverpod(keepAlive: true)
class ReadingDirectionController extends _$ReadingDirectionController {
  /// Shared-preferences key holding `down` / `right` / `left`.
  static const String key = 'mushaf_reading_direction_v1';

  @override
  ReadingDirection build() => ReadingDirection.fromStorage(
    ref.watch(sharedPreferencesProvider).getString(key),
  );

  /// Persists [direction]; it takes effect the next time the reader opens.
  Future<void> set(ReadingDirection direction) async {
    state = direction;
    await ref
        .read(sharedPreferencesProvider)
        .setString(key, direction.storageKey);
  }
}
