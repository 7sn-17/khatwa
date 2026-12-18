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
  return <String>[
    '$jsdelivr$fileName',
    '$statically$fileName',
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
    id: 'suraihi',
    arabicName: 'أذان عبدالمجيد السريحي',
    fileName: 'suraihi.mp3',
    mirrors: adhanMirrorUrls('suraihi.mp3'),
    bytes: 1616895,
    credit: 'Abdulmajid Al-Suraihi — archive.org',
    license: 'Public Domain Mark 1.0',
  ),
];

AdhanVoice voiceById(String id) =>
    adhanVoices.firstWhere((v) => v.id == id, orElse: () => adhanVoices.first);
