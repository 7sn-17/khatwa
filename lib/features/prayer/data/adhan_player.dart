import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:just_audio/just_audio.dart';
import 'package:khatwa/core/media/audio_playback.dart';
import 'package:khatwa/features/prayer/data/adhan_voices.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/voice_store.dart';

/// Real adhan playback through `just_audio`.
///
/// `just_audio_background` is already armed at app start for the recitation, so
/// the same media service keeps an adhan playing with the screen off. The adhan
/// requests a partial wake lock while it runs, and vibrates only when the
/// member's «الاهتزاز» switch is on.
///
/// No recording is bundled in the APK. A voice that has not been downloaded yet
/// never makes the alarm silent: the alarm path plays Android's own default
/// alarm ringtone until the real adhan voice has landed on the device.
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
  RepoAdhanPlayer({AdhanVoiceStore? voices, AudioPlayer? player})
    : _voices = voices ?? AdhanVoiceStore(),
      _injectedPlayer = player {
    activeAdhanPlayer = this;
  }

  final AdhanVoiceStore _voices;
  final AudioPlayer? _injectedPlayer;
  AudioPlayer? _fallbackPlayer;
  AudioPlayer get _player =>
      _injectedPlayer ??
      khatwaAudioHandler?.player ??
      (_fallbackPlayer ??= AudioPlayer());

  bool _playing = false;
  bool _fallback = false;
  final StreamController<String> _warnings =
      StreamController<String>.broadcast();

  @override
  Stream<bool> get previewPlaying =>
      _player.playerStateStream.map((state) => state.playing).distinct();

  @override
  Stream<String> get warnings => _warnings.stream;

  @override
  Future<void> playPreview(String voiceId, double volume) async {
    await PrayerDevice.ensureNotificationPermission();
    final voice = voiceByIdOrNull(voiceId);
    if (voice == null) return;
    final file = await _voices.downloadedFile(voice.id);
    // Preview never streams an undownloaded voice and never falls back to the
    // system ringtone: the voice screen starts its download instead.
    if (file == null) {
      if (voice.isCustom) {
        _warn('تعذّر تشغيل الصوت المخصص — الملف غير موجود.');
      }
      return;
    }
    final ok = await _playSource(
      AudioSource.file(file.path),
      _tag(voice),
      volume,
      waitForEnd: true,
    );
    if (ok && _player.processingState == ProcessingState.completed) {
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
    await PrayerDevice.ensureNotificationPermission();
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() <= 0) {
      _warn('تعذّر تشغيل التسجيل — الملف غير موجود.');
      return;
    }
    const tag = MediaItem(
      id: 'prayer-adhan-preview',
      title: 'معاينة صوت الأذان',
      artist: 'خطوة',
      album: 'خطوة',
    );
    final ok = await _playSource(
      AudioSource.file(path),
      tag,
      volume,
      waitForEnd: true,
    );
    if (ok && _player.processingState == ProcessingState.completed) {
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
    await PrayerDevice.ensureNotificationPermission();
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
    final ok = await _playSource(
      AudioSource.file(file.path),
      _tag(voice),
      volume,
    );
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

  Future<bool> _playSource(
    AudioSource source,
    MediaItem item,
    double volume, {
    bool waitForEnd = false,
  }) async {
    try {
      await PrayerDevice.stopFallbackAlarm();
      _fallback = false;
      final handler = khatwaAudioHandler;
      if (handler != null) {
        await handler.load(source, item, owner: 'adhan');
      } else {
        await _player.setAudioSource(source);
      }
      await _player.setVolume(volume.clamp(0.0, 1.0));
      _playing = true;
      if (waitForEnd) {
        // The preview row mirrors the real player: this completes when the
        // clip ends, is paused from the notification, or is stopped.
        await _player.play();
        _playing = false;
      } else {
        // A scheduled adhan must never block its caller.
        unawaited(_player.play());
      }
      return true;
    } on Object {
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
      final handler = khatwaAudioHandler;
      if (handler != null) {
        if (handler.owner == 'adhan' || handler.owner == null) {
          await handler.clear();
        } else {
          await handler.player.stop();
        }
      } else {
        await _player.stop();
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
    try {
      await _fallbackPlayer?.dispose();
    } on Object {
      // Fail-soft.
    }
    if (identical(activeAdhanPlayer, this)) activeAdhanPlayer = null;
    await _warnings.close();
  }

  bool get isPlaying => _playing;

  MediaItem _tag(AdhanVoice voice) => MediaItem(
    id: 'prayer-adhan-${voice.id}',
    title: voice.arabicName,
    artist: 'أذان · خطوة',
    album: 'خطوة',
  );
}
