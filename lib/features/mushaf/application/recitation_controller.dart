import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:just_audio/just_audio.dart';
import 'package:khatwa/core/media/audio_playback.dart';
import 'package:khatwa/core/media/media_notification_permission.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/recitation_audio_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/data/recitation_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'recitation_controller.g.dart';

/// The recitation documents, read and cached on this device.
@Riverpod(keepAlive: true)
RecitationStore recitationStore(Ref ref) => RecitationStore();

/// The member's own copies of reciters' audio, for listening with no
/// connection at all.
@Riverpod(keepAlive: true)
RecitationAudioStore recitationAudioStore(Ref ref) => RecitationAudioStore();

/// What the player is doing.
enum RecitationStatus {
  /// Nothing is open; no bar is shown.
  idle,

  /// The surah's document is being read, or its audio is being fetched.
  preparing,

  /// A reciter is reciting.
  playing,

  /// A reciter is reciting, held.
  paused,

  /// It could not be opened — said in one clean sentence, never a code.
  failed,
}

/// The word (or ayah) being recited right now, for the page to mark.
///
/// Deliberately a **separate value from the player's state**: it changes with
/// every word — several times a second — while only the page's highlight needs
/// to know, so nothing else in the reader rebuilds for it.
@immutable
class RecitationCursor {
  /// Creates a cursor.
  const RecitationCursor({required this.location, this.word});

  /// The ayah being recited.
  final String location;

  /// The word's index inside that ayah, or null when the whole ayah is marked
  /// (a reciter the source carries no word timings for).
  final int? word;

  @override
  bool operator ==(Object other) =>
      other is RecitationCursor &&
      other.location == location &&
      other.word == word;

  @override
  int get hashCode => Object.hash(location, word);
}

/// Everything the player's own bar needs, and nothing about position ticks.
@immutable
class RecitationState {
  /// Creates a state.
  const RecitationState({
    this.reciter,
    this.location,
    this.chapter,
    this.status = RecitationStatus.idle,
    this.position = Duration.zero,
    this.ayahStart = Duration.zero,
    this.ayahEnd = Duration.zero,
  });

  /// The reciter being listened to.
  final Reciter? reciter;

  /// The ayah being recited.
  final String? location;

  /// The surah being recited (1..114).
  final int? chapter;

  /// What the player is doing.
  final RecitationStatus status;

  /// Where playback is, inside the surah's audio.
  final Duration position;

  /// Where the current ayah begins.
  final Duration ayahStart;

  /// Where it ends.
  final Duration ayahEnd;

  /// Whether a recitation is open (so the reader shows its bar).
  bool get active => status != RecitationStatus.idle;

  /// Whether it is reciting.
  bool get playing => status == RecitationStatus.playing;

  /// Whether it is being opened.
  bool get preparing => status == RecitationStatus.preparing;

  /// Whether it failed to open.
  bool get failed => status == RecitationStatus.failed;

  /// How far through the current ayah playback is (0..1).
  double get ayahProgress {
    final total = ayahEnd - ayahStart;
    if (total <= Duration.zero) return 0;
    return ((position - ayahStart).inMilliseconds / total.inMilliseconds).clamp(
      0.0,
      1.0,
    );
  }

  /// The same state with the named fields replaced.
  RecitationState copyWith({
    Reciter? reciter,
    String? location,
    int? chapter,
    RecitationStatus? status,
    Duration? position,
    Duration? ayahStart,
    Duration? ayahEnd,
  }) => RecitationState(
    reciter: reciter ?? this.reciter,
    location: location ?? this.location,
    chapter: chapter ?? this.chapter,
    status: status ?? this.status,
    position: position ?? this.position,
    ayahStart: ayahStart ?? this.ayahStart,
    ayahEnd: ayahEnd ?? this.ayahEnd,
  );
}

/// The one recitation player of the app.
///
/// It plays a surah as **one continuous file**, seeked to the ayah the member
/// asked for. That is what makes the highlight exact — the timings and the
/// audio are the same recording — and what makes ayah after ayah flow without a
/// gap. Background playback, the media notification and the lock-screen
/// controls come from `just_audio_background`; nothing here manages a service.
@Riverpod(keepAlive: true)
class RecitationController extends _$RecitationController {
  AudioPlayer? _fallbackPlayer;
  AudioPlayer get _player =>
      khatwaAudioHandler?.player ?? (_fallbackPlayer ??= AudioPlayer());
  KhatwaAudioHandler? get _handler => khatwaAudioHandler;
  StreamSubscription<Duration>? _positions;
  StreamSubscription<ProcessingState>? _processing;
  StreamSubscription<PlayerState>? _playerState;
  RecitationTimings? _timings;
  int? _loadedChapter;
  Reciter _reciter = reciterById(null);
  String Function(int surah)? _nameOf;

