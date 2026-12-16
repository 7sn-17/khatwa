import 'package:flutter/foundation.dart';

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

  /// The word being recited at [position], or null when the source has no word
  /// windows — the caller then highlights the whole ayah, never a guess.
  int? wordAt(Duration position) {
    for (final word in words) {
      if (word.covers(position)) return word.word;
    }
    return null;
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
  /// The recitation service's own document for one surah.
  ///
  /// It carries the audio URL *and* the verse and word timings, which is why
  /// nothing is constructed by hand: the URLs of the reciters genuinely differ
  /// in shape, and guessing one would break a reciter somewhere.
  static Uri timingsUri({required int reciter, required int chapter}) =>
      Uri.parse(
        'https://api.qurancdn.com/api/qdc/audio/reciters/$reciter/audio_files'
        '?chapter=$chapter&segments=true',
      );

  /// The same endpoint with no chapter: the reciter's **whole** catalog, one
  /// entry per surah with its size — what the download screen's figures are
  /// read from, and what the downloader walks.
  static Uri catalogUri({required int reciter}) => Uri.parse(
    'https://api.qurancdn.com/api/qdc/audio/reciters/$reciter/audio_files',
  );

  /// Where the timings document was published, for the app's sources area.
  static const String attribution = 'Quran.com (Quran Foundation)';
}
