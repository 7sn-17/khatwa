import 'package:khatwa/features/prayer/data/services.dart';

/// The branch that hosts the recordings while the prayer feature is still
/// experimental (nothing is merged to `main` yet). After the merge the ref can
/// move to `main`; the file names stay the same.
const String adhanHostingRef = 'prayer-adhan-assets';

/// The app's free-mirror order for every adhan recording: jsDelivr, then
/// Statically, then GitHub raw. GitHub is last because it is blocked on some
/// networks (Syria among them); the CDNs serve the same immutable files.
List<String> adhanMirrorUrls(String fileName) {
  const repo = '7sn-17/khatwa';
  const ref = adhanHostingRef;
  const jsdelivr = 'https://cdn.jsdelivr.net/gh/$repo@$ref/hosting/adhan/';
  const statically = 'https://cdn.statically.io/gh/$repo/$ref/hosting/adhan/';
  const raw = 'https://raw.githubusercontent.com/$repo/$ref/hosting/adhan/';
  // Statically answers 403 for the MP3s (verified 2026-12-18) but serves the
  // Ogg files; a mirror that does not answer must not be in the list. The
  // order is still jsDelivr → Statically (where it works) → GitHub raw.
  return <String>[
    '$jsdelivr$fileName',
    if (fileName.endsWith('.ogg')) '$statically$fileName',
    '$raw$fileName',
  ];
}

/// The adhan recordings the feature offers.
///
/// Every recording is a real adhan from a free, licence-clear source, checked
/// on its archive.org item page (2026-12-18). Nothing is bundled in the APK:
/// each voice is downloaded once to the device on the first prayer-screen open
/// (resumable), and the alarm uses the system alarm sound until it lands.
///
///   * `makkah` — Makkah adhan (Ramadan), CC0 1.0 (Ogg Vorbis).
///   * `fajr` — Makkah Fajr adhan (with «الصلاة خير من النوم»), CC0 1.0.
///   * `egypt` — Adhan from Egypt by Abdulnasser Harak, Public Domain Mark.
///   * `klcc` — Azan of Masjid KLCC, CC0 1.0.
///   * `suraihi` — Abdulmajid Al-Suraihi adhan clip, Public Domain Mark.
///   * `doha_fajr` — Adhan recordings from Doha, Qatar (Fajr), PDM.
///   * `doha_dhuhr` — Adhan recordings from Doha, Qatar (Dhuhr), PDM.
///   * `fes` — Call to prayer, Fès, Morocco (field recording), PDM.
///   * `aaqib` — The Adhan by Aaqib Azeez, CC0 1.0.
///   * `beautiful` — Beautiful adhan by Adam-synagda, CC0 1.0.
///
/// CC0 and the Public Domain Mark require no attribution; the credit is still
/// recorded and shown in About → «المصادر والتراخيص».
final List<AdhanVoice> adhanVoices = <AdhanVoice>[
  AdhanVoice(
    id: 'makkah',
    arabicName: 'أذان مكة المكرمة',
    fileName: 'makkah.ogg',
    mirrors: adhanMirrorUrls('makkah.ogg'),
    bytes: 1171465,
    credit: 'MakkahAzan-ramadan — archive.org',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'fajr',
    arabicName: 'أذان الفجر — الصلاة خير من النوم',
    isFajrSpecial: true,
    fileName: 'fajr.ogg',
    mirrors: adhanMirrorUrls('fajr.ogg'),
    bytes: 3236232,
    credit: '28MayFajrAdhanMakkah — archive.org',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'egypt',
    arabicName: 'أذان مصري — عبدالناصر حرك',
    fileName: 'egypt.mp3',
    mirrors: adhanMirrorUrls('egypt.mp3'),
    bytes: 4323885,
    credit: 'Abdulnasser Harak — archive.org',
    license: 'Public Domain Mark 1.0',
  ),
  AdhanVoice(
    id: 'klcc',
    arabicName: 'أذان مسجد كلانتان — كوالالمبور',
    fileName: 'klcc.mp3',
    mirrors: adhanMirrorUrls('klcc.mp3'),
    bytes: 1868662,
    credit: 'AzanZhurMasjidKlcc — archive.org',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'doha_fajr',
    arabicName: 'أذان الدوحة — الفجر',
    isFajrSpecial: true,
    fileName: 'doha_fajr.mp3',
    mirrors: adhanMirrorUrls('doha_fajr.mp3'),
    bytes: 2901706,
    credit: 'Adhan Recordings from Doha, Qatar — archive.org',
    license: 'Public Domain Mark 1.0',
  ),
  AdhanVoice(
    id: 'doha_dhuhr',
    arabicName: 'أذان الدوحة — الظهر',
    fileName: 'doha_dhuhr.mp3',
    mirrors: adhanMirrorUrls('doha_dhuhr.mp3'),
    bytes: 2419879,
    credit: 'Adhan Recordings from Doha, Qatar — archive.org',
    license: 'Public Domain Mark 1.0',
  ),
  AdhanVoice(
    id: 'fes',
    arabicName: 'أذان فاس — المغرب',
    fileName: 'fes.mp3',
    mirrors: adhanMirrorUrls('fes.mp3'),
    bytes: 8973312,
    credit: 'Inane Sghir, Fès, Morocco — radio aporee / archive.org',
    license: 'Public Domain Mark 1.0',
  ),
  AdhanVoice(
    id: 'aaqib',
    arabicName: 'أذان عاقب عزيز',
    fileName: 'aaqib.mp3',
    mirrors: adhanMirrorUrls('aaqib.mp3'),
    bytes: 1448294,
    credit: 'The Adhan — Aaqib Azeez (Atcovi), Wikimedia Commons',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'beautiful',
    arabicName: 'أذان هادئ',
    fileName: 'beautiful.ogg',
    mirrors: adhanMirrorUrls('beautiful.ogg'),
    bytes: 1229032,
    credit: 'Beautiful adhan — Adam-synagda, Wikimedia Commons',
    license: 'CC0 1.0',
  ),
  AdhanVoice(
    id: 'suraihi',
    arabicName: 'أذان عبدالمجيد السريحي',
    fileName: 'suraihi.mp3',
    mirrors: adhanMirrorUrls('suraihi.mp3'),
    bytes: 1616895,
    credit: 'Abdulmajid Al-Suraihi — archive.org',
    license: 'Public Domain Mark 1.0',
  ),
];

final List<AdhanVoice> _customAdhanVoices = <AdhanVoice>[];

/// Replaces the member's custom voices in the one lookup table every player,
/// scheduler and screen uses. Called by `CustomAdhanLibrary` after loading or
/// adding/removing a voice.
void setCustomAdhanVoices(List<AdhanVoice> voices) {
  _customAdhanVoices
    ..clear()
    ..addAll(voices);
}

/// Every voice offered in the picker: built-ins first, then the member's own.
List<AdhanVoice> get allAdhanVoices => <AdhanVoice>[
  ...adhanVoices,
  ..._customAdhanVoices,
];

List<AdhanVoice> get customAdhanVoices =>
    List<AdhanVoice>.unmodifiable(_customAdhanVoices);

AdhanVoice? voiceByIdOrNull(String id) {
  for (final voice in adhanVoices) {
    if (voice.id == id) return voice;
  }
  for (final voice in _customAdhanVoices) {
    if (voice.id == id) return voice;
  }
  return null;
}

AdhanVoice voiceById(String id) => voiceByIdOrNull(id) ?? adhanVoices.first;
