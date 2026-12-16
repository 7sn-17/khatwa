import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/data/recitation_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';
import 'package:path_provider/path_provider.dart';

/// A reciter's audio, kept on the phone.
///
/// The audio is **never rehosted** and never was — it has always streamed from
/// the recitation service. This store is the member's own copy for the one case
/// streaming cannot serve: listening with no connection at all (owner,
/// 2026-12-16c). One folder per reciter, one file per surah, written to a
/// `.part` name and renamed only when it is whole — so a download the system
/// kills leaves nothing that looks finished.
class RecitationAudioStore {
  /// Creates a store over [client] (which tests can replace).
  RecitationAudioStore({http.Client? client, this.root})
    : _client = client ?? http.Client();

  /// Where the audio is kept. Null until the app's support directory is asked
  /// for; a test passes its own.
  final Directory? root;

  /// How long one file may take before it is a failure.
  static const Duration requestTimeout = Duration(minutes: 5);

  final http.Client _client;
  Directory? _resolvedRoot;
  final Map<int, List<ChapterAudio>> _catalogs = <int, List<ChapterAudio>>{};

  /// The reciter's whole catalog — one small request, then remembered for the
  /// life of the process.
  Future<List<ChapterAudio>> catalog(int reciter) async {
    final cached = _catalogs[reciter];
    if (cached != null) return cached;
    final http.Response response;
    try {
      response = await _client
          .get(RecitationSource.catalogUri(reciter: reciter))
          .timeout(const Duration(seconds: 30));
    } on Object {
      throw const RecitationUnavailable('offline');
    }
    if (response.statusCode != 200) {
      throw RecitationUnavailable('http-${response.statusCode}');
    }
    final chapters = ChapterAudio.catalogFromJson(
      jsonDecode(response.body) as Map<String, Object?>,
    );
    if (chapters == null) throw const RecitationUnavailable('no-audio');
    _catalogs[reciter] = chapters;
    return chapters;
  }

  /// The catalog when it is already in memory, else null — for a row that must
  /// paint now and fill its size in a moment later.
  List<ChapterAudio>? cachedCatalog(int reciter) => _catalogs[reciter];

  /// The stored file of one surah, or null when it is not on the phone.
  Future<File?> file({required int reciter, required int chapter}) async {
    final directory = await _directory(reciter);
    if (directory == null) return null;
    final file = File('${directory.path}/$chapter.mp3');
    return file.existsSync() ? file : null;
  }

  /// Whether one surah is already stored whole.
  Future<bool> has({required int reciter, required int chapter}) async =>
      await file(reciter: reciter, chapter: chapter) != null;

  /// How many surahs of [reciter] are on the phone.
  Future<int> chaptersOn(int reciter) async {
    final directory = await _directory(reciter);
    if (directory == null) return 0;
    try {
      return directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.mp3'))
          .length;
    } on Object {
      return 0;
    }
  }

  /// How many bytes of [reciter] are on the phone.
  Future<int> bytesOn(int reciter) async {
    final directory = await _directory(reciter);
    if (directory == null) return 0;
    var total = 0;
    try {
      for (final entry in directory.listSync()) {
        if (entry is File && entry.path.endsWith('.mp3')) {
          total += entry.lengthSync();
        }
      }
    } on Object {
      return total;
    }
    return total;
  }

  /// Fetches one surah into the store, reporting [onProgress] as it lands.
  ///
  /// A file that is already there is left alone: the download resumes by
  /// skipping what it has, which is also what makes a cancelled download cheap
  /// to restart.
  Future<void> download({
    required int reciter,
    required ChapterAudio chapter,
    void Function(int received, int total)? onProgress,
  }) async {
    final directory = await _directory(reciter);
    if (directory == null) throw const RecitationUnavailable('no-storage');
    final target = File('${directory.path}/${chapter.chapter}.mp3');
    if (target.existsSync() && target.lengthSync() > 0) {
      onProgress?.call(chapter.bytes, chapter.bytes);
      return;
    }
    final part = File('${target.path}.part');
    final request = http.Request('GET', Uri.parse(chapter.url));
    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(requestTimeout);
    } on Object {
      throw const RecitationUnavailable('offline');
    }
    if (response.statusCode != 200) {
      throw RecitationUnavailable('http-${response.statusCode}');
    }
    final sink = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, response.contentLength ?? chapter.bytes);
      }
      await sink.flush();
    } on Object {
      await sink.close();
      if (part.existsSync()) part.deleteSync();
      throw const RecitationUnavailable('offline');
    }
    await sink.close();
    await part.rename(target.path);
  }

  /// Removes everything stored for [reciter].
  Future<void> delete(int reciter) async {
    final directory = await _directory(reciter);
    if (directory == null) return;
    try {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    } on Object {
      // A folder we cannot remove is not a failure the member must meet; the
      // screen re-reads the real state afterwards.
    }
  }

  Future<Directory?> _directory(int reciter) async {
    final base = root ?? _resolvedRoot;
    final resolved = base ?? await _resolveRoot();
    if (resolved == null) return null;
    final directory = Directory('${resolved.path}/$reciter');
    try {
      if (!directory.existsSync()) directory.createSync(recursive: true);
    } on Object {
      return null;
    }
    return directory;
  }

  Future<Directory?> _resolveRoot() async {
    try {
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}/recitation_audio');
      if (!directory.existsSync()) directory.createSync(recursive: true);
      return _resolvedRoot = directory;
    } on Object {
      return null;
    }
  }
}
