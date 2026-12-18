import 'package:khatwa/features/prayer/data/services.dart';

/// The adhan recordings the feature offers.
///
/// Every recording is a real adhan from a free, licence-clear source, checked
/// on its archive.org item page (2026-12-18):
///
///   * `makkah` — Makkah adhan (Ramadan), CC0 1.0, bundled (Ogg Vorbis).
///   * `fajr` — Makkah Fajr adhan (with «الصلاة خير من النوم»), CC0 1.0,
///     bundled (Ogg Vorbis).
///   * `egypt` — Adhan from Egypt by Abdulnasser Harak, Public Domain Mark,
///     downloaded once.
///   * `klcc` — Azan of Masjid KLCC, CC0 1.0, downloaded once.
///   * `suraihi` — Abdulmajid Al-Suraihi adhan clip, Public Domain Mark,
///     downloaded once.
///
/// CC0 and the Public Domain Mark require no attribution; the credit is still
/// recorded and shown in About → «المصادر والتراخيص».
const List<AdhanVoice> adhanVoices = <AdhanVoice>[
  AdhanVoice(
    id: 'makkah',
    arabicName: 'أذان مكة المكرمة',
    bundledAsset: 'assets/prayer/adhan_makkah.ogg',
    credit: 'MakkahAzan-ramadan — archive.org',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'fajr',
    arabicName: 'أذان الفجر — الصلاة خير من النوم',
    isFajrSpecial: true,
    bundledAsset: 'assets/prayer/adhan_fajr.ogg',
    credit: '28MayFajrAdhanMakkah — archive.org',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'egypt',
    arabicName: 'أذان مصري — عبدالناصر حرك',
    downloadUrl:
        'https://archive.org/download/'
        'adhan-from-egypt-abdulnasser-harak/'
        'Adhan%20from%20Egypt%20Abdulnasser%20Harak.mp3',
    bytes: 4323885,
    credit: 'Abdulnasser Harak — archive.org',
    license: 'Public Domain Mark 1.0',
  ),
  AdhanVoice(
    id: 'klcc',
    arabicName: 'أذان مسجد كلانتان — كوالالمبور',
    downloadUrl:
        'https://archive.org/download/AzanZhurMasjidKlcc/CallToPrayer.mp3',
    bytes: 1868662,
    credit: 'AzanZhurMasjidKlcc — archive.org',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'suraihi',
    arabicName: 'أذان عبدالمجيد السريحي',
    downloadUrl:
        'https://archive.org/download/'
        'abdulmajid-al-suraihi-hayya-ala-salah-adhan-clip/'
        '%D8%B9%D8%A8%D8%AF%D8%A7%D9%84%D9%85%D8%AC%D9%8A%D8%AF_'
        '%D8%A7%D9%84%D8%B3%D8%B1%D9%8A%D8%AD%D9%8A_'
        '%D8%AD%D9%8A_%D8%B9%D9%84%D9%89_%D8%A7%D9%84%D8%B5%D9%84%D8%A7%D8%A9_'
        '%D9%85%D9%82%D8%B7%D8%B9_%D8%A3%D8%B0%D8%A7%D9%86_'
        '%D8%B1%D8%A7%D8%A6%D8%B9.mp3',
    bytes: 1616895,
    credit: 'Abdulmajid Al-Suraihi — archive.org',
    license: 'Public Domain Mark 1.0',
  ),
];

AdhanVoice voiceById(String id) =>
    adhanVoices.firstWhere((v) => v.id == id, orElse: () => adhanVoices.first);
