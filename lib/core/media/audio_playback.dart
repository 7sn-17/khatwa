import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:khatwa/core/media/media_notification_permission.dart';

/// Metadata shown in the Android Media3 media card (title, artist, album).
@immutable
class KhatwaMediaMetadata {
  const KhatwaMediaMetadata({
    required this.id,
    required this.title,
    required this.artist,
    this.album = 'خطوة',
    this.artworkUrl,
  });

  final String id;
  final String title;
  final String artist;
  final String album;

  /// The reciter's free portrait URL, when one exists; native falls back to a
  /// painted emerald/gold name card when it is null.
  final String? artworkUrl;
}

/// One state snapshot pushed by the native Media3 service.
@immutable
class KhatwaPlaybackSnapshot {
  const KhatwaPlaybackSnapshot({
    this.owner,
    this.playing = false,
    this.processing = 'idle',
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });

  final String? owner;
  final bool playing;

  /// `idle | buffering | ready | ended`.
  final String processing;
  final Duration position;
  final Duration duration;

  bool get ended => processing == 'ended';
  bool get idle => processing == 'idle';
}

/// Dart side of the native Android Media3 `MediaSessionService` + `ExoPlayer`
/// (`KhatwaPlayback.kt`). The native service owns the actual player and the
/// foreground media notification, so there is no second silent audio path:
/// if `load` fails the caller reports it and no sound plays.
class KhatwaPlayback {
  KhatwaPlayback();

  static const MethodChannel _commands = MethodChannel('khatwa/media');
  static const EventChannel _events = EventChannel('khatwa/media_events');

  final StreamController<KhatwaPlaybackSnapshot> _states =
      StreamController<KhatwaPlaybackSnapshot>.broadcast();
  final StreamController<String> _errors = StreamController<String>.broadcast();
  final StreamController<String> _mediaCommands =
      StreamController<String>.broadcast();
  bool _started = false;

  KhatwaPlaybackSnapshot _snapshot = const KhatwaPlaybackSnapshot();
  bool _endedEmitted = false;

  KhatwaPlaybackSnapshot get snapshot => _snapshot;
  String? get owner => _snapshot.owner;
  Stream<KhatwaPlaybackSnapshot> get states => _states.stream;
  Stream<String> get errors => _errors.stream;

  /// Surah-boundary commands from the system media card (`next` /
  /// `previous`). Ayah moves inside the current surah are handled natively
  /// with the timings passed at load, so they keep working even when the
  /// Flutter engine is gone; only crossing into another surah comes here.
  Stream<String> get commands => _mediaCommands.stream;

  /// Starts listening to the native service's state stream. Safe to call more
  /// than once; on a unit test with no platform channel it stays quiet.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      // Process-lifetime listener: the native service outlives screens.
      _events.receiveBroadcastStream().listen(
        _onEvent,
        onError: (Object _) {},
        cancelOnError: false,
      );
    } on Object {
      // No native side (tests / unsupported platform): methods fail soft.
    }
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    await start();
    try {
      return await _commands.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  void _onEvent(dynamic raw) {
    if (raw is! Map) return;
    final type = raw['type'];
    if (type == 'error') {
      final message = raw['message'];
      if (!_errors.isClosed) _errors.add('$message');
      return;
    }
    if (type == 'command') {
      final command = raw['command'];
      if (command is String && !_mediaCommands.isClosed) {
        _mediaCommands.add(command);
      }
      return;
    }
    if (type != 'state') return;
    final positionMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
    final durationMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
    final next = KhatwaPlaybackSnapshot(
      owner: raw['owner'] as String?,
      playing: raw['playing'] == true,
      processing: raw['processing'] as String? ?? 'idle',
      position: Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
      duration: Duration(milliseconds: durationMs < 0 ? 0 : durationMs),
    );
    final wasEnded = _endedEmitted;
    _snapshot = next;
    if (!_states.isClosed) _states.add(next);
    if (!next.ended) {
      _endedEmitted = false;
    } else if (!wasEnded) {
      _endedEmitted = true;
    }
  }

  Future<bool> load({
    required String uri,
    required KhatwaMediaMetadata metadata,
    required String owner,
    Duration start = Duration.zero,
    double volume = 1.0,
    bool autoPlay = true,
    String surahTitle = '',
    List<int> verseStartsMs = const <int>[],
    List<String> verseLabels = const <String>[],
  }) async {
    final ok = await _invoke<bool>('load', <String, Object>{
      'uri': uri,
      'startMs': start.inMilliseconds,
      'title': metadata.title,
      'artist': metadata.artist,
      'album': metadata.album,
      'mediaId': metadata.id,
      'artworkUrl': metadata.artworkUrl ?? '',
      'autoPlay': autoPlay,
      'volume': volume.clamp(0.0, 1.0),
      'owner': owner,
      'surahTitle': surahTitle,
      'verseStartsMs': verseStartsMs,
      'verseLabels': verseLabels,
    });
    return ok ?? false;
  }

  Future<void> play() async {
    await _invoke<bool>('play');
  }

  Future<void> pause() async {
    await _invoke<bool>('pause');
  }

  Future<void> stop({String? owner}) async {
    await _invoke<bool>('stop', <String, Object?>{'owner': owner});
    final current = _snapshot;
    if (owner != null && current.owner != null && current.owner != owner) {
      return;
    }
    const idle = KhatwaPlaybackSnapshot();
    _snapshot = idle;
    if (!_states.isClosed) _states.add(idle);
  }

  Future<void> seek(Duration position) async {
    await _invoke<bool>('seek', <String, Object>{
      'positionMs': position.inMilliseconds,
    });
  }

  Future<void> setVolume(double volume) async {
    await _invoke<bool>('setVolume', <String, Object>{
      'volume': volume.clamp(0.0, 1.0),
    });
  }

  Future<void> updateMetadata(KhatwaMediaMetadata metadata) async {
    await _invoke<bool>('updateMetadata', <String, Object>{
      'title': metadata.title,
      'artist': metadata.artist,
      'album': metadata.album,
      'artworkUrl': metadata.artworkUrl ?? '',
    });
  }

  /// Android 13+ notification permission is requested before the first sound;
  /// a refusal still leaves playback working through the media session.
  Future<void> ensureNotificationPermission() =>
      MediaNotificationPermission.ensure();
}

KhatwaPlayback? khatwaPlayback;

Future<KhatwaPlayback> initKhatwaPlayback() async {
  final playback = khatwaPlayback ??= KhatwaPlayback();
  await playback.start();
  return playback;
}

KhatwaPlayback get playback => khatwaPlayback ??= KhatwaPlayback();
