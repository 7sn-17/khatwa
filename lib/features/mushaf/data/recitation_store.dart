import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/data/midad_source.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';
import 'package:path_provider/path_provider.dart';

/// The recitation cannot be played right now.
///
/// One typed failure with a machine-readable [reason]; the sheet turns it into
/// **one clean sentence** and never leaks a status code, a host or a tier.
class RecitationUnavailable implements Exception {
  /// Creates a failure with its own [reason].
  const RecitationUnavailable(this.reason);

  /// What went wrong, for the caller to map to a sentence.
  final String reason;

  @override
  String toString() => 'RecitationUnavailable($reason)';
}

/// Reads one surah's recitation document, and keeps it on the phone.
///
/// What is cached is the **timings**, a few tens of kilobytes per surah — never
/// the audio, which is streamed from the recitation service and rehosted
/// nowhere. A cached surah therefore plays and highlights with no connection at
/// all once it has been listened to once; the first listen needs one small
/// request.
class RecitationStore {
  /// Creates a store over [client] (which tests can replace).
  RecitationStore({http.Client? client, this.cacheDir, this.memorySize = 4})
    : _client = client ?? http.Client();

  /// Where the documents are kept between launches.
  ///
  /// Null until the app's support directory is asked for; a test passes
  /// its own.
  final Directory? cacheDir;

  /// How many surahs are kept parsed in memory.
  final int memorySize;

  /// How long one request may take before it is a failure.
  static const Duration requestTimeout = Duration(seconds: 20);

  final http.Client _client;
  Directory? _resolvedCacheDir;
  final LinkedHashMap<String, RecitationTimings> _memory =
      LinkedHashMap<String, RecitationTimings>();
  final Map<String, Future<RecitationTimings>> _loading =
      <String, Future<RecitationTimings>>{};

  /// The timings of [chapter] as [reciter] recited it.
  Future<RecitationTimings> timings({
    required int reciter,
    required int chapter,
  }) {
    final key = '$reciter/$chapter';
    final cached = _memory.remove(key);
    if (cached != null) {
      _memory[key] = cached;
      return Future<RecitationTimings>.syncValue(cached);
    }
    final inFlight = _loading[key];
    if (inFlight != null) return inFlight;
    final future = _load(reciter: reciter, chapter: chapter, key: key);
    _loading[key] = future;
    return future.whenComplete(() => _loading.remove(key));
  }

  /// A surah's timings when they are already on the phone, else null — for a
  /// caller that must not wait.
  RecitationTimings? cached({required int reciter, required int chapter}) =>
      _memory['$reciter/$chapter'];

  Future<RecitationTimings> _load({
    required int reciter,
    required int chapter,
    required String key,
  }) async {
    final info = reciterById(reciter);
    if (info.source == ReciterSource.midad) {
      final Map<int, String> urls;
      try {
        urls = await MidadSource.resolveUrls(
          info.sourceReciterId,
          client: _client,
        );
      } on Object {
        throw const RecitationUnavailable('offline');
      }
      final url = urls[chapter];
      if (url == null || url.isEmpty) {
        throw const RecitationUnavailable('no-audio');
      }
      final timings = RecitationTimings(
        audioUrl: url,
        duration: Duration.zero,
        verses: const <VerseTiming>[],
      );
      if (_memory.length >= memorySize) _memory.remove(_memory.keys.first);
      _memory[key] = timings;
      return timings;
    }
    final fromDisk = await _readCache(key);
    final raw =
        fromDisk ?? await _fetch(reciter: reciter, chapter: chapter, key: key);
    final decoded = jsonDecode(raw) as Map<String, Object?>;
    final timings = info.source == ReciterSource.mp3quran
        ? RecitationTimings.fromMp3QuranJson(
            decoded,
            audioUrl: info.audioUrlFor(chapter),
          )
        : RecitationTimings.fromJson(decoded);
    if (timings == null) {
      throw const RecitationUnavailable('no-audio');
    }
    if (_memory.length >= memorySize) _memory.remove(_memory.keys.first);
    _memory[key] = timings;
    return timings;
  }

  /// One document's file name on disk (`7-1.json` for reciter 7, surah 1).
  ///
  /// A flat name on purpose: the key carries a slash, and a path that names a
  /// folder which does not exist is a cache that silently never writes.
  static String _fileName(String key) => '${key.replaceAll('/', '-')}.json';

  Future<String?> _readCache(String key) async {
    final directory = await _directory();
    if (directory == null) return null;
    try {
      final file = File('${directory.path}/${_fileName(key)}');
      if (!file.existsSync()) return null;
      return await file.readAsString();
    } on Object {
      // A cache that cannot be read is a cache miss, never a failure.
      return null;
    }
  }

  Future<String> _fetch({
    required int reciter,
    required int chapter,
    required String key,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .get(RecitationSource.timingsUri(reciter: reciter, chapter: chapter))
          .timeout(requestTimeout);
    } on Object {
      throw const RecitationUnavailable('offline');
    }
    if (response.statusCode != 200) {
      throw RecitationUnavailable('http-${response.statusCode}');
    }
    final body = response.body;
    // Written **before** the document is handed back: a member who loses the
    // connection a second after the first listen still has that surah.
    await _writeCache(key, body);
    return body;
  }

  Future<void> _writeCache(String key, String body) async {
    final directory = await _directory();
    if (directory == null) return;
    try {
      await File('${directory.path}/${_fileName(key)}').writeAsString(body);
    } on Object {
      // Caching is an optimisation; failing to cache is not failing to play.
    }
  }

  Future<Directory?> _directory() async {
    final cached = cacheDir ?? _resolvedCacheDir;
    if (cached != null) return cached;
    try {
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}/recitation');
      if (!directory.existsSync()) directory.createSync(recursive: true);
      return _resolvedCacheDir = directory;
    } on Object {
      return null;
    }
  }
}
