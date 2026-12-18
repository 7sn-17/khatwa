# Adhan voice hosting

These five recordings are **not** bundled in the APK. The app downloads each one
once to the device from the free-mirror order below:

1. `https://cdn.jsdelivr.net/gh/7sn-17/khatwa@prayer-adhan-assets/hosting/adhan/<file>`
2. `https://cdn.statically.io/gh/7sn-17/khatwa/prayer-adhan-assets/hosting/adhan/<file>`
3. `https://raw.githubusercontent.com/7sn-17/khatwa/prayer-adhan-assets/hosting/adhan/<file>`

The `prayer-adhan-assets` branch holds a copy of this directory so the
experimental test APK can reach the files before anything is merged to `main`.
The files are immutable; when the prayer feature is merged, the app's ref can
move to `main` and this branch can be retired.

| File | Recording | Source | Licence |
|---|---|---|---|
| `makkah.ogg` | أذان مكة المكرمة | `archive.org/details/MakkahAzan-ramadan` | CC0 1.0 |
| `fajr.ogg` | أذان الفجر — الصلاة خير من النوم | `archive.org/details/28MayFajrAdhanMakkah` | CC0 1.0 |
| `egypt.mp3` | أذان مصري — عبدالناصر حرك | `archive.org/details/adhan-from-egypt-abdulnasser-harak` | Public Domain Mark 1.0 |
| `klcc.mp3` | أذان مسجد كلانتان — كوالالمبور | `archive.org/details/AzanZhurMasjidKlcc` | CC0 1.0 |
| `suraihi.mp3` | أذان عبدالمجيد السريحي | `archive.org/details/abdulmajid-al-suraihi-hayya-ala-salah-adhan-clip` | Public Domain Mark 1.0 |

CC0 and the Public Domain Mark require no attribution; the credit is still
shown in About → «المصادر والتراخيص».