  /// The word being recited, for the page's own highlight.
  ///
  /// A `ValueNotifier` on purpose: a page listens to it directly, so five word
  /// changes a second redraw one wash and never the reader around it.
  final ValueNotifier<RecitationCursor?> cursor =
      ValueNotifier<RecitationCursor?>(null);

  @override
  RecitationState build() {
    final player = _player;
    _positions = player.positionStream.listen(_onPosition);
    _processing = player.processingStateStream.listen(_onProcessing);
    _playerState = player.playerStateStream.listen(_onPlayerState);
    ref.onDispose(() {
      unawaited(_positions?.cancel());
      unawaited(_processing?.cancel());
      unawaited(_playerState?.cancel());
      unawaited(_fallbackPlayer?.dispose());
      // The shared media player belongs to the handler for the process
      // lifetime; only stop it when this feature still owns it.
      if (_handler?.owner == 'recitation') unawaited(_handler?.clear());
      cursor.dispose();
    });
    return const RecitationState();
  }

  /// Opens [location] and starts reciting it.
  ///
  /// [nameOf] lets the reader hand over the surah names it already holds, so
  /// the media notification reads «سورة البقرة» rather than a number. It is
  /// kept for the rest of the session, which is what the next surah needs when
  /// the recitation carries on past the end of this one.
  Future<void> start({
    required String location,
    String Function(int surah)? nameOf,
    Reciter? reciter,
  }) async {
    await MediaNotificationPermission.ensure();
    if (nameOf != null) _nameOf = nameOf;
    final chosen = reciter ?? _reciter;
    _reciter = chosen;
    final chapter = int.parse(location.split(':').first);
    state = RecitationState(
      reciter: chosen,
      location: location,
      chapter: chapter,
      status: RecitationStatus.preparing,
    );
    await _open(chapter: chapter, location: location);
  }

  /// Plays, or holds, what is open.
  Future<void> toggle() async {
    if (state.status == RecitationStatus.playing) {
      await _player.pause();
    } else if (state.status == RecitationStatus.paused) {
      unawaited(_player.play());
    }
  }

  /// Moves one ayah forward ([delta] 1) or back (-1).
  ///
  /// Going back from well into an ayah restarts that ayah first, the way every
  /// player behaves, so a mis-tap never skips something unread.
  Future<void> skipVerse(int delta) async {
    final timings = _timings;
    final location = state.location;
    if (timings == null || location == null) return;
    if (delta < 0 &&
        state.position - state.ayahStart > const Duration(seconds: 3)) {
      await _seekTo(timings.verse(location));
      return;
    }
    final index = timings.indexOf(location);
    final target = timings.at(index + delta);
    if (target == null) return;
    await _seekTo(target);
  }

  /// Switches reciter without losing where the member is.
  Future<void> setReciter(Reciter reciter) async {
    final location = state.location;
    _reciter = reciter;
    if (location == null) {
      state = state.copyWith(reciter: reciter);
      return;
    }
    // A different reciter is a different recording: the file on the player is
    // simply not the one to seek in.
    _loadedChapter = null;
    state = state.copyWith(
      reciter: reciter,
      status: RecitationStatus.preparing,
    );
    await _open(
      chapter: int.parse(location.split(':').first),
      location: location,
    );
  }

  /// Closes the player and takes the bar away.
  Future<void> stop() async {
    _timings = null;
    _loadedChapter = null;
    cursor.value = null;
    final handler = _handler;
    if (handler != null) {
      if (handler.owner == 'recitation') await handler.clear();
    } else {
      await _player.stop();
    }
    state = RecitationState(reciter: _reciter);
  }

  Future<void> _seekTo(VerseTiming? verse) async {
    if (verse == null) return;
    await _player.seek(verse.start);
    state = state.copyWith(
      location: verse.location,
      ayahStart: verse.start,
      ayahEnd: verse.end,
      position: verse.start,
    );
    cursor.value = RecitationCursor(location: verse.location);
  }

