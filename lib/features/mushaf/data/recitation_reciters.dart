import 'package:flutter/foundation.dart';

/// Where a reciter's audio and timings come from.
enum ReciterSource {
  /// Quran.com's QDC API: one document per surah carrying the audio URL and
  /// word/ayah timings.
  quranCdn,

  /// MP3Quran's v4 API: ayah and word timings per surah plus the reciter's own
  /// audio server. Its document carries timings only, so [Reciter] holds the
  /// audio base and file pattern.
  mp3quran,
}

/// One reciter the app can play.
///
/// The list is **bundled**, not fetched: a recitation must be reachable even
/// when the catalog end is not. Each one is played from the recitation
/// service's own per-surah audio (see `RecitationSource`); the app rehosts
/// nothing.
///
/// [wordTimings] is **measured, not assumed** (owner, 2026-12-16c: “as many as
/// the source properly supports, verified per reciter”). Every entry below was
/// checked against the source itself, chapter by chapter: the reciters in
/// [kWordReciters] carry a window for **every word** of every surah, so the
/// highlight follows the voice word by word, and the ones in [kAyahReciters]
/// carry the ayah's own window only, so the whole ayah is marked while it is
/// recited — never an invented word. Names are the source's own catalogue
/// spellings, corrected only where it plainly misspells a name.
@immutable
class Reciter {
  /// Creates a reciter.
  const Reciter({
    required this.id,
    required this.name,
    this.style,
    this.wordTimings = true,
    this.photoUrl,
    this.source = ReciterSource.quranCdn,
    this.sourceId,
    this.audioBase,
    this.audioPattern = '{surah:03d}.mp3',
    this.chapterList,
  });

  /// The recitation id the app stores and keys its cache by. Always unique
  /// across every source.
  final int id;

  /// The reciter's name, in Arabic, as it is spoken.
  final String name;

  /// The reading's style — «مرتل», «مجوّد», «المعلّم» — or null.
  final String? style;

  /// Whether the source carries word-by-word timings for this reciter.
  final bool wordTimings;

  /// The reciter's portrait on the source's own free CDN, when one exists.
  /// Used as the media notification artwork; null falls back to a painted
  /// emerald/gold card with the reciter's name.
  final String? photoUrl;

  /// Which source serves this reciter.
  final ReciterSource source;

  /// The id that source uses, when it differs from [id].
  final int? sourceId;

  /// MP3Quran audio server base (`…/`), used to build a surah's audio URL.
  final String? audioBase;

  /// MP3Quran audio file name pattern, with `{surah:03d}` or `{surah}`.
  final String audioPattern;

  /// Surahs this reciter actually published, when the source is partial;
  /// null means every surah (1..114).
  final List<int>? chapterList;

  /// The id the upstream source addresses this reciter by.
  int get sourceReciterId => sourceId ?? id;

  /// How many surahs this reciter has.
  int get totalChapters => chapterList?.length ?? 114;

  /// The surahs this reciter has, in order.
  List<int> get chapters =>
      chapterList ?? List<int>.generate(114, (index) => index + 1);

  /// The next/previous chapter this reciter actually publishes, or null at
  /// the end of their catalogue. Keeps partial reciters inside their list.
  int? chapterRelative(int chapter, int delta) {
    final available = chapters;
    final index = available.indexOf(chapter);
    if (index < 0) return null;
    final target = index + delta;
    if (target < 0 || target >= available.length) return null;
    return available[target];
  }

  /// The audio URL for [chapter] on this reciter's source.
  String audioUrlFor(int chapter) {
    final base = audioBase;
    if (base == null) {
      throw StateError('No MP3Quran audio base for ${this.name}');
    }
    final file = audioPattern.replaceAllMapped(
      RegExp(r'\{surah(?::0?(\d+)d)?\}'),
      (match) {
        final width = int.tryParse(match[1] ?? '') ?? 0;
        return chapter.toString().padLeft(width, '0');
      },
    );
    final name = file.isEmpty
        ? '${chapter.toString().padLeft(3, '0')}.mp3'
        : file;
    return '$base$name';
  }

  /// The name with its style, for a list or a bar.
  String get label => style == null ? name : '$name · $style';

