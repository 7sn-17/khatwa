import 'package:flutter/foundation.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'recitation_downloads.g.dart';

/// Where one reciter's download stands.
enum ReciterDownloadStatus {
  /// Nothing stored, nothing running.
  idle,

  /// The catalog is being read, or the first file is on its way.
  preparing,

  /// Files are landing.
  running,

  /// Held by the member; [RecitationDownloads.start] carries on.
  paused,

  /// Every surah is on the phone.
  done,

  /// It stopped on a failure; starting again picks up where it stopped.
  failed,
}

/// One reciter's downloaded audio: what is here, what it takes, where it is.
@immutable
class ReciterDownload {
  /// Creates a download's state.
  const ReciterDownload({
    required this.reciter,
    this.status = ReciterDownloadStatus.idle,
    this.chapters = 0,
    this.bytes = 0,
    this.totalBytes,
    this.chaptersTotal = 0,
    this.chapterFraction = 0,
  });

  /// The reciter this is about.
  final Reciter reciter;

  /// Where the download stands.
  final ReciterDownloadStatus status;

  /// How many surahs are on the phone.
  final int chapters;

  /// How many bytes those surahs take.
  final int bytes;

  /// What the whole reciter takes, according to the source's own catalogue.
  ///
  /// An **estimate**, and the screen says so: those entries do not match the
  /// bytes the source actually serves (measured, and off in both directions).
  final int? totalBytes;

  /// How many surahs the source publishes for this reciter.
  final int chaptersTotal;

  /// How far into the surah being fetched the transfer is (0..1), when the
  /// source said how long that surah is.
  final double chapterFraction;

  /// Whether anything is on the phone at all.
  bool get hasAudio => chapters > 0;

  /// A short name for the download, used in the status line.
  int get chaptersLeft {
    final left = chaptersTotal - chapters;
    return left < 0 ? 0 : left;
  }

  /// How far along the download is (0..1), or null when there is nothing to
  /// show.
  ///
  /// Counted in **surahs**, with the surah in flight adding its own share. A
  /// byte total cannot be honest here: it would have to come from the source's
  /// catalogue, whose figures do not match the bytes served — so the bar used
  /// to stop short of the end on a download that had actually finished.
  double? get progress {
    final total = chaptersTotal;
    if (total <= 0) return null;
    return ((chapters + chapterFraction) / total).clamp(0.0, 1.0);
  }

  /// Whether the whole reciter is here.
  bool get complete => chapters >= kMushafSurahs.length;

  /// This state with the named fields replaced.
  ReciterDownload copyWith({
    ReciterDownloadStatus? status,
    int? chapters,
    int? bytes,
    int? totalBytes,
    int? chaptersTotal,
    double? chapterFraction,
  }) => ReciterDownload(
    reciter: reciter,
    status: status ?? this.status,
    chapters: chapters ?? this.chapters,
    bytes: bytes ?? this.bytes,
    totalBytes: totalBytes ?? this.totalBytes,
    chaptersTotal: chaptersTotal ?? this.chaptersTotal,
    chapterFraction: chapterFraction ?? this.chapterFraction,
  );
}

/// The member's own copies of reciters' audio, and the one download at a time.
///
/// Deliberately **one at a time**: this is a free-tier app, and a member who
/// started three reciters would be three parallel transfers against the same
/// source. The queue is the surahs of one reciter, in mushaf order, and what it
/// skips is what is already stored — which is what makes a cancelled download
/// cheap to take up again.
///
/// Nothing here runs in a service: the audio is fetched while the app is alive,
/// and the surahs already landed stay landed. Downloads continue while the app
/// is in the background and resume from the next surah after a kill.
@Riverpod(keepAlive: true)
class RecitationDownloads extends _$RecitationDownloads {
  int? _active;
  bool _stop = false;
  bool _wantsPause = false;

  @override
  Map<int, ReciterDownload> build() => const <int, ReciterDownload>{};

  /// Reads what is already on the phone, for every reciter.
  ///
  /// Cheap: one directory listing per reciter, and no request at all.
  Future<void> refresh() async {
    final store = ref.read(recitationAudioStoreProvider);
    final next = <int, ReciterDownload>{...state};
    for (final reciter in kReciters) {
      final existing = next[reciter.id];
      final chapters = await store.chaptersOn(reciter.id);
      final bytes = await store.bytesOn(reciter.id);
      next[reciter.id] = (existing ?? ReciterDownload(reciter: reciter))
          .copyWith(
            chapters: chapters,
            bytes: bytes,
            status:
                existing?.status == ReciterDownloadStatus.running ||
                    existing?.status == ReciterDownloadStatus.preparing
                ? existing!.status
                : (chapters >= kMushafSurahs.length
                      ? ReciterDownloadStatus.done
                      : ReciterDownloadStatus.idle),
          );
    }
    if (!ref.mounted) return;
    state = next;
  }

