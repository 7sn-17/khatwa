/// The QCF v2 mushaf pack: one printed page per file, a glyph stream per word,
/// and the plain text that search, copy, share and accessibility read.
///
/// The page data is **bundled** with the app (it is a few megabytes); the 604
/// page *fonts* are the only thing downloaded. A glyph is meaningful only with
/// the font of its own page, so a word is never drawn outside
/// [QcfLine] of its [QcfPage].
library;

/// How many pages the Madinah mushaf has.
const int kQcfPageCount = 604;

/// How many lines a full page has.
const int kQcfDefaultLines = 15;

/// How many lines the two decorated opening pages have.
const int kQcfOpeningLines = 8;

/// The lines of [page] (1..604): 15, except pages 1–2 which have 8.
int qcfLinesOnPage(int page) => page <= 2 ? kQcfOpeningLines : kQcfDefaultLines;

/// What a printed line carries.
enum QcfLineType {
  /// Ayah words and their verse-end markers.
  text,

  /// The ornamental band carrying the surah name.
  header,

  /// The basmala, drawn with its own glyph font.
  basmala,
}

/// One word (or one verse-end marker) on a printed line.
class QcfWord {
  /// Creates a word.
  const QcfWord({
    required this.location,
    required this.glyphs,
    required this.text,
    required this.isVerseEnd,
  });

  /// Reads one word from the pack's compact JSON.
  factory QcfWord.fromJson(Map<String, Object?> json) {
    final location = json['l'] as String? ?? '';
    return QcfWord(
      location: location,
      glyphs: json['g'] as String? ?? '',
      text: json['t'] as String? ?? '',
      isVerseEnd: json['e'] == 1,
    );
  }

  /// `surah:ayah`, e.g. `2:255`.
  final String location;

  /// The glyph stream, valid only in this page's font.
  final String glyphs;

  /// The word's plain Uthmani text — search, copy, share, semantics.
  final String text;

  /// Whether this entry is the ayah's end medallion rather than a word.
  final bool isVerseEnd;

  /// The surah number of [location].
  int get surah => int.parse(location.split(':').first);

  /// The ayah number of [location].
  int get ayah => int.parse(location.split(':').last);
}

/// One printed line of a page.
class QcfLine {
  /// Creates a line.
  const QcfLine({
    required this.number,
    required this.type,
    required this.words,
    required this.surah,
  });

  /// Reads one line from the pack's compact JSON.
  factory QcfLine.fromJson(Map<String, Object?> json) {
    final rawWords = json['words'] as List<Object?>? ?? const <Object?>[];
    return QcfLine(
      number: (json['n'] as num?)?.toInt() ?? 0,
      type: switch (json['type']) {
        'header' => QcfLineType.header,
        'basmala' => QcfLineType.basmala,
        _ => QcfLineType.text,
      },
      surah: (json['surah'] as num?)?.toInt(),
      words: <QcfWord>[
        for (final word in rawWords)
          QcfWord.fromJson(word! as Map<String, Object?>),
      ],
    );
  }

  /// 1-based line number within the page.
  final int number;

  /// What the line carries.
  final QcfLineType type;

  /// The surah this header/basmala belongs to, when [type] is not text.
  final int? surah;

  /// The words of a [QcfLineType.text] line, in reading order.
  final List<QcfWord> words;

  /// Whether this is a word line.
  bool get isText => type == QcfLineType.text;

  /// The first surah on this line, if it has words.
  int? get firstSurah => words.isEmpty ? null : words.first.surah;
}

/// One printed page: its lines, in order.
class QcfPage {
  /// Creates a page.
  const QcfPage({required this.page, required this.lines});

  /// Reads one page from the pack's JSON.
  factory QcfPage.fromJson(Map<String, Object?> json) {
    final rawLines = json['lines'] as List<Object?>? ?? const <Object?>[];
    return QcfPage(
      page: (json['page'] as num?)?.toInt() ?? 0,
      lines: <QcfLine>[
        for (final line in rawLines)
          QcfLine.fromJson(line! as Map<String, Object?>),
      ],
    );
  }

  /// The 1-based page number.
  final int page;

  /// The page's lines in reading order.
  final List<QcfLine> lines;

  /// The distinct surahs whose words appear on this page, in order.
  List<int> get surahs {
    final seen = <int>[];
    for (final line in lines) {
      for (final word in line.words) {
        if (!seen.contains(word.surah)) seen.add(word.surah);
      }
    }
    return seen;
  }

  /// Every word line, in order — the renderable part of the page.
  List<QcfLine> get textLines => <QcfLine>[
    for (final line in lines)
      if (line.isText) line,
  ];

  /// The plain text of one ayah on this page, or null.
  String? ayahText(String location) {
    final buffer = StringBuffer();
    for (final line in lines) {
      for (final word in line.words) {
        if (word.location != location || word.isVerseEnd) continue;
        if (buffer.isNotEmpty) buffer.write(' ');
        buffer.write(word.text);
      }
    }
    return buffer.isEmpty ? null : buffer.toString();
  }
}

/// Where the page fonts come from.
///
/// The commit is pinned so a later edit upstream cannot change our build. The
/// tiers are tried in order; the first that answers wins.
abstract final class QcfFontSource {
  /// The pinned upstream commit.
  static const String commit = 'ee04103b170c0d638eb72a0b1314829d7dc347c0';

  /// The path of a page font inside the upstream repository.
  static const String folder = 'assets/fonts/QCF2BSMLfonts';

  /// The file name of [page]'s font (`QCF2001.ttf` … `QCF2604.ttf`).
  static String fileName(int page) =>
      'QCF2${page.toString().padLeft(3, '0')}.ttf';

  /// The ordered mirrors for [page]'s font.
  ///
  /// jsDelivr first because it serves the font already compressed and is
  /// reachable where `github.com` is not; raw last of the three because it is
  /// the only one that serves the bytes uncompressed.
  static List<Uri> mirrorsFor(int page) {
    final name = fileName(page);
    return <Uri>[
      Uri.parse(
        'https://cdn.jsdelivr.net/gh/m4hmoud-atef/flutter-quran-app@$commit/'
        '$folder/$name',
      ),
      Uri.parse(
        'https://cdn.statically.io/gh/m4hmoud-atef/flutter-quran-app/'
        '$commit/$folder/$name',
      ),
      Uri.parse(
        'https://raw.githubusercontent.com/m4hmoud-atef/flutter-quran-app/'
        '$commit/$folder/$name',
      ),
      Uri.parse(
        'https://static.qurancdn.com/fonts/quran/hafs/v2/ttf/p$page.ttf',
      ),
      Uri.parse('https://fonts.quran.ws/assets/fonts/qpc-hafs-v2/$name'),
    ];
  }

  /// The surah-name face, used by the header band.
  static Uri get headerFont => Uri.parse(
    'https://cdn.jsdelivr.net/gh/m4hmoud-atef/flutter-quran-app@$commit/'
    'assets/fonts/arsura.ttf',
  );

  /// The basmala glyph font.
  static Uri get basmalaFont => Uri.parse(
    'https://cdn.jsdelivr.net/gh/quran/quran.com-images/master/'
    'res/fonts/QCF_BSML.TTF',
  );
}