  Future<void> _open({required int chapter, required String location}) async {
    // Nothing to mark while the next recording is being opened: a stale set of
    // timings against a new file would highlight the wrong ayah for a moment.
    _timings = null;
    try {
      final timings = await ref
          .read(recitationStoreProvider)
          .timings(reciter: _reciter.id, chapter: chapter);
      final verse = timings.verse(location) ?? timings.verses.first;
      final needsLoad = _loadedChapter != chapter;
      if (needsLoad) {
        // A reciter the member downloaded plays from the phone, not from the
        // network: that is what makes a download worth its bytes.
        final stored = await ref
            .read(recitationAudioStoreProvider)
            .file(reciter: _reciter.id, chapter: chapter);
        final source = stored == null
            ? AudioSource.uri(Uri.parse(timings.audioUrl))
            : AudioSource.file(stored.path);
        final item = _mediaItem(chapter, verse.location);
        final handler = _handler;
        if (handler != null) {
          await handler.load(
            source,
            item,
            owner: 'recitation',
            initialPosition: verse.start,
          );
        } else {
          await _player.setAudioSource(source, initialPosition: verse.start);
        }
        _loadedChapter = chapter;
      } else {
        await _player.seek(verse.start);
        _handler?.updateMediaItem(_mediaItem(chapter, verse.location));
      }
      _timings = timings;
      unawaited(_player.play());
      if (!ref.mounted) return;
      state = state.copyWith(
        location: verse.location,
        chapter: chapter,
        status: RecitationStatus.playing,
        position: verse.start,
        ayahStart: verse.start,
        ayahEnd: verse.end,
      );
      cursor.value = RecitationCursor(location: verse.location);
    } on RecitationUnavailable {
      if (!ref.mounted) return;
      state = state.copyWith(status: RecitationStatus.failed);
    } on Object {
      // A media-service/load failure must say so cleanly instead of leaving
      // the bar stuck on «جارٍ الفتح».
      if (!ref.mounted) return;
      state = state.copyWith(status: RecitationStatus.failed);
    }
  }

  void _onPosition(Duration position) {
    final timings = _timings;
    final current = state;
    if (timings == null) return;
    if (_handler != null && _handler!.owner != 'recitation') return;
    if (current.status == RecitationStatus.idle ||
        current.status == RecitationStatus.preparing ||
        current.status == RecitationStatus.failed) {
      return;
    }
    final verse = timings.verseAt(position);
    if (verse == null) return;
    final word = _reciter.wordTimings ? verse.wordAt(position) : null;
    final value = RecitationCursor(location: verse.location, word: word);
    if (cursor.value != value) cursor.value = value;
    if (verse.location != current.location && current.chapter != null) {
      _handler?.updateMediaItem(_mediaItem(current.chapter!, verse.location));
    }
    state = current.copyWith(
      position: position,
      // The ayah only changes once every few seconds; the reader watches that
      // alone, so a moving highlight never rebuilds a page.
      location: verse.location == current.location ? null : verse.location,
      ayahStart: verse.start,
      ayahEnd: verse.end,
    );
  }

  void _onProcessing(ProcessingState processing) {
    if (processing == ProcessingState.completed) unawaited(_advanceChapter());
  }

  void _onPlayerState(PlayerState playerState) {
    if (_handler != null && _handler!.owner != 'recitation') return;
    final current = state;
    if (!current.active ||
        current.status == RecitationStatus.preparing ||
        current.status == RecitationStatus.failed) {
      return;
    }
    final playing =
        playerState.playing &&
        playerState.processingState != ProcessingState.completed;
    final next = playing ? RecitationStatus.playing : RecitationStatus.paused;
    if (next != current.status) state = current.copyWith(status: next);
  }

  /// The surah ended: carry on into the next one, or stop at the last.
  Future<void> _advanceChapter() async {
    final chapter = state.chapter;
    if (chapter == null) return;
    if (chapter >= kMushafSurahs.length) {
      await stop();
      return;
    }
    final next = chapter + 1;
    state = state.copyWith(
      chapter: next,
      location: '$next:1',
      status: RecitationStatus.preparing,
    );
    await _open(chapter: next, location: '$next:1');
  }

  MediaItem _mediaItem(int chapter, String location) {
    final ayah = location.split(':').last;
    return MediaItem(
      id: '${_reciter.id}:$chapter',
      title: '${_title(chapter)} · آية ${_arabicDigits(ayah)}',
      artist: _reciter.label,
      album: 'خطوة',
      extras: <String, dynamic>{'location': location},
    );
  }

  static String _arabicDigits(String value) => value.replaceAllMapped(
    RegExp('[0-9]'),
    (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)],
  );

  String _title(int chapter) {
    final name = _nameOf?.call(chapter);
    return name == null || name.isEmpty ? 'سورة $chapter' : 'سورة $name';
  }
}
