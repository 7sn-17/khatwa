import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:khatwa/features/prayer/data/adhan_voices.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:path_provider/path_provider.dart';

/// Downloaded-once adhan voices.
///
/// Nothing is bundled in the APK. A voice is written to
/// `<support>/adhan_voices/<fileName>.part` first and renamed only when the
/// transfer is whole, so a killed download resumes from the byte it stopped at
/// with an HTTP `Range` on the next attempt. Mirrors are tried in the app's
/// free-mirror order (jsDelivr → Statically → GitHub raw). Weak internet never
/// blocks the prayer feature: a missing voice falls back to the system alarm
/// sound, and the next open retries the download.
class AdhanVoiceStore {
  AdhanVoiceStore({
    http.Client Function()? clientFactory,
    Future<Directory> Function()? directoryProvider,
    this.maxAttempts = 6,
    this.retryDelay = const Duration(milliseconds: 700),
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  final http.Client Function() _clientFactory;
  final Future<Directory> Function() _directoryProvider;
  final int maxAttempts;
  final Duration retryDelay;

  Future<Directory> _directory() async {
    final base = await _directoryProvider();
    final directory = Directory('${base.path}/adhan_voices');
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    return directory;
  }

  Future<File?> downloadedFile(String voiceId) async {
    final voice = voiceByIdOrNull(voiceId);
    if (voice == null) return null;
    if (voice.isCustom) {
      final path = voice.localPath;
      if (path == null) return null;
      try {
        final file = File(path);
        if (file.existsSync() && file.lengthSync() > 0) return file;
      } on Object {
        // A missing/corrupt custom file falls back to the system alarm.
      }
      return null;
    }
    if (!voice.isDownloadable) return null;
    try {
      final directory = await _directory();
      final file = File('${directory.path}/${voice.fileName}');
      if (file.existsSync() && file.lengthSync() > 0) return file;
    } on Object {
      // No storage: the fallback alarm remains.
    }
    return null;
  }

  /// Downloads [voiceId] (resuming a `.part`) and returns the finished file.
  ///
  /// A 206 continues the part; a 200 while a part exists means the server is
  /// sending the whole file, so the part is restarted. An incomplete transfer
  /// keeps the part for the next attempt (or the next open) and rotates through
  /// the mirror tiers. The transfer is the only authority on completeness.
  Future<File> download(
    String voiceId, {
    void Function(int received, int? total)? onProgress,
    VoiceDownloadControl? control,
  }) async {
    final voice = voiceById(voiceId);
    if (!voice.isDownloadable) {
      throw StateError('Voice $voiceId is not downloadable');
    }
    final directory = await _directory();
    final file = File('${directory.path}/${voice.fileName}');
    if (file.existsSync() && file.lengthSync() > 0) return file;
    final part = File('${file.path}.part');

    // A killed process can leave a whole part before the rename. Finish the
    // rename locally instead of asking the server for bytes past the end.
    final expected = voice.bytes;
    if (expected != null &&
        part.existsSync() &&
        part.lengthSync() == expected) {
      if (file.existsSync()) file.deleteSync();
      part.renameSync(file.path);
      return file;
    }

    Object? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final url = voice.mirrors[(attempt - 1) % voice.mirrors.length];
      final client = _clientFactory();
      try {
        var existing = part.existsSync() ? part.lengthSync() : 0;
        final request = http.Request('GET', Uri.parse(url));
        if (existing > 0) {
          request.headers['Range'] = 'bytes=$existing-';
        }
        final response = await client.send(request);
        if (response.statusCode == 416) {
          // The part is not a prefix of what the server has: start over.
          if (part.existsSync()) part.deleteSync();
          throw const _RetryDownload('range-not-satisfiable');
        }
        if (response.statusCode != 200 && response.statusCode != 206) {
          throw _RetryDownload('http-${response.statusCode}');
        }
        final append = response.statusCode == 206 && existing > 0;
        if (!append) existing = 0;
        final lengthHeader = response.headers['content-length'];
        final length = lengthHeader == null ? null : int.tryParse(lengthHeader);
        final total = length == null
            ? (voice.bytes ?? existing)
            : existing + length;
        final sink = part.openWrite(
          mode: append ? FileMode.append : FileMode.write,
        );
        var received = existing;
        try {
          await for (final chunk in response.stream) {
            if (control?.cancelled ?? false) {
              throw const _VoiceCancelled();
            }
            sink.add(chunk);
            received += chunk.length;
            onProgress?.call(received, total > 0 ? total : null);
          }
          await sink.flush();
        } on _VoiceCancelled {
          await sink.close();
          rethrow;
        } finally {
          try {
            await sink.close();
          } on Object {
            // Already closed by the cancellation path.
          }
        }
        // The transfer is the authority: every byte the response promised, or
        // the part stays for the next attempt. Never trust a catalogue size.
        if (length != null && received < existing + length) {
          throw const _RetryDownload('incomplete');
        }
        if (file.existsSync()) file.deleteSync();
        part.renameSync(file.path);
        return file;
      } on _VoiceCancelled {
        rethrow;
      } on Object catch (error) {
        lastError = error;
        if (attempt == maxAttempts) break;
        if (retryDelay > Duration.zero) {
          await Future<void>.delayed(
            Duration(milliseconds: retryDelay.inMilliseconds * attempt),
          );
        }
      } finally {
        client.close();
      }
    }
    if (lastError is Exception) throw lastError;
    if (lastError is Error) throw lastError;
    throw const _RetryDownload('exhausted');
  }

  Future<void> deletePartial(String voiceId) async {
    final voice = voiceByIdOrNull(voiceId);
    if (voice == null || voice.isCustom) return;
    try {
      final directory = await _directory();
      final part = File('${directory.path}/${voice.fileName}.part');
      if (part.existsSync()) part.deleteSync();
    } on Object {
      // Best effort.
    }
  }
}

class _RetryDownload implements Exception {
  const _RetryDownload(this.reason);
  final String reason;
  @override
  String toString() => 'Adhan voice download failed: $reason';
}

/// Lets the member pause or cancel one transfer; the part stays for pause and
/// is removed for cancel.
class VoiceDownloadControl {
  bool _cancelled = false;
  bool _paused = false;
  bool get cancelled => _cancelled;
  bool get paused => _paused;
  void pause() {
    _paused = true;
    _cancelled = true;
  }

