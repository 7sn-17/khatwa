import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/prayer/data/adhan_voices.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:path_provider/path_provider.dart';

/// Downloaded-once adhan voices.
///
/// A voice is written to `<support>/adhan_voices/<id>.<ext>.part` first and
/// renamed only when the transfer is whole, so a killed download resumes from
/// the byte it stopped at with an HTTP `Range` on the next attempt. Weak
/// internet never blocks the prayer feature: the bundled voices always work and
/// a missing download simply falls back to them.
class AdhanVoiceStore {
  AdhanVoiceStore({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;

  Future<Directory> _directory() async {
    final base = await getApplicationSupportDirectory();
    final directory = Directory('${base.path}/adhan_voices');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  String _extension(AdhanVoice voice) {
    final path = voice.downloadUrl ?? '';
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot >= 0 ? name.substring(dot) : '.mp3';
  }

  Future<File?> downloadedFile(String voiceId) async {
    final voice = voiceById(voiceId);
    if (!voice.isDownloadable) return null;
    try {
      final directory = await _directory();
      final file = File('${directory.path}/${voice.id}${_extension(voice)}');
      if (await file.exists() && await file.length() > 0) return file;
    } on Object {
      // No storage: the bundled voices remain.
    }
    return null;
  }

  /// Downloads [voiceId] (resuming a `.part`) and returns the finished file.
  ///
  /// A 206 continues the part; a 200 while a part exists means the server is
  /// sending the whole file, so the part is restarted. An incomplete transfer
  /// keeps the part for the next attempt and is retried up to three times.
  Future<File> download(
    String voiceId, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final voice = voiceById(voiceId);
    final url = voice.downloadUrl;
    if (url == null) {
      throw StateError('Voice $voiceId is not downloadable');
    }
    final directory = await _directory();
    final file = File('${directory.path}/${voice.id}${_extension(voice)}');
    if (await file.exists() && await file.length() > 0) return file;
    final part = File('${file.path}.part');

    for (var attempt = 1; attempt <= 3; attempt++) {
      final client = _clientFactory();
      try {
        var existing = await part.exists() ? await part.length() : 0;
        final request = http.Request('GET', Uri.parse(url));
        if (existing > 0) {
          request.headers['Range'] = 'bytes=$existing-';
        }
        final response = await client.send(request);
        if (response.statusCode == 416) {
          // The part is not a prefix of what the server has: start over.
          if (await part.exists()) await part.delete();
          existing = 0;
          throw const _RetryDownload('range-not-satisfiable');
        }
        if (response.statusCode != 200 && response.statusCode != 206) {
          throw _RetryDownload('http-${response.statusCode}');
        }
        final append = response.statusCode == 206 && existing > 0;
        if (!append) existing = 0;
        final lengthHeader = response.headers['content-length'];
        final length = lengthHeader == null
            ? voice.bytes
            : int.tryParse(lengthHeader);
        final total = length == null ? voice.bytes : existing + length;
        final sink = part.openWrite(
          mode: append ? FileMode.append : FileMode.write,
        );
        var received = existing;
        try {
          await for (final chunk in response.stream) {
            sink.add(chunk);
            received += chunk.length;
            onProgress?.call(received, total);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        // The transfer is the authority: every byte the response promised, or
        // the part stays for the next attempt. Never trust a catalogue size.
        if (length != null && received < existing + length) {
          throw const _RetryDownload('incomplete');
        }
        if (await file.exists()) await file.delete();
        await part.rename(file.path);
        return file;
      } on Object {
        if (attempt == 3) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 700 * attempt));
      } finally {
        client.close();
      }
    }
    throw const _RetryDownload('exhausted');
  }
}

class _RetryDownload implements Exception {
  const _RetryDownload(this.reason);
  final String reason;
  @override
  String toString() => 'Adhan voice download failed: $reason';
}