  /// Whether two entries are the same reciter.
  @override
  bool operator ==(Object other) => other is Reciter && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The reciters whose recitation the source timestamps **word by word**.
///
/// The best experience the app can offer: the page's mark moves with the
/// spoken word. Nineteen of them, measured — every one carries a window for
/// every word of every surah.
const List<Reciter> kWordReciters = <Reciter>[
  Reciter(
    id: 7,
    name: 'مشاري راشد العفاسي',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/6/'
        'mishary-rashid-alafasy-profile.jpeg',
  ),
  Reciter(
    id: 3,
    name: 'عبد الرحمن السديس',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/2/'
        'abdul-rahman-al-sudais-profile.jpeg',
  ),
  Reciter(
    id: 2,
    name: 'عبد الباسط عبد الصمد',
    style: 'مرتل',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/1/'
        'abdelbasset-profile.jpeg',
  ),
  Reciter(
    id: 1,
    name: 'عبد الباسط عبد الصمد',
    style: 'مجوّد',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/1/'
        'abdelbasset-profile.jpeg',
  ),
  Reciter(
    id: 4,
    name: 'أبو بكر الشاطري',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/3/'
        'abu-bakr-al-shatri-pofile.jpeg',
  ),
  Reciter(
    id: 5,
    name: 'هاني الرفاعي',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/4/'
        'hani-ar-rifai-profile.jpeg',
  ),
  Reciter(
    id: 6,
    name: 'محمود خليل الحصري',
    style: 'مرتل',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/5/'
        'mahmoud-khalil-al-hussary-profile.png',
  ),
  Reciter(
    id: 12,
    name: 'محمود خليل الحصري',
    style: 'المعلّم',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/5/'
        'mahmoud-khalil-al-hussary-profile.png',
  ),
  Reciter(
    id: 9,
    name: 'محمد صديق المنشاوي',
    style: 'مرتل',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/7/'
        'mohamed-siddiq-el-minshawi-profile.jpeg',
  ),
  Reciter(
    id: 10,
    name: 'سعود الشريم',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/8/'
        'saoud-shuraim-profile.jpeg',
  ),
  Reciter(
    id: 97,
    name: 'ياسر الدوسري',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/20/'
        'yasser-profile.png',
  ),
  Reciter(
    id: 161,
    name: 'خليفة الطنيجي',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/11/'
        'khalifa-al-tunaiji-profile.jpeg',
  ),
  Reciter(
    id: 170,
    name: 'خالد الجليل',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'khalid-al-galilee.jpg?v=1783802751592',
  ),
  Reciter(
    id: 172,
    name: 'هادي توري',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'muhammad-al-hadi-toure.jpg?v=1777836331460',
  ),
  Reciter(
    id: 168,
    name: 'محمد صديق المنشاوي',
    style: 'تعليم الأطفال',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/7/'
        'mohamed-siddiq-el-minshawi-profile.jpeg',
  ),
  Reciter(
    id: 1001,
    name: 'إسلام صبحي',
    source: ReciterSource.mp3quran,
    sourceId: 206,
    audioBase: 'https://server14.mp3quran.net/islam/Rewayat-Hafs-A-n-Assem/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'islam-sobhi.jpg?v=1780520860886',
    chapterList: <int>[
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      9,
      10,
      11,
      12,
      13,
      14,
      15,
      16,
      17,
      18,
      19,
      20,
      21,
      22,
      23,
      24,
      25,
      26,
      27,
      28,
      29,
      30,
      31,
      32,
      33,
      34,
      35,
      36,
      38,
      41,
      42,
      43,
      44,
      46,
      47,
      48,
      49,
      50,
      51,
      52,
      53,
      54,
      55,
      56,
      57,
      58,
      59,
      60,
      61,
      62,
      63,
      64,
      66,
      67,
      68,
      69,
      70,
      71,
      72,
      73,
      74,
      75,
      76,
      77,
      78,
      79,
      80,
      81,
      82,
      83,
      84,
      85,
      86,
      87,
      88,
      89,
      90,
      91,
      92,
      93,
      94,
      95,
      96,
      97,
      98,
      99,
      100,
      101,
      102,
      103,
      104,
      105,
      106,
      107,
      108,
      109,
      110,
      111,
      112,
      113,
      114,
    ],
  ),
  Reciter(
    id: 1002,
    name: 'منصور السالمي',
    source: ReciterSource.mp3quran,
    sourceId: 199,
    audioBase: 'https://server14.mp3quran.net/mansor/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'mansour-al-salmi.jpg?v=1780521415377',
  ),
  Reciter(
    id: 1003,
    name: 'محمد اللحيدان',
    source: ReciterSource.mp3quran,
    sourceId: 102,
    audioBase: 'https://server8.mp3quran.net/lhdan/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'mohamed-ellhidan.jpg?v=1782626270292',
  ),
  Reciter(
    id: 1004,
    name: 'محمد أيوب',
    source: ReciterSource.mp3quran,
    sourceId: 104,
    audioBase: 'https://server8.mp3quran.net/ayyub/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'mohamed-ayoub.jpg?v=1778816324619',
  ),
  Reciter(
    id: 1005,
    name: 'محمد المحيسني',
    source: ReciterSource.mp3quran,
    sourceId: 103,
    audioBase: 'https://server11.mp3quran.net/mhsny/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'muhammad-al-muhaisni.jpg?v=1780521285938',
  ),
  Reciter(
    id: 1006,
    name: 'رعد محمد الكردي',
    source: ReciterSource.mp3quran,
    sourceId: 184,
    audioBase: 'https://server6.mp3quran.net/kurdi/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'raad-al-kurdi.jpg?v=1781016155494',
  ),
  Reciter(
    id: 1007,
    name: 'بدر التركي',
    source: ReciterSource.mp3quran,
    sourceId: 207,
    audioBase:
        'https://server10.mp3quran.net/bader/'
        'Rewayat-Hafs-A-n-Assem/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'badr-al-turki.jpg?v=1780248824304',
  ),
];

/// The reciters the source timestamps **ayah by ayah**.
///
/// The mark then holds the whole ayah while the voice is inside it, which is
/// the honest answer — a word is never invented from a pace. They stream from
/// MP3Quran with its own ayah timings (the same recording, so the selected
/// ayah always starts exactly there); Aziz Alili stays on QuranCDN, whose
/// timings are verified consistent with his audio.
const List<Reciter> kAyahReciters = <Reciter>[
  Reciter(
    id: 11,
    name: 'عبد المحسن القاسم',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 65,
    audioBase: 'https://server8.mp3quran.net/qasm/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'abdul-mohsen-al-qasim.jpeg?v=1782713643544',
  ),
  Reciter(
    id: 13,
    name: 'سعد الغامدي',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 29,
    audioBase: 'https://server7.mp3quran.net/s_gmd/',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/16/'
        'saad-al-ghamdi-profile.png',
  ),
  Reciter(
    id: 14,
    name: 'فارس عباد',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 78,
    audioBase: 'https://server8.mp3quran.net/frs_a/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'fares-abbad.jpg?v=1780253464799',
  ),
  Reciter(
    id: 17,
    name: 'سهل ياسين',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 31,
    audioBase: 'https://server6.mp3quran.net/shl/',
    photoUrl: 'https://media.way2quran.com/imgs/sahl-yassin.jpg',
  ),
  Reciter(
    id: 18,
    name: 'صلاح بوخاطر',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 45,
    audioBase: 'https://server8.mp3quran.net/bu_khtr/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'salah-boukhatir.jpg?v=1780235037871',
  ),
  Reciter(
    id: 19,
    name: 'أحمد بن علي العجمي',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 5,
    audioBase: 'https://server10.mp3quran.net/ajm/',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/22/'
        'Ahmed-ibn-Ali-al-Ajmy-profile.png',
  ),
  Reciter(
    id: 43,
    name: 'صلاح البدير',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 42,
    audioBase: 'https://server6.mp3quran.net/s_bud/',
    photoUrl: 'https://media.way2quran.com/imgs/salah-al-badir.jpg',
  ),
  Reciter(
    id: 44,
    name: 'عزيز عليلى',
    wordTimings: false,
    photoUrl: 'https://recitid.ai/reciters/aziz_alili.jpg',
  ),
  Reciter(
    id: 88,
    name: 'مصطفى إسماعيل',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 239,
    audioBase: 'https://server8.mp3quran.net/mustafa/Almusshaf-Al-Mojawwad/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'mustafa-ismail.jpg?v=1781113959630',
  ),
  Reciter(
    id: 91,
    name: 'محمد الطبلاوي',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 301,
    audioBase: 'https://server12.mp3quran.net/tblawi/Al-Mojawwad/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'muhammad-mahmoud-al-tablawi.jpg?v=1781224190335',
  ),
  Reciter(
    id: 104,
    name: 'ناصر القطامي',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 83,
    audioBase: 'https://server6.mp3quran.net/qtm/',
    photoUrl: 'https://media.way2quran.com/imgs/naser-al-katamy.jpg',
  ),
  Reciter(
    id: 124,
    name: 'عبد الله المطرود',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 57,
    audioBase: 'https://server8.mp3quran.net/mtrod/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'abdullah-al-matroud.jpg?v=1780249608430',
  ),
  Reciter(
    id: 126,
    name: 'أحمد نعينع',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 9,
    audioBase: 'https://server11.mp3quran.net/ahmad_nu/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'ahmed-nainaa.jpg?v=1779908018401',
  ),
  Reciter(
    id: 127,
    name: 'أكرم العلاقمي',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 10,
    audioBase: 'https://server9.mp3quran.net/akrm/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'akram-al-alaqmi.jpeg?v=1790975439288',
  ),
  Reciter(
    id: 128,
    name: 'علي حجاج السويسي',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 75,
    audioBase: 'https://server9.mp3quran.net/hajjaj/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'ali-hjaj-al-swysy.jpg?v=1788654580086',
  ),
  Reciter(
    id: 129,
    name: 'محمود علي البنا',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 117,
    audioBase: 'https://server8.mp3quran.net/bna/Almusshaf-Al-Mojawwad/',
    photoUrl: 'https://media.way2quran.com/imgs/mahmoud-ali-al-banna.jpg',
  ),
  Reciter(
    id: 158,
    name: 'عبد الله علي جابر',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 74,
    audioBase: 'https://server11.mp3quran.net/a_jbr/',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/23/'
        'Abdullah-Ali-Jabir-profile.png',
  ),
  Reciter(
    id: 159,
    name: 'ماهر المعيقلي',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 125,
    audioBase: 'https://server12.mp3quran.net/maher/Almusshaf-Al-Mojawwad/',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/25/'
        'Maher-al-Muaiqly-profile.png',
  ),
  Reciter(
    id: 160,
    name: 'بندر بليلة',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 181,
    audioBase: 'https://server6.mp3quran.net/balilah/',
    photoUrl:
        'https://static.qurancdn.com/images/reciters/24/'
        'Bandar-Baleela-profile.png',
  ),
  Reciter(
    id: 162,
    name: 'عبد الله عواد الجهني',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 60,
    audioBase: 'https://server13.mp3quran.net/jhn/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'abdullah-al-juhani.jpg?v=1777513933129',
  ),
  Reciter(
    id: 163,
    name: 'عبد الله بصفر',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 58,
    audioBase: 'https://server6.mp3quran.net/bsfr/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'abdullah-basfar.jpg?v=1778575529796',
  ),
  Reciter(
    id: 169,
    name: 'محمد جبريل',
    wordTimings: false,
    source: ReciterSource.mp3quran,
    sourceId: 106,
    audioBase: 'https://server8.mp3quran.net/jbrl/',
    photoUrl:
        'https://media.way2quran.com/imgs/'
        'muhammad-jibril.jpg?v=1782795294626',
  ),
];

/// Every reciter the app offers, the word-by-word ones first.
const List<Reciter> kReciters = <Reciter>[...kWordReciters, ...kAyahReciters];

/// The reciter the player starts on when the member has chosen none.
const int kDefaultReciterId = 7;

/// The reciter with [id], or the default when the id is unknown.
///
/// A stored choice that no longer exists must never leave the player with no
/// reciter at all.
Reciter reciterById(int? id) {
  for (final reciter in kReciters) {
    if (reciter.id == id) return reciter;
  }
  return kReciters.firstWhere((reciter) => reciter.id == kDefaultReciterId);
}

/// The reciters whose [Reciter.name] or style contains [query].
///
/// An empty query answers with the whole list, so the sheet shows everything
/// until the member starts typing.
List<Reciter> searchReciters(String query) {
  final needle = query.trim();
  if (needle.isEmpty) return kReciters;
  final normalised = _normalise(needle);
  return <Reciter>[
    for (final reciter in kReciters)
      if (_normalise(reciter.label).contains(normalised)) reciter,
  ];
}

String _normalise(String value) => value
    .replaceAll('أ', 'ا')
    .replaceAll('إ', 'ا')
    .replaceAll('آ', 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(' ', '');
