import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:khatwa/core/theme/app_theme.dart';

/// The one Android media-session channel and playback handler. Created before
/// `runApp`; the id is also pre-created with default importance by the native
/// `MainActivity`, so the notification is never hidden in a low-importance
/// channel on Samsung One UI.
const String khatwaPlaybackChannelId = 'khatwa_playback_v2';

/// The app's one [AudioHandler] instance. `null` only in unit tests that never
/// call [initKhatwaAudioService].
KhatwaAudioHandler? khatwaAudioHandler;

/// Initialises the media session, foreground service and notification before
/// the first frame. Direct `audio_service` (instead of the single-player
/// `just_audio_background` proxy) lets the recitation and the adhan share one
/// AudioPlayer without either one being refused a background handler.
Future<KhatwaAudioHandler> initKhatwaAudioService() async {
  final existing = khatwaAudioHandler;
  if (existing != null) return existing;
  final handler = await AudioService.init(
    builder: KhatwaAudioHandler.new,
    config: AudioServiceConfig(
      androidNotificationChannelId: khatwaPlaybackChannelId,
      androidNotificationChannelName: 'تشغيل الصوت — خطوة',
      androidNotificationChannelDescription: 'التحكم في تلاوة القرآن والأذان',
      notificationColor: KhatwaColors.emerald,
      androidNotificationIcon: 'drawable/ic_notification',
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
      androidNotificationClickStartsActivity: true,
      androidResumeOnClick: true,
      fastForwardInterval: const Duration(seconds: 10),
      rewindInterval: const Duration(seconds: 10),
    ),
  );
  khatwaAudioHandler = handler;
  return handler;
}

/// The shared player and its media session.
///
/// One player means one real foreground media service: loading a new source
/// replaces the previous one, sets the MediaItem first (so the notification
/// always has a title), and every state change is mirrored into
/// [playbackState]. The notification's play/pause/stop buttons call this
/// handler, which drives the same player the screens use.
class KhatwaAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  KhatwaAudioHandler() {
    _events = player.playbackEventStream.listen(
      (_) => _broadcastState(),
      onError: (Object _) {},
    );
    _states = player.playerStateStream.listen((_) => _broadcastState());
    _broadcastState();
  }

  /// The one player for recitation, adhan previews and the full adhan.
  final AudioPlayer player = AudioPlayer();

  StreamSubscription<PlaybackEvent>? _events;
  StreamSubscription<PlayerState>? _states;
  String? _owner;

  /// Which feature last loaded the shared player (`recitation`, `adhan`...),
  /// so a controller never reacts to the other feature's playback events.
  String? get owner => _owner;

  /// Loads [source] and announces [item] to the system notification before any
  /// audio starts.
  Future<Duration?> load(
    AudioSource source,
    MediaItem item, {
    required String owner,
    Duration? initialPosition,
  }) async {
    _owner = owner;
    mediaItem.add(item);
    try {
      await player.stop();
    } on Object {
      // A fresh player has nothing to stop.
    }
    final duration = await player.setAudioSource(
      source,
      initialPosition: initialPosition,
    );
    _broadcastState();
    return duration;
  }

  /// Updates the notification metadata (the ayah line) without reloading.
  void updateMediaItem(MediaItem item) {
    mediaItem.add(item);
  }

  /// Stops and clears the media session; the notification disappears cleanly.
  Future<void> clear({bool clearMediaItem = true}) async {
    _owner = null;
    try {
      await player.stop();
    } on Object {
      // Fail-soft.
    }
    if (clearMediaItem) mediaItem.add(null);
    final current = playbackState.hasValue
        ? playbackState.value!
        : PlaybackState();
    playbackState.add(
      current.copyWith(
        controls: const <MediaControl>[],
        processingState: AudioProcessingState.idle,
        playing: false,
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
      ),
    );
  }

  @override
  Future<void> play() async {
    unawaited(player.play());
    _broadcastState();
  }

  @override
  Future<void> pause() async {
    await player.pause();
    _broadcastState();
  }

  @override
  Future<void> stop() => clear();

  @override
  Future<void> seek(Duration position) async {
    await player.seek(position);
    _broadcastState();
  }

  @override
  Future<void> setSpeed(double speed) async {
    await player.setSpeed(speed);
    _broadcastState();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Swiping the app away must take the notification and the sound with it.
    await clear();
  }

  void _broadcastState() {
    final processing = switch (player.processingState) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };
    playbackState.add(
      playbackState.value.copyWith(
        controls: <MediaControl>[
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.stop,
        ],
        systemActions: const <MediaAction>{
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const <int>[0, 1],
        processingState: processing,
        playing: player.playing && processing != AudioProcessingState.completed,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: 0,
      ),
    );
  }
}
