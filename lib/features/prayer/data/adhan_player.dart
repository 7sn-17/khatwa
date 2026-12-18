import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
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
class RepoAdhanPlayer implements AdhanPlayer {
  RepoAdhanPlayer({AdhanVoiceStore? voices, AudioPlayer? player})
    : _voices = voices ?? AdhanVoiceStore(),
      _player = player ?? AudioPlayer();

  final AdhanVoiceStore _voices;
  final AudioPlayer _player;

  bool _playing = false;
  bool _fallback = false;

  @override
  Future<void> playPreview(String voiceId, double volume) async {
    final voice = voiceById(voiceId);
    final file = await _voices.downloadedFile(voice.id);
    // Preview never streams an undownloaded voice and never falls back to the
    // system ringtone: the voice screen starts its download instead.
    if (file == null) return;
    await _playSource(AudioSource.file(file.path, tag: _tag(voice)), volume);
  }

  @override
  Future<void> playAdhan({
    required String voiceId,
    required double volume,
    bool vibrate = true,
  }) async {
    final voice = voiceById(voiceId);
    final file = await _voices.downloadedFile(voice.id);
    await PrayerDevice.acquireWakeLock();
    if (vibrate) await PrayerDevice.startAdhanVibration();
    if (file == null) {
      await stopPlayerOnly();
      _fallback = true;
      _playing = true;
      await PrayerDevice.playFallbackAlarm();
      return;
    }
    _fallback = false;
    await _playSource(AudioSource.file(file.path, tag: _tag(voice)), volume);
  }

  Future<void> _playSource(AudioSource source, double volume) async {
    try {
      await stopPlayerOnly();
      await PrayerDevice.stopFallbackAlarm();
      _fallback = false;
      await _player.setAudioSource(source);
      await _player.setVolume(volume.clamp(0.0, 1.0));
      _playing = true;
      // `play()` completes when playback ends; never await it here.
      unawaited(_player.play());
    } on Object {
      _playing = false;
    }
  }

  Future<void> stopPlayerOnly() async {
    _playing = false;
    try {
      await _player.stop();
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
      await _player.dispose();
    } on Object {
      // Fail-soft.
    }
  }

  bool get isPlaying => _playing;

  MediaItem _tag(AdhanVoice voice) => MediaItem(
    id: 'prayer-adhan-${voice.id}',
    title: voice.arabicName,
    artist: 'خطوة',
  );
}
