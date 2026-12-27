import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:khatwa/core/media/audio_playback.dart';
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
@immutable
class RecitationCursor {
  const RecitationCursor({required this.location, this.word});

  final String location;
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
  const RecitationState({
    this.reciter,
    this.location,
    this.chapter,
    this.status = RecitationStatus.idle,
    this.position = Duration.zero,
    this.ayahStart = Duration.zero,
    this.ayahEnd = Duration.zero,
    this.audioOnly = false,
  });

  final Reciter? reciter;
  final String? location;
  final int? chapter;
  final RecitationStatus status;
  final Duration position;
  final Duration ayahStart;
  final Duration ayahEnd;

  /// Whole-surah playback with no timing document (Midad source).
  final bool audioOnly;

  bool get active => status != RecitationStatus.idle;
  bool get playing => status == RecitationStatus.playing;
  bool get preparing => status == RecitationStatus.preparing;
  bool get failed => status == RecitationStatus.failed;

  double get ayahProgress {
    final total = ayahEnd - ayahStart;
    if (total <= Duration.zero) return 0;
    return ((position - ayahStart).inMilliseconds / total.inMilliseconds).clamp(
      0.0,
      1.0,
    );
  }

  RecitationState copyWith({
    Reciter? reciter,
    String? location,
    int? chapter,
    RecitationStatus? status,
    Duration? position,
    Duration? ayahStart,
    Duration? ayahEnd,
    bool? audioOnly,
  }) => RecitationState(
    reciter: reciter ?? this.reciter,
    location: location ?? this.location,
    chapter: chapter ?? this.chapter,
    status: status ?? this.status,
    position: position ?? this.position,
    ayahStart: ayahStart ?? this.ayahStart,
    ayahEnd: ayahEnd ?? this.ayahEnd,
    audioOnly: audioOnly ?? this.audioOnly,
  );
}

/// The one recitation player of the app, driven by the native Media3
/// `MediaSessionService` (`KhatwaPlayback`). The native service owns the
/// ExoPlayer and the foreground media notification, so the audio the member
/// hears and the controls in the shade/lock screen are always the same player.
@Riverpod(keepAlive: true)
class RecitationController extends _$RecitationController {
  KhatwaPlayback get _playback => playback;
  StreamSubscription<KhatwaPlaybackSnapshot>? _stateSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<String>? _commandSub;
  RecitationTimings? _timings;
  int? _loadedChapter;
  bool _advancing = false;
  bool _playWanted = true;
  bool _ownerSeen = false;
  int _navigation = 0;
  Duration? _pendingSeek;
  Reciter _reciter = reciterById(null);
  String Function(int surah)? _nameOf;

  /// The word being recited, for the page's own highlight.
  final ValueNotifier<RecitationCursor?> cursor =
      ValueNotifier<RecitationCursor?>(null);

  @override
  RecitationState build() {
    final pb = _playback;
    _stateSub = pb.states.listen(_onSnapshot);
    // Previous/next on the shade/lock-screen media card move one whole
    // **surah**: the whole surah is one audio item, so the system's own
    // next/previous would restart at verse one. The native card forwards the
    // custom commands here.
    _commandSub = pb.commands.listen((command) {
      if (!state.active) return;
      if (command == 'next') {
        unawaited(skipSurah(1));
      } else if (command == 'previous') {
        unawaited(skipSurah(-1));
      }
    });
    _errorSub = pb.errors.listen((_) {
      if (pb.owner == 'recitation' &&
          state.active &&
          !state.failed &&
          state.status != RecitationStatus.preparing) {
        state = state.copyWith(status: RecitationStatus.failed);
      }
    });
    ref.onDispose(() {
      unawaited(_stateSub?.cancel());
      unawaited(_errorSub?.cancel());
      unawaited(_commandSub?.cancel());
      if (_playback.owner == 'recitation') {
        unawaited(_playback.stop(owner: 'recitation'));
      }
      cursor.dispose();
    });
    return const RecitationState();
  }