  void cancel() {
    _cancelled = true;
  }
}

class _VoiceCancelled implements Exception {
  const _VoiceCancelled();
}

/// The one state a voice row shows: not started, downloading, stored, failed.
enum VoiceDownloadPhase { notStarted, downloading, paused, stored, failed }

class VoiceDownloadStatus {
  const VoiceDownloadStatus({
    this.phase = VoiceDownloadPhase.notStarted,
    this.received = 0,
    this.total,
  });

  final VoiceDownloadPhase phase;
  final int received;
  final int? total;

  bool get isStored => phase == VoiceDownloadPhase.stored;
  bool get isDownloading => phase == VoiceDownloadPhase.downloading;
  bool get isPaused => phase == VoiceDownloadPhase.paused;

  double? get fraction {
    final t = total;
    if (t == null || t <= 0) return null;
    return (received / t).clamp(0.0, 1.0);
  }
}

/// Drives the download-once state machine for the voice library.
///
/// `notStarted → downloading → stored` (and `failed`, retried on the next
/// prayer-screen open). A stored voice is never downloaded again. The first
/// prayer-screen open starts the whole library in the background, default
/// voice first; choosing an undownloaded voice starts that voice at once.
class AdhanVoiceDownloads extends ChangeNotifier {
  AdhanVoiceDownloads({AdhanVoiceStore? store, this.onStored})
    : store = store ?? AdhanVoiceStore();

  final AdhanVoiceStore store;
  final Future<void> Function(String voiceId)? onStored;
  final Map<String, VoiceDownloadStatus> _statuses =
      <String, VoiceDownloadStatus>{
        for (final v in adhanVoices) v.id: const VoiceDownloadStatus(),
      };
  final Map<String, Future<bool>> _active = <String, Future<bool>>{};
  final Map<String, VoiceDownloadControl> _controls =
      <String, VoiceDownloadControl>{};
  bool _loaded = false;

  bool get loaded => _loaded;

  VoiceDownloadStatus statusOf(String voiceId) =>
      _statuses[voiceId] ?? const VoiceDownloadStatus();

  bool isStored(String voiceId) => statusOf(voiceId).isStored;

