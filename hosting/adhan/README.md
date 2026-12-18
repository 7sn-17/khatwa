# Adhan voice hosting

These recordings are **not** bundled in the APK. The app downloads each one
once to the device from the free-mirror order below:

1. `https://cdn.jsdelivr.net/gh/7sn-17/khatwa@prayer-adhan-assets/hosting/adhan/<file>`
2. `https://cdn.statically.io/gh/7sn-17/khatwa/prayer-adhan-assets/hosting/adhan/<file>`
   (Ogg files only — it answers `403` for the MP3s, so the app does not list it
   for them)
3. `https://raw.githubusercontent.com/7sn-17/khatwa/prayer-adhan-assets/hosting/adhan/<file>`

The `prayer-adhan-assets` branch holds a copy of this directory so the preview
APK can reach the files before the release branch is merged. The files are
immutable; after merge, the app's ref can move to `main` and this branch can be
retired. Every URL the app actually lists was checked on 2026-12-18 and
answered `200`.

| File | Recording | Source | Licence |
|---|---|---|---|
| `makkah.ogg` | أذان مكة المكرمة | `archive.org/details/MakkahAzan-ramadan` | CC0 1.0 |
| `fajr.ogg` | أذان الفجر — الصلاة خير من النوم | `archive.org/details/28MayFajrAdhanMakkah` | CC0 1.0 |
| `egypt.mp3` | أذان مصري — عبدالناصر حرك | `archive.org/details/adhan-from-egypt-abdulnasser-harak` | Public Domain Mark 1.0 |
| `klcc.mp3` | أذان مسجد كلانتان — كوالالمبور | `archive.org/details/AzanZhurMasjidKlcc` | CC0 1.0 |
| `suraihi.mp3` | أذان عبدالمجيد السريحي | `archive.org/details/abdulmajid-al-suraihi-hayya-ala-salah-adhan-clip` | Public Domain Mark 1.0 |
| `doha_fajr.mp3` | أذان الدوحة — الفجر | `archive.org/details/adhan.recordings.from.doha.qatar` | Public Domain Mark 1.0 |
| `doha_dhuhr.mp3` | أذان الدوحة — الظهر | `archive.org/details/adhan.recordings.from.doha.qatar` | Public Domain Mark 1.0 |
| `fes.mp3` | أذان فاس — المغرب | `archive.org/details/aporee_23335_27099` | Public Domain Mark 1.0 |
| `aaqib.mp3` | أذان عاقب عزيز | Wikimedia Commons, `The Adhan - Aaqib Azeez.mp3` | CC0 1.0 |
| `beautiful.ogg` | أذان هادئ | Wikimedia Commons, `Beautiful adhan.ogg` | CC0 1.0 |

CC0 and the Public Domain Mark require no attribution; the credit is still
shown in About → «المصادر والتراخيص».
