import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_download_service.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack_store.dart';
import 'package:khatwa/features/mushaf/data/qcf_text_index.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'qcf_providers.g.dart';

/// Everything the QCF reader needs: the bundled pack, the stored fonts, the
/// sweep, and the engine's font registry.
class QcfRuntime {
  /// Creates the runtime.
  const QcfRuntime({
    required this.data,
    required this.store,
    required this.downloader,
    required this.fonts,
    required this.service,
    required this.index,
  });

  /// The bundled layout pack.
  final QcfData data;

  /// The permanent store of page fonts.
  final QcfPackStore store;

  /// The silent download sweep.
  final QcfDownloader downloader;

  /// The engine's font registry.
  final QcfFontLoader fonts;

  /// Mirrors the sweep into the Android notification shade.
  final QcfServiceNotifier service;

  /// The whole Quran's plain text, assembled from the pack for search.
  final QcfTextIndex index;
}

/// Builds the runtime once per process, after the font manifest is read.
@Riverpod(keepAlive: true)
Future<QcfRuntime> qcfRuntime(Ref ref) async {
  final data = QcfData();
  final manifest = await data.fontManifest();
  final folder = await _qcfDirectory();
  final client = http.Client();
  final store = QcfPackStore(folder, expected: manifest, client: client);
  final downloader = QcfDownloader(store);
  final service = QcfServiceNotifier(
    downloader: downloader,
    host: const MethodChannelQcfServiceHost(),
  );
  final fonts = QcfFontLoader((page) async {
    final stored = await store.fontBytes(page);
    if (stored != null) return stored;
    final result = await downloader.fetchNow(page);
    if (!result.isSaved) return null;
    return await store.fontBytes(page);
  });
  ref
    ..onDispose(service.dispose)
    ..onDispose(downloader.dispose)
    ..onDispose(client.close);
  return QcfRuntime(
    data: data,
    store: store,
    downloader: downloader,
    fonts: fonts,
    service: service,
    index: QcfTextIndex(data),
  );
}

/// The ayahs whose text contains [query], from the bundled pack.
///
/// Keyed by the query itself, so typing and deleting re-uses what was already
/// found instead of re-scanning the whole Quran for every keystroke.
@riverpod
Future<List<QcfAyah>> qcfAyahSearch(Ref ref, String query) async {
  final runtime = await ref.watch(qcfRuntimeProvider.future);
  return await runtime.index.search(query);
}

/// The ayah at an explicit reference (`surah:ayah`), or null when there is
/// none.
///
/// This is what «البقرة ٢٥٥» resolves through: the printed index is the only
/// thing that knows which page an ayah falls on, so the tab can open the page
/// with that ayah already marked instead of guessing at it.
@riverpod
Future<QcfAyah?> qcfAyahAt(Ref ref, String location) async {
  final runtime = await ref.watch(qcfRuntimeProvider.future);
  return await runtime.index.byLocation(location);
}

/// Warms the ayah index so the first search is not the one that pays for it.
///
/// Called when the Mushaf tab opens: the pass over the 604 bundled pages runs
/// in the background, and by the time a member types, it has finished.
@Riverpod(keepAlive: true)
Future<void> qcfSearchWarmup(Ref ref) async {
  final runtime = await ref.watch(qcfRuntimeProvider.future);
  await runtime.index.ensure();
}

Future<Directory> _qcfDirectory() async {
  final support = await getApplicationSupportDirectory();
  final folder = Directory('${support.path}/${QcfPackStore.folderName}');
  if (!folder.existsSync()) folder.createSync(recursive: true);
  return folder;
}
