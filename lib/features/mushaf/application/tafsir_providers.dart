import 'package:khatwa/features/mushaf/data/tafsir_source.dart';
import 'package:khatwa/features/mushaf/data/tafsir_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'tafsir_providers.g.dart';

/// The bundled tafsir books.
///
/// One store per process: the books ship inside the app, so there is nothing to
/// download, expire or retry, and the small LRU behind it is shared by the
/// reader's sheet and by About's sources list.
@Riverpod(keepAlive: true)
TafsirStore tafsirStore(Ref ref) => TafsirStore();

/// The registry of bundled tafsir books, read from the pack's manifest.
@Riverpod(keepAlive: true)
Future<TafsirManifest> tafsirManifest(Ref ref) =>
    ref.watch(tafsirStoreProvider).manifest();
