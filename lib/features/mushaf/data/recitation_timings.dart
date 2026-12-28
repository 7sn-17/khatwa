import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';

/// The spoken window of one word of one ayah.
///
/// Times are absolute in the surah's audio file, which is what makes the
/// highlight exact: nothing is guessed from a word count or an average pace.
@immutable
class WordTiming {
  /// Creates a word's window.
  const WordTiming({
    required this.word,
    required this.start,
    required this.end,
  });

  /// The word's index inside its ayah, 0-based (the verse-end medallion of the
  /// printed page is not a word and is never counted).
  final int word;

  /// Where the word begins in the surah's audio.
  final Duration start;

  /// Where it ends.
  final Duration end;

  /// Whether [position] is inside this word's window.
  bool covers(Duration position) => position >= start && position < end;
}

/// One ayah's spoken window, and its words' windows when the source has them.
@immutable
class VerseTiming {
  /// Creates an ayah's timing.
  const VerseTiming({
    required this.location,
    required this.start,
    required this.end,
    this.words = const <WordTiming>[],
  });

  /// `surah:ayah`.
  final String location;

  /// Where the ayah begins in the surah's audio.
  final Duration start;

  /// Where it ends.
  final Duration end;

  /// The words' windows, in order; empty when the source carries none.
  final List<WordTiming> words;

  /// The surah number of [location].
  int get surah => int.parse(location.split(':').first);

  /// The ayah number of [location].
  int get ayah => int.parse(location.split(':').last);

  /// Whether [position] is inside this ayah's window.
  bool covers(Duration position) => position >= start && position < end;

  /// The word being recited at [position], or the last word that passed when
  /// the voice is between two words (a breath or a pause), so a word-timed
  /// reciter never flashes the whole ayah. Null only when the source has no
  /// word windows (or before the first word starts), where the whole ayah is
  /// the honest mark.
  int? wordAt(Duration position) {
    int? last;
    for (final word in words) {
      if (word.start > position) break;
      last = word.word;
      if (word.covers(position)) return word.word;
    }
    return last;
  }
}

/// One surah, as one reciter recited it: the audio, and where every ayah and
/// word of it falls in that audio.
///
/// A surah is played as **one continuous file**, seeked to the ayah the member
/// asked for, which is what makes the highlight exact and the ayah-to-ayah flow
/// seamless. Only this small document is cached on the phone — never the audio.
@immutable
class RecitationTimings {
  /// Creates a surah's timings.
  const RecitationTimings({
    required this.audioUrl,
    required this.duration,
    required this.verses,
  });

  /// Reads one surah from the source's own document.
  ///
  /// Returns null when the document carries no audio for it, which is a real
  /// answer (a reciter who did not record that surah) and not a failure.
  static RecitationTimings? fromJson(Map<String, Object?> json) {
    final files = json['audio_files'];
    if (files is! List || files.isEmpty) return null;
    final first = files.first;
    if (first is! Map) return null;
    final url = first['audio_url'] as String?;
    if (url == null || url.isEmpty) return null;
    final rawTimings = first['verse_timings'];
    final verses = <VerseTiming>[];
    if (rawTimings is List) {
      for (final entry in rawTimings) {
        if (entry is! Map) continue;
        final location = entry['verse_key'] as String?;
        final from = (entry['timestamp_from'] as num?)?.toInt();
        final to = (entry['timestamp_to'] as num?)?.toInt();
        if (location == null || from == null || to == null) continue;
        verses.add(
          VerseTiming(
            location: location,
            start: Duration(milliseconds: from),
            end: Duration(milliseconds: to),
            words: _wordsFrom(entry['segments']),
          ),
        );
      }
    }
    if (verses.isEmpty) return null;
    return RecitationTimings(
      audioUrl: url,
      duration: Duration(
        milliseconds:
            (first['duration'] as num?)?.toInt() ??
            verses.last.end.inMilliseconds,
      ),
      verses: verses,
    );
  }