  /// Opens [location] and starts reciting it.
  Future<void> start({
    required String location,
    String Function(int surah)? nameOf,
    Reciter? reciter,
  }) async {
    await _playback.ensureNotificationPermission();
    if (nameOf != null) _nameOf = nameOf;
    final chosen = reciter ?? _reciter;
    _reciter = chosen;
    _playWanted = true;
    _ownerSeen = false;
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
      _playWanted = false;
      await _playback.pause();
    } else if (state.status == RecitationStatus.paused) {
      _playWanted = true;
      await _playback.play();
    }
  }

  /// Moves one whole surah forward ([delta] 1) or back (-1), preserving
  /// whether the recitation is playing or paused. Used by the notification's
  /// previous/next buttons and the end-of-surah auto-advance. At the ends of
  /// the mushaf it stays put. The target is committed before the network
  /// read, and a generation token discards any older in-flight move, so rapid
  /// taps cannot resolve out of order or reverse direction.
  Future<void> skipSurah(int delta) async {
    final chapter = state.chapter;
    if (chapter == null) return;
    final target = _reciter.chapterRelative(chapter, delta);
    if (target == null) return;
    await _openChapter(target, atEnd: false, autoPlay: _playWanted);
  }

  Future<void> _openChapter(
    int target, {
    required bool atEnd,
    required bool autoPlay,
  }) async {
    final ayah = atEnd ? kMushafSurahs[target - 1].ayahCount : 1;
    final location = '$target:$ayah';
    _pendingSeek = null;
    state = state.copyWith(
      chapter: target,
      location: location,
      status: RecitationStatus.preparing,
    );
    await _open(
      chapter: target,
      location: location,
      autoPlay: autoPlay,
      atEnd: atEnd,
    );
  }

  /// Moves one ayah forward ([delta] 1) or back (-1), crossing into the next
  /// or previous surah at the edge. A tap always moves exactly one ayah, even
  /// when tapped twice quickly: the target is updated before the seek awaits.
  Future<void> skipVerse(int delta) async {
    if (delta == 0) return;
    final timings = _timings;
    final location = state.location;
    if (timings == null || timings.verses.isEmpty || location == null) return;
    final index = timings.indexOf(location);
    if (index < 0) return;
    final targetIndex = index + delta;
    if (targetIndex >= 0 && targetIndex < timings.verses.length) {
      await _seekTo(timings.verses[targetIndex]);
      return;
    }
    final chapter = state.chapter;
    if (chapter == null) return;
    final target = chapter + delta;
    if (target < 1 || target > kMushafSurahs.length) return;
    await _openChapter(target, atEnd: delta < 0, autoPlay: _playWanted);
  }

  /// Switches reciter without losing where the member is.
  Future<void> setReciter(Reciter reciter) async {
    final location = state.location;
    _reciter = reciter;
    if (location == null) {
      state = state.copyWith(reciter: reciter);
      return;
    }
    _loadedChapter = null;
    state = state.copyWith(
      reciter: reciter,
      status: RecitationStatus.preparing,
    );
    await _open(
      chapter: int.parse(location.split(':').first),
      location: location,
      autoPlay: _playWanted,
    );
  }

  /// Closes the player and takes the bar/notification away.
  Future<void> stop() async {
    _timings = null;
    _loadedChapter = null;
    _advancing = false;
    _playWanted = true;
    _ownerSeen = false;
    cursor.value = null;
    if (_playback.owner == 'recitation' || _playback.owner == null) {
      await _playback.stop(owner: 'recitation');
    }
    state = RecitationState(reciter: _reciter);
  }

  Future<void> _seekTo(VerseTiming? verse) async {
    if (verse == null) return;
    final token = ++_navigation;
    _pendingSeek = verse.start;
    final chapter = state.chapter ?? int.parse(verse.location.split(':').first);
    // Commit the new location before awaiting the platform, so a second quick
    // tap advances from this ayah instead of repeating the same target.
    state = state.copyWith(
      location: verse.location,
      ayahStart: verse.start,
      ayahEnd: verse.end,
      position: verse.start,
    );
    cursor.value = RecitationCursor(location: verse.location);
    await _playback.seek(verse.start);
    if (!ref.mounted || token != _navigation) return;
    await _playback.updateMetadata(_mediaMetadata(chapter, verse.location));
  }

  Future<void> _open({
    required int chapter,
    required String location,
    bool autoPlay = true,
    bool atEnd = false,
  }) async {
    final token = ++_navigation;
    _timings = null;
    _advancing = false;
    try {
      RecitationTimings timings;
      try {
        timings = await ref
            .read(recitationStoreProvider)
            .timings(reciter: _reciter.id, chapter: chapter);
      } on RecitationUnavailable {
        // A downloaded Midad surah can still play offline: it has no timing
        // document, so the stored audio file alone is enough for whole-surah
        // playback.
        if (!ref.mounted || token != _navigation) return;
        final stored = _reciter.audioOnly
            ? await ref
                  .read(recitationAudioStoreProvider)
                  .file(reciter: _reciter.id, chapter: chapter)
            : null;
        if (stored == null) rethrow;
        timings = RecitationTimings(
          audioUrl: stored.path,
          duration: Duration.zero,
          verses: const <VerseTiming>[],
        );
      }
      if (!ref.mounted || token != _navigation) return;
      final audioOnly = timings.verses.isEmpty;
      final verse = audioOnly
          ? null
          : (atEnd
                ? timings.verses.last
                : timings.verse(location) ?? timings.verses.first);
      final start = verse?.start ?? Duration.zero;
      final needsLoad = _loadedChapter != chapter;
      if (needsLoad) {
        final stored = await ref
            .read(recitationAudioStoreProvider)
            .file(reciter: _reciter.id, chapter: chapter);
        if (!ref.mounted || token != _navigation) return;
        final uri = stored?.path ?? timings.audioUrl;
        final ok = await _playback.load(
          uri: uri,
          metadata: _mediaMetadata(chapter, verse?.location),
          owner: 'recitation',
          start: start,
          autoPlay: autoPlay,
        );
        if (!ref.mounted || token != _navigation) return;
        if (!ok) throw StateError('media_load_failed');
        _loadedChapter = chapter;
      } else {
        await _playback.seek(start);
        if (!ref.mounted || token != _navigation) return;
        await _playback.updateMetadata(
          _mediaMetadata(chapter, verse?.location),
        );
        if (!ref.mounted || token != _navigation) return;
        if (!autoPlay) await _playback.pause();
        if (!ref.mounted || token != _navigation) return;
      }
      _timings = timings;
      _pendingSeek = null;
      _playWanted = autoPlay;
      if (!ref.mounted || token != _navigation) return;
      if (audioOnly) {
        state = state.copyWith(
          chapter: chapter,
          status: autoPlay ? RecitationStatus.playing : RecitationStatus.paused,
          position: Duration.zero,
          ayahStart: Duration.zero,
          ayahEnd: Duration.zero,
          audioOnly: true,
        );
        cursor.value = null;
      } else {
        state = state.copyWith(
          location: verse!.location,
          chapter: chapter,
          status: autoPlay ? RecitationStatus.playing : RecitationStatus.paused,
          position: verse.start,
          ayahStart: verse.start,
          ayahEnd: verse.end,
          audioOnly: false,
        );
        cursor.value = RecitationCursor(location: verse.location);
      }
    } on RecitationUnavailable {
      if (!ref.mounted || token != _navigation) return;
      state = state.copyWith(status: RecitationStatus.failed);
    } on Object {
      if (!ref.mounted || token != _navigation) return;
      state = state.copyWith(status: RecitationStatus.failed);
    }
  }

  void _onSnapshot(KhatwaPlaybackSnapshot snapshot) {
    if (snapshot.owner == 'recitation') _ownerSeen = true;
    if (snapshot.owner == null && snapshot.idle && state.active) {
      // The first native service boot emits an owner-less idle state before
      // the load that follows. Treating that as a stop made the newly opened
      // recitation card flash and vanish until the member tapped again; only a
      // genuine stop after this session's owner was observed closes the UI.
      if (!_ownerSeen) return;
      _ownerSeen = false;
      _timings = null;
      _loadedChapter = null;
      _advancing = false;
      cursor.value = null;
      state = RecitationState(reciter: _reciter);
      return;
    }
    if (snapshot.owner != 'recitation') return;
    final current = state;
    if (!current.active ||
        current.status == RecitationStatus.preparing ||
        current.status == RecitationStatus.failed) {
      return;
    }
    if (snapshot.idle) return;
    final pending = _pendingSeek;
    if (pending != null) {
      final diff = (snapshot.position - pending).abs();
      if (diff > const Duration(seconds: 2)) {
        // A tick from before the seek landed; do not pull the highlight or
        // progress back into the verse that was just left.
        return;
      }
      _pendingSeek = null;
    }
    _updatePosition(snapshot.position);
    if (snapshot.ended) {
      if (!_advancing) unawaited(_advanceChapter());
      return;
    }
    final playing = snapshot.playing;
    _playWanted = playing;
    final next = playing ? RecitationStatus.playing : RecitationStatus.paused;
    if (next != state.status) state = state.copyWith(status: next);
  }

  void _updatePosition(Duration position) {
    final timings = _timings;
    final current = state;
    if (timings == null) return;
    if (timings.verses.isEmpty) {
      if (current.position != position) {
        state = current.copyWith(position: position);
      }
      return;
    }
    final verse = timings.verseAt(position);
    if (verse == null) return;
    final word = _reciter.wordTimings ? verse.wordAt(position) : null;
    final value = RecitationCursor(location: verse.location, word: word);
    if (cursor.value != value) cursor.value = value;
    if (verse.location != current.location && current.chapter != null) {
      unawaited(
        _playback.updateMetadata(
          _mediaMetadata(current.chapter!, verse.location),
        ),
      );
    }
    state = current.copyWith(
      position: position,
      location: verse.location == current.location ? null : verse.location,
      ayahStart: verse.start,
      ayahEnd: verse.end,
    );
  }

  /// The surah ended: carry on into the next one, or stop at the last.
  Future<void> _advanceChapter() async {
    if (_advancing) return;
    _advancing = true;
    try {
      final chapter = state.chapter;
      if (chapter == null) return;
      final next = _reciter.chapterRelative(chapter, 1);
      if (next == null) {
        await stop();
        return;
      }
      state = state.copyWith(
        chapter: next,
        location: '$next:1',
        status: RecitationStatus.preparing,
        audioOnly: _reciter.audioOnly,
      );
      await _open(chapter: next, location: '$next:1', autoPlay: _playWanted);
    } finally {
      _advancing = false;
    }
  }

  KhatwaMediaMetadata _mediaMetadata(int chapter, String? location) {
    final ayah = location?.split(':').last;
    final title = ayah == null
        ? _title(chapter)
        : '${_title(chapter)} · آية ${_arabicDigits(ayah)}';
    return KhatwaMediaMetadata(
      id: '${_reciter.id}:$chapter',
      title: title,
      artist: _reciter.label,
      artworkUrl: _reciter.photoUrl,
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
