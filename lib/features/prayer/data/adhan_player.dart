import 'dart:async';
import 'dart:io';

import 'package:khatwa/core/media/audio_playback.dart';
import 'package:khatwa/features/prayer/data/adhan_voices.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/voice_store.dart';

/// Real adhan playback through the app's native Media3 service
/// (`KhatwaPlayback`).
///
/// The same media session/foreground notification serves recitation and
/// adhan; no recording is bundled, and until a voice is stored the alarm uses
/// Android's own default alarm ringtone (never silence).
///
/// The one live player, so a notification action can stop the audio even when
/// no screen is mounted.
RepoAdhanPlayer? activeAdhanPlayer;

Future<void> stopActiveAdhanPlayback() async {
  try {
    await activeAdhanPlayer?.stop();
  } on Object {
    // Fail-soft.
  }
}

class RepoAdhanPlayer implements AdhanPlayer {
  RepoAdhanPlayer({AdhanVoiceStore? voices})
    : _voices = voices ?? AdhanVoiceStore() {
    activeAdhanPlayer = this;
    _stateSub = playback.states.listen(_onState);
  }

  final AdhanVoiceStore _voices;
  KhatwaPlayback get _playback => playback;
  StreamSubscription<KhatwaPlaybackSnapshot>? _stateSub;
  final StreamController<bool> _previewPlaying =
      StreamController<bool>.broadcast();
  bool _nativePlaying = false;
  bool _playing = false;
  bool _fallback = false;
  final StreamController<String> _warnings =
      StreamController<String>.broadcast();

  void _onState(KhatwaPlaybackSnapshot snapshot) {
    final next = snapshot.owner == 'adhan' && snapshot.playing;
    if (next == _nativePlaying) return;
    _nativePlaying = next;
    if (!_previewPlaying.isClosed) _previewPlaying.add(next);
  }

  @override
  Stream<bool> get previewPlaying => _previewPlaying.stream;

  @override
  Stream<String> get warnings => _warnings.stream;

  @override
  Future<void> playPreview(String voiceId, double volume) async {
    await _playback.ensureNotificationPermission();
    final voice = voiceByIdOrNull(voiceId);
    if (voice == null) return;
    final file = await _voices.downloadedFile(voice.id);
    if (file == null) {
      if (voice.isCustom) {
        _warn('تعذّر تشغيل الصوت المخصص — الملف غير موجود.');
      }
      return;
    }
    final ok = await _loadSource(
      file.path,
      _tag(voice),
      volume,
      waitForEnd: true,
    );
    if (ok && _playback.snapshot.processing == 'ended') {
      await stopPlayerOnly();
    }
    if (!ok) {
      _warn(
        voice.isCustom
            ? 'تعذّر تشغيل الصوت المخصص — الملف تالف أو غير مدعوم.'
            : 'تعذّر تشغيل صوت الأذان — تحقق من الملف.',
      );
    }
  }

  @override
  Future<void> playPreviewFile(String path, double volume) async {
    await _playback.ensureNotificationPermission();
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() <= 0) {
      _warn('تعذّر تشغيل التسجيل — الملف غير موجود.');
      return;
    }
    const tag = KhatwaMediaMetadata(
      id: 'prayer-adhan-preview',
      title: 'معاينة صوت الأذان',
      artist: 'خطوة',
      album: 'خطوة',
    );
    final ok = await _loadSource(path, tag, volume, waitForEnd: true);
    if (ok && _playback.snapshot.processing == 'ended') {
      await stopPlayerOnly();
    }
    if (!ok) _warn('تعذّر تشغيل التسجيل — الملف تالف أو غير مدعوم.');
  }

  @override
  Future<void> playAdhan({
    required String voiceId,
    required double volume,
    bool vibrate = true,
  }) async {
    await _playback.ensureNotificationPermission();
    final voice = voiceByIdOrNull(voiceId);
    final file = voice == null ? null : await _voices.downloadedFile(voice.id);
    await PrayerDevice.acquireWakeLock();
    if (vibrate) await PrayerDevice.startAdhanVibration();
    if (voice == null || file == null) {
      await stopPlayerOnly();
      _fallback = true;
      _playing = true;
      await PrayerDevice.playFallbackAlarm();
      if (voice?.isCustom ?? true) {
        _warn('ملف الصوت المخصص غير موجود — استُخدم صوت النظام.');
      }
      return;
    }
    _fallback = false;
    final ok = await _loadSource(file.path, _tag(voice), volume);
    if (!ok) {
      await stopPlayerOnly();
      _fallback = true;
      _playing = true;
      await PrayerDevice.playFallbackAlarm();
      _warn(
        voice.isCustom
            ? 'تعذّر تشغيل الصوت المخصص — استُخدم صوت النظام.'
            : 'تعذّر تشغيل صوت الأذان — استُخدم صوت النظام.',
      );
    }
  }

  Future<bool> _loadSource(
    String uri,
    KhatwaMediaMetadata item,
    double volume, {
    bool waitForEnd = false,
  }) async {
    StreamSubscription<KhatwaPlaybackSnapshot>? sub;
    Completer<void>? finished;
    try {
      await PrayerDevice.stopFallbackAlarm();
      _fallback = false;
      if (waitForEnd) {
        finished = Completer<void>();
        var seenPlaying = false;
        sub = _playback.states.listen((s) {
          if (s.owner != 'adhan') return;
          if (s.playing) seenPlaying = true;
          if (s.ended ||
              (seenPlaying && !s.playing && s.processing == 'ready')) {
            if (!finished!.isCompleted) finished.complete();
          }
        });
      }
      final ok = await _playback.load(
        uri: uri,
        metadata: item,
        owner: 'adhan',
        volume: volume,
        autoPlay: true,
      );
      if (!ok) {
        await sub?.cancel();
        return false;
      }
      _playing = true;
      if (waitForEnd) {
        await finished!.future.timeout(
          const Duration(hours: 1),
          onTimeout: () {},
        );
        await sub?.cancel();
        _playing = false;
      }
      return true;
    } on Object {
      await sub?.cancel();
      _playing = false;
      return false;
    }
  }

  void _warn(String message) {
    if (!_warnings.isClosed) _warnings.add(message);
  }

  Future<void> stopPlayerOnly() async {
    _playing = false;
    try {
      final owner = _playback.owner;
      if (owner == 'adhan' || owner == null) {
        await _playback.stop(owner: 'adhan');
      }
    } on Object {
      // Fail-soft.
    }
  }

  @override
  Future<void> stop() async {
    await stopPlayerOnly();
    try {
      if (_fallback) await PrayerDevice.stopFallbackAlarm();
    } on Object {
      // Fail-soft.
    }
    _fallback = false;
    await PrayerDevice.stopAdhanVibration();
    await PrayerDevice.releaseWakeLock();
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _stateSub?.cancel();
    await _previewPlaying.close();
    if (identical(activeAdhanPlayer, this)) activeAdhanPlayer = null;
    await _warnings.close();
  }

  bool get isPlaying => _playing;

  KhatwaMediaMetadata _tag(AdhanVoice voice) => KhatwaMediaMetadata(
    id: 'prayer-adhan-${voice.id}',
    title: voice.arabicName,
    artist: 'أذان · خطوة',
    album: 'خطوة',
  );
}