  /// Fills in one reciter's total size from the source's own catalog.
  Future<void> measure(Reciter reciter) async {
    final store = ref.read(recitationAudioStoreProvider);
    try {
      final catalog = await store.catalog(reciter.id);
      if (!ref.mounted) return;
      var total = 0;
      for (final chapter in catalog) {
        total += chapter.bytes;
      }
      _update(
        reciter,
        (current) =>
            current.copyWith(totalBytes: total, chaptersTotal: catalog.length),
      );
    } on Object {
      // The size is a courtesy; a member offline still sees what is stored.
    }
  }

  /// Downloads [reciter], surah by surah, from what is already on the phone.
  Future<void> start(Reciter reciter) async {
    if (_active == reciter.id) return;
    if (_active != null) return;
    _active = reciter.id;
    _stop = false;
    _wantsPause = false;
    _update(
      reciter,
      (current) => current.copyWith(status: ReciterDownloadStatus.preparing),
    );
    final store = ref.read(recitationAudioStoreProvider);
    final timings = ref.read(recitationStoreProvider);
    List<ChapterAudio> catalog;
    try {
      catalog = await store.catalog(reciter.id);
    } on Object {
      _active = null;
      _update(
        reciter,
        (current) => current.copyWith(status: ReciterDownloadStatus.failed),
      );
      return;
    }
    var total = 0;
    for (final chapter in catalog) {
      total += chapter.bytes;
    }
    _update(
      reciter,
      (current) => current.copyWith(
        status: ReciterDownloadStatus.running,
        totalBytes: total,
        chaptersTotal: catalog.length,
        chapterFraction: 0,
      ),
    );
    var chapters = await store.chaptersOn(reciter.id);
    var bytes = await store.bytesOn(reciter.id);
    for (final chapter in catalog) {
      if (_stop || _wantsPause || !ref.mounted) break;
      var stored = false;
      var fraction = 0.0;
      try {
        await store.download(
          reciter: reciter.id,
          chapter: chapter,
          // The surah in flight carries its own share of the bar, from the
          // length the *transfer* reports. A point at a time keeps a whole
          // reciter from rebuilding the screen once per 64 KB chunk.
          onProgress: (received, total) {
            if (total <= 0 || !ref.mounted) return;
            final next = (received / total).clamp(0.0, 1.0);
            if ((next - fraction).abs() < 0.01) return;
            fraction = next;
            _update(
              reciter,
              (current) => current.copyWith(chapterFraction: next),
            );
          },
        );
        stored = true;
        // The surah's timings travel with its audio, so a downloaded reciter
        // highlights with no connection at all. A timings hiccup is **not** a
        // failed surah: the audio is what the member asked for, and the
        // highlight is fetched from the network when they listen.
        try {
          await timings.timings(reciter: reciter.id, chapter: chapter.chapter);
        } on Object {
          // The audio stands on its own.
        }
      } on Object {
        stored = false;
      }
      if (!ref.mounted) return;
      if (stored) {
        chapters++;
        // The real bytes on the phone, not the catalogue's estimate: that is
        // what the row's "on device" figure means.
        bytes = await store.bytesOn(reciter.id);
        _update(
          reciter,
          (current) => current.copyWith(
            chapters: chapters,
            bytes: bytes,
            chapterFraction: 0,
          ),
        );
      } else {
        _active = null;
        _update(
          reciter,
          (current) => current.copyWith(status: ReciterDownloadStatus.failed),
        );
        return;
      }
    }
    _active = null;
    final paused = _wantsPause && !_stop;
    _wantsPause = false;
    _update(
      reciter,
      (current) => current.copyWith(
        status: current.complete
            ? ReciterDownloadStatus.done
            : (paused
                  ? ReciterDownloadStatus.paused
                  : ReciterDownloadStatus.idle),
      ),
    );
    await refresh();
  }

  /// Holds the running download where it is; it carries on from here.
  void pause() {
    if (_active == null) return;
    _wantsPause = true;
  }

  /// Stops the running download. What landed is kept.
  void cancel() {
    if (_active == null) return;
    _stop = true;
  }

  /// Deletes everything stored for [reciter].
  Future<void> remove(Reciter reciter) async {
    if (_active == reciter.id) _stop = true;
    final store = ref.read(recitationAudioStoreProvider);
    await store.delete(reciter.id);
    if (!ref.mounted) return;
    _update(
      reciter,
      (current) => current.copyWith(
        status: ReciterDownloadStatus.idle,
        chapters: 0,
        bytes: 0,
      ),
    );
  }

  void _update(
    Reciter reciter,
    ReciterDownload Function(ReciterDownload current) change,
  ) {
    if (!ref.mounted) return;
    final current = state[reciter.id] ?? ReciterDownload(reciter: reciter);
    state = <int, ReciterDownload>{...state, reciter.id: change(current)};
  }
}

/// How many bytes, said the way a member reads a size: `1.6 GB`, `320 MB`.
///
/// A size is an interface number, so it keeps the app's Latin digits and takes
/// the unit's own word from the member's language.
String recitationSize(
  int bytes, {
  required String megabyte,
  required String gigabyte,
}) {
  final mb = bytes / (1024 * 1024);
  if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)} $gigabyte';
  if (mb >= 100) return '${mb.round()} $megabyte';
  return '${mb.toStringAsFixed(mb >= 10 ? 0 : 1)} $megabyte';
}