  /// Reads one surah from MP3Quran's v4 `word-timings` document.
  ///
  /// Its rows are `[ayah, word, startMs, endMs, …]`; grouping them by ayah
  /// gives both the ayah's own window and its word windows. Rows for the
  /// basmala (ayah 0) are skipped because the app addresses ayahs from 1, and
  /// the audio URL is the reciter's own server URL from [audioUrl].
  static RecitationTimings? fromMp3QuranJson(
    Map<String, Object?> json, {
    required String audioUrl,
  }) {
    final data = json['data'];
    if (data is! Map) return null;
    final rawWords = data['words'];
    if (rawWords is! List || rawWords.isEmpty) return null;
    final byAyah = SplayTreeMap<int, List<WordTiming>>();
    for (final entry in rawWords) {
      if (entry is! List || entry.length < 4) continue;
      final ayah = (entry[0] as num?)?.toInt();
      final word = (entry[1] as num?)?.toInt();
      final from = (entry[2] as num?)?.toInt();
      final to = (entry[3] as num?)?.toInt();
      if (ayah == null ||
          ayah <= 0 ||
          word == null ||
          word <= 0 ||
          from == null ||
          to == null ||
          to <= from) {
        continue;
      }
      byAyah
          .putIfAbsent(ayah, () => <WordTiming>[])
          .add(
            WordTiming(
              word: word - 1,
              start: Duration(milliseconds: from),
              end: Duration(milliseconds: to),
            ),
          );
    }
    if (byAyah.isEmpty) return null;
    final surah = (data['surah'] as num?)?.toInt();
    if (surah == null || surah <= 0) return null;
    final verses = <VerseTiming>[];
    for (final entry in byAyah.entries) {
      final words = entry.value..sort((a, b) => a.start.compareTo(b.start));
      var from = words.first.start;
      var to = words.first.end;
      for (final word in words) {
        if (word.start < from) from = word.start;
        if (word.end > to) to = word.end;
      }
      verses.add(
        VerseTiming(
          location: '$surah:${entry.key}',
          start: from,
          end: to,
          words: List<WordTiming>.unmodifiable(words),
        ),
      );
    }
    return RecitationTimings(
      audioUrl: audioUrl,
      duration: verses.last.end,
      verses: List<VerseTiming>.unmodifiable(verses),
    );
  }

  /// Reads one surah from MP3Quran's v4 `ayah-timings` document.
  ///
  /// Each entry is `[ayah, startMs, endMs]`; ayah 0 (basmala) and -1
  /// (istiadhah) are skipped because the app addresses ayahs from 1. The
  /// timings belong to the same MP3Quran audio file, so seeking to the chosen
  /// ayah lands exactly on it.
  static RecitationTimings? fromMp3QuranAyahJson(
    Map<String, Object?> json, {
    required String audioUrl,
  }) {
    final data = json['data'];
    if (data is! Map) return null;
    final raw = data['ayahs'];
    if (raw is! List || raw.isEmpty) return null;
    final surah = (data['surah'] as num?)?.toInt();
    if (surah == null || surah <= 0) return null;
    final verses = <VerseTiming>[];
    for (final entry in raw) {
      if (entry is! List || entry.length < 3) continue;
      final ayah = (entry[0] as num?)?.toInt();
      final from = (entry[1] as num?)?.toInt();
      final to = (entry[2] as num?)?.toInt();
      if (ayah == null ||
          ayah <= 0 ||
          from == null ||
          to == null ||
          to <= from) {
        continue;
      }
      verses.add(
        VerseTiming(
          location: '$surah:$ayah',
          start: Duration(milliseconds: from),
          end: Duration(milliseconds: to),
        ),
      );
    }
    if (verses.isEmpty) return null;
    return RecitationTimings(
      audioUrl: audioUrl,
      duration: verses.last.end,
      verses: List<VerseTiming>.unmodifiable(verses),
    );
  }

  /// The word windows of one ayah.
  ///
  /// The source writes some entries as a bare word index — a word the
  /// alignment placed without a window of its own. Those carry no interval, so
  /// they are dropped rather than turned into an invented one.
  static List<WordTiming> _wordsFrom(Object? raw) {
    if (raw is! List) return const <WordTiming>[];
    final words = <WordTiming>[];
    for (final entry in raw) {
      if (entry is! List || entry.length < 3) continue;
      final word = (entry[0] as num?)?.toInt();
      final from = (entry[1] as num?)?.toInt();
      final to = (entry[2] as num?)?.toInt();
      if (word == null || from == null || to == null || to <= from) continue;
      words.add(
        WordTiming(
          word: word - 1,
          start: Duration(milliseconds: from),
          end: Duration(milliseconds: to),
        ),
      );
    }
    return words;
  }

  /// The surah's audio.
  final String audioUrl;

  /// How long that audio runs.
  final Duration duration;

  /// Every ayah of the surah, in reading order.
  final List<VerseTiming> verses;

