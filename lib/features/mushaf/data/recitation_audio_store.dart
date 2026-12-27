import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/data/midad_source.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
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
      final chapters = <ChapterAudio>[];
      for (final chapter in info.chapters) {
        final url = urls[chapter];
        if (url == null || url.isEmpty) continue;
        chapters.add(
          ChapterAudio(
            chapter: chapter,
            url: url,
            bytes: 0,
            duration: Duration.zero,
          ),
        );
      }
      if (chapters.isEmpty) throw const RecitationUnavailable('no-audio');
      _catalogs[reciter] = chapters;
      return chapters;
    }
    if (info.source == ReciterSource.mp3quran) {
      final chapters = <ChapterAudio>[
        for (final chapter in info.chapters)
          ChapterAudio(
            chapter: chapter,
            url: info.audioUrlFor(chapter),
            bytes: 0,
            duration: Duration.zero,
          ),
      ];
      _catalogs[reciter] = chapters;
      return chapters;
    }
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

  /// Fetches one surah into the store, resuming a `.part` where it stopped.
  ///
  /// A kill or a lost connection leaves what landed in `<n>.mp3.part`, and
  /// the next run asks the source for the rest with an HTTP `Range` — the
  /// audio host answers `206` for these files (measured on
  /// `download.quranicaudio.com`, BunnyCDN). A source that ignores the range
  /// answers `200` with the whole file, which is then written from the start
  /// rather than appended to a part it does not match.
  ///
  /// What "whole" means is decided by **the transfer itself**: every byte the
  /// response promised must have arrived, or the part stays for the next
  /// attempt. It deliberately does *not* compare the length with the size the
  /// source's catalogue reports. Those figures are stale, in both directions
  /// (Al-Fātiḥa: 839,808 catalogued against 793,327 served; Āl ʿImrān served
  /// *larger* than its own entry), so trusting them refused every surah — which
  /// is why «تحميل القراء» downloaded nothing at all until 2026-12-17.
  Future<void> download({
    required int reciter,
    required ChapterAudio chapter,
    void Function(int received, int total)? onProgress,
  }) async {
    final directory = await _directory(reciter);
    if (directory == null) throw const RecitationUnavailable('no-storage');
    final target = File('${directory.path}/${chapter.chapter}.mp3');
    if (target.existsSync() && target.lengthSync() > 0) {
      final size = target.lengthSync();
      onProgress?.call(size, size);
      return;
    }
    final part = File('${target.path}.part');
    var offset = part.existsSync() ? part.lengthSync() : 0;

    var response = await _send(chapter.url, offset);
    // A part already as long as the file the source really has cannot be
    // continued — `Range: bytes=N-` is answered `416`. That surah starts over.
    if (response.statusCode == 416) {
      await response.stream.drain<void>();
      if (part.existsSync()) part.deleteSync();
      offset = 0;
      response = await _send(chapter.url, 0);
    }
    if (response.statusCode != 200 && response.statusCode != 206) {
      throw RecitationUnavailable('http-${response.statusCode}');
    }
    // A `200` to a ranged request means the whole file is on its way.
    final resumed = offset > 0 && response.statusCode == 206;
    if (!resumed) offset = 0;
    final contentLength = response.contentLength;
    // `0` means "the source did not say": the caller then shows the surah it is
    // on rather than inventing a percentage.
    final total = contentLength == null ? 0 : offset + contentLength;

    final sink = part.openWrite(
      mode: resumed ? FileMode.append : FileMode.write,
    );
    var received = offset;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
    } on Object {
      // What landed stays in the part: that is exactly what the next attempt
      // resumes from.
      await sink.close();
      throw const RecitationUnavailable('offline');
    }
    await sink.close();

    if (received <= 0 ||
        (contentLength != null && received != offset + contentLength)) {
      throw const RecitationUnavailable('incomplete');
    }
    await part.rename(target.path);
  }

  /// One plain or ranged GET, under the transport's own timeout.
  Future<http.StreamedResponse> _send(String url, int offset) async {
    try {
      final request = http.Request('GET', Uri.parse(url));
      if (offset > 0) request.headers['Range'] = 'bytes=$offset-';
      return await _client.send(request).timeout(requestTimeout);
    } on Object {
      throw const RecitationUnavailable('offline');
    }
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