  /// Reads what is already on disk, once. Existing files are `stored`; they
  /// are never downloaded again.
  Future<void> load() async {
    if (_loaded) return;
    for (final voice in adhanVoices) {
      final file = await store.downloadedFile(voice.id);
      if (file != null) {
        _statuses[voice.id] = const VoiceDownloadStatus(
          phase: VoiceDownloadPhase.stored,
        );
      }
    }
    _loaded = true;
    notifyListeners();
  }

  /// Downloads [voiceId] once. Concurrent calls share the same transfer; a
  /// stored voice returns immediately without touching the network.
  Future<bool> download(String voiceId) {
    final voice = voiceById(voiceId);
    final running = _active[voice.id];
    if (running != null) return running;
    if (isStored(voice.id)) return Future<bool>.syncValue(true);
    final control = VoiceDownloadControl();
    _controls[voice.id] = control;
    final future = _run(voice, control);
    _active[voice.id] = future;
    return future;
  }

  /// Pauses a running transfer, keeping its .part file for a later resume.
  void pause(String voiceId) {
    _controls[voiceId]?.pause();
  }

  /// Cancels a running transfer and removes its partial file.
  Future<void> cancel(String voiceId) async {
    _controls[voiceId]?.cancel();
    await store.deletePartial(voiceId);
    if (_statuses[voiceId]?.isDownloading ?? false) {
      _set(voiceId, const VoiceDownloadStatus());
    }
  }

  Future<bool> _run(AdhanVoice voice, VoiceDownloadControl control) async {
    try {
      final already = await store.downloadedFile(voice.id);
      if (already != null) {
        _set(
          voice.id,
          const VoiceDownloadStatus(phase: VoiceDownloadPhase.stored),
        );
        return true;
      }
      _set(
        voice.id,
        VoiceDownloadStatus(
          phase: VoiceDownloadPhase.downloading,
          total: voice.bytes,
        ),
      );
      final file = await store.download(
        voice.id,
        control: control,
        onProgress: (received, total) {
          _set(
            voice.id,
            VoiceDownloadStatus(
              phase: VoiceDownloadPhase.downloading,
              received: received,
              total: total ?? voice.bytes,
            ),
          );
        },
      );
      if (!file.existsSync()) throw StateError('voice file missing');
      _set(
        voice.id,
        const VoiceDownloadStatus(phase: VoiceDownloadPhase.stored),
      );
      try {
        await onStored?.call(voice.id);
      } on Object {
        // A failed reschedule is retried on the next open; the voice is stored.
      }
      return true;
    } on _VoiceCancelled {
      if (control.paused) {
        _set(
          voice.id,
          VoiceDownloadStatus(
            phase: VoiceDownloadPhase.paused,
            total: voice.bytes,
          ),
        );
      } else {
        _set(voice.id, const VoiceDownloadStatus());
      }
      return false;
    } on Object {
      if (control.cancelled) {
        _set(voice.id, const VoiceDownloadStatus());
        return false;
      }
      _set(
        voice.id,
        const VoiceDownloadStatus(phase: VoiceDownloadPhase.failed),
      );
      return false;
    } finally {
      _active.removeWhere((key, _) => key == voice.id);
      _controls.removeWhere((key, _) => key == voice.id);
    }
  }

  /// Downloads every missing voice in the background, one at a time, with the
  /// member's current voices first. Called when the prayer screen opens; a
  /// failed voice is retried on the next open and a stored one is skipped.
  Future<void> autoDownload({List<String> priority = const <String>[]}) async {
    await load();
    final seen = <String>{};
    final order = <AdhanVoice>[];
    for (final id in priority) {
      final voice = voiceById(id);
      if (seen.add(voice.id)) order.add(voice);
    }
    for (final voice in adhanVoices) {
      if (seen.add(voice.id)) order.add(voice);
    }
    for (final voice in order) {
      if (isStored(voice.id)) continue;
      if (_active.containsKey(voice.id)) continue;
      // A voice the member paused or cancelled is never restarted behind
      // their back in the same session.
      if (statusOf(voice.id).isPaused) continue;
      await download(voice.id);
    }
  }

  void _set(String voiceId, VoiceDownloadStatus status) {
    _statuses[voiceId] = status;
    notifyListeners();
  }
}