  /// The ayah with [location], or null when this surah has no such ayah.
  VerseTiming? verse(String location) {
    for (final verse in verses) {
      if (verse.location == location) return verse;
    }
    return null;
  }

  /// The ayah at [index], or null past the surah's end.
  VerseTiming? at(int index) =>
      index < 0 || index >= verses.length ? null : verses[index];

  /// The index of [location] inside the surah, or -1.
  int indexOf(String location) {
    for (var i = 0; i < verses.length; i++) {
      if (verses[i].location == location) return i;
    }
    return -1;
  }

  /// The ayah [position] falls in — or, when it falls in the silence between
  /// two ayahs, the one that just passed — so a highlight never blinks off.
  VerseTiming? verseAt(Duration position) {
    VerseTiming? last;
    for (final verse in verses) {
      if (verse.start > position) break;
      last = verse;
      if (verse.covers(position)) return verse;
    }
    return last;
  }
}

/// One surah's audio file as the source publishes it.
///
/// The **whole reciter's catalog** is one small request, which is what lets the
/// download screen say how much a reciter takes before anything is fetched.
@immutable
class ChapterAudio {
  /// Creates one chapter's audio.
  const ChapterAudio({
    required this.chapter,
    required this.url,
    required this.bytes,
    required this.duration,
  });

  /// The surah number (1..114).
  final int chapter;

  /// Where the file is.
  final String url;

  /// Its size, as the source reports it.
  final int bytes;

  /// How long it runs.
  final Duration duration;

  /// Reads a reciter's whole catalog.
  ///
  /// Returns null when the source answers with nothing usable — no reciter, or
  /// a reciter whose files it does not publish — which is an answer, not a
  /// failure.
  static List<ChapterAudio>? catalogFromJson(Map<String, Object?> json) {
    final files = json['audio_files'];
    if (files is! List || files.isEmpty) return null;
    final chapters = <ChapterAudio>[];
    for (final entry in files) {
      if (entry is! Map) continue;
      final chapter = (entry['chapter_id'] as num?)?.toInt();
      final url = entry['audio_url'] as String?;
      if (chapter == null || url == null || url.isEmpty) continue;
      chapters.add(
        ChapterAudio(
          chapter: chapter,
          url: url,
          bytes: (entry['file_size'] as num?)?.toInt() ?? 0,
          duration: Duration(
            milliseconds: (entry['duration'] as num?)?.toInt() ?? 0,
          ),
        ),
      );
    }
    if (chapters.isEmpty) return null;
    chapters.sort((a, b) => a.chapter.compareTo(b.chapter));
    return chapters;
  }
}

/// The recitation service: which reciter and surah are asked for, and where.
///
/// Deliberately one small class: the endpoint is one URL, and the app never
/// rehosts the audio, so there is nothing else to configure.
abstract final class RecitationSource {
  /// Whether [reciter] is served by MP3Quran's v4 API.
  static bool isMp3Quran(int reciter) =>
      reciterById(reciter).source == ReciterSource.mp3quran;

  /// The recitation service's own document for one surah.
  ///
  /// Quran.com carries the audio URL *and* the verse and word timings; MP3Quran
  /// v4 carries the word timings alone, with the audio URL from [Reciter].
  static Uri timingsUri({required int reciter, required int chapter}) {
    final info = reciterById(reciter);
    if (info.source == ReciterSource.mp3quran) {
      final detail = info.wordTimings ? 'word-timings' : 'ayah-timings';
      return Uri.parse(
        'https://api.mp3quran.net/v4/recitations/'
        '${info.sourceReciterId}/surahs/$chapter/$detail',
      );
    }
    return Uri.parse(
      'https://api.qurancdn.com/api/qdc/audio/reciters/$reciter/audio_files'
      '?chapter=$chapter&segments=true',
    );
  }

  /// The same endpoint with no chapter: the reciter's **whole** catalog, one
  /// entry per surah with its size — what the download screen's figures are
  /// read from, and what the downloader walks. MP3Quran's catalog is built
  /// from its own coverage metadata (the audio server is a plain pattern).
  static Uri catalogUri({required int reciter}) => Uri.parse(
    'https://api.qurancdn.com/api/qdc/audio/reciters/$reciter/audio_files',
  );

  /// Where the timings/audio documents were published, for the sources area.
  static const String attribution = 'Quran.com (Quran Foundation) · MP3Quran';
}
