import 'dart:async';

import 'package:just_audio_background/just_audio_background.dart';
import 'package:just_audio/just_audio.dart';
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
/// A voice that is neither bundled nor downloaded falls back to the bundled
/// Makkah recording for the alarm path, so a missing download can never make
/// the adhan silent.
class RepoAdhanPlayer implements AdhanPlayer {
  RepoAdhanPlayer({AdhanVoiceStore? voices, AudioPlayer? player})
    : _voices = voices ?? AdhanVoiceStore(),
      _player = player ?? AudioPlayer();

  final AdhanVoiceStore _voices;
  final AudioPlayer _player;

  bool _playing = false;

  @override
  Future<void> playPreview(String voiceId, double volume) async {
    final voice = voiceById(voiceId);
    String? path;
    AudioSource? source;
    if (voice.isBundled) {
      source = AudioSource.asset(voice.bundledAsset!, tag: _tag(voice));
    } else {
      final file = await _voices.downloadedFile(voice.id);
      if (file != null) {
        path = file.path;
        source = AudioSource.file(path, tag: _tag(voice));
      } else if (voice.downloadUrl != null) {
        source = AudioSource.uri(
          Uri.parse(voice.downloadUrl!),
          tag: _tag(voice),
        );
      } else {
        source = AudioSource.asset(
          adhanVoices.first.bundledAsset!,
          tag: _tag(adhanVoices.first),
        );
      }
    }
    await _playSource(source, volume);
  }

  @override
  Future<void> playAdhan({
    required String voiceId,
    required double volume,
    bool vibrate = true,
  }) async {
    var voice = voiceById(voiceId);
    AudioSource? source;
    if (voice.isBundled) {
      source = AudioSource.asset(voice.bundledAsset!, tag: _tag(voice));
    } else {
      final file = await _voices.downloadedFile(voice.id);
      if (file != null) {
        source = AudioSource.file(file.path, tag: _tag(voice));
      } else {
        // The alarm path never streams and never goes silent: use the bundled
        // recording until the member downloads the chosen voice.
        voice = adhanVoices.first;
        source = AudioSource.asset(voice.bundledAsset!, tag: _tag(voice));
      }
    }
    await PrayerDevice.acquireWakeLock();
    if (vibrate) await PrayerDevice.startAdhanVibration();
    await _playSource(source, volume);
  }

  Future<void> _playSource(AudioSource source, double volume) async {
    try {
      await stop();
      await _player.setAudioSource(source);
      await _player.setVolume(volume.clamp(0.0, 1.0));
      _playing = true;
      // `play()` completes when playback ends; never await it here.
      unawaited(_player.play());
    } on Object {
      _playing = false;
    }
  }

  @override
  Future<void> stop() async {
    _playing = false;
    try {
      await _player.stop();
    } on Object {
      // Fail-soft.
    }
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
