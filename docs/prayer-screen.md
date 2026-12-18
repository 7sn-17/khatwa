# Prayer screen (مواقيت الصلاة)

The second card of the «عُدّة» gateway opens the real prayer section: the
approved `khatwa-prayer-flutter` UI and pure-Dart calculation engine integrated
into `lib/features/prayer/`, with every native service behind it now real.
Back returns to «عُدّة». The adhkar card keeps its placeholder; the Mushaf card
still opens the existing Mushaf screen unchanged.

**This feature is on `feature/prayer-screen-experimental` only.** Nothing is
merged or released; the owner tests it on his device first. It adds native
plugins, permissions and assets, so the eventual release is a **full APK**, never
an OTA patch.

## Files

| Area | Path |
|---|---|
| Feature entry, exports | `lib/features/prayer/prayer.dart` |
| Controller (settings, wall clock, reschedule) | `application/prayer_controller.dart` |
| Providers, ready/activate, notification bootstrap | `application/prayer_providers.dart` |
| Notification launch gate | `application/prayer_gate.dart`, `application/prayer_launch.dart` |
| Engine + city database | `data/calc.dart`, `data/cities.dart` |
| Shared models/interfaces | `data/services.dart` |
| Persistence | `data/prayer_store.dart` |
| GPS | `data/location_service.dart` |
| Native compass | `data/compass_service.dart`, `data/prayer_device.dart` |
| Notification plan + scheduler | `data/adhan_plan.dart`, `data/adhan_scheduler.dart` |
| Adhan voices, player, downloads | `data/adhan_voices.dart`, `data/adhan_player.dart`, `data/voice_store.dart` |
| IANA/DST + location wall clock | `data/time_zone.dart` |
| Travel refresh (WorkManager) | `data/travel_service.dart` |
| UI, theme, adhan screen | `presentation/` |
| Android generator | `tool/patch_android_release.py` |

The package's files were copied with repo conventions only: `package:material_ui`
imports, absolute `package:khatwa/...` imports, the app's bundled font and theme
extensions kept around the prayer palette, and the liquid-glass bar's
`BackdropFilter` replaced by a translucent bar (the app draws no blur layers
anywhere — see `AGENTS.md`). Behaviour and layout are otherwise unchanged.

## Routing and the location question

- `PrayerEntryScreen` loads the controller, saves the defaults the first time
  (this is when alarms are first armed), then opens `PrayerScreen`.
- On entering, a one-time Arabic rationale explains that coordinates are used
  **on the device only**. «استخدام موقعي» requests the OS permission; a refusal
  (or location being unavailable) goes **straight to the city picker**, never to
  a dead end or silently wrong times. «اختيار المدينة يدوياً» (or closing the
  window) opens the same picker.
- The picker is `PrayerLocationScreen`; choosing a city auto-selects its
  country's method and the Syria/Lebanon precaution defaults (MWL, Dhuhr +1,
  Maghrib +2).
- `QiblaScreen`, settings sub-screens and the adhan screen are wrapped in the
  same prayer theme when pushed.

## Native wiring (every `TODO(opencode)` is gone)

| Service | Implementation |
|---|---|
| GPS | `geolocator`: permission only from the prayer section; exact coordinates; display label resolved **offline** from the bundled city list (`nearestCity`), so coordinates never leave the phone. Denied/disabled/timeout → `null` → city picker. |
| Compass | Native Android EventChannel: rotation-vector sensor, `GeomagneticField` declination (WMM) for true north, accuracy mapped for the calibration hint. Smoothing in Dart. No sensor → `null`; the UI shows the fixed bearing honestly. |
| Exact alarms | `flutter_local_notifications`, ten days planned ahead, rolled forward on every open. Exact when granted, inexact with a clear status otherwise. Dated one-shots with stable ids; stale ids cancelled exactly. Boot/app-update restore is the plugin's receivers. Per-prayer mode and bell respected; pre-adhan, iqama, Friday and special Fajr alarms real. |
| Adhan audio | `just_audio` (same media service as the recitation): full-screen intent opens `PrayerAdhanScreen`, which pauses any recitation, plays the chosen voice, holds a partial wake lock, vibrates when enabled, and offers stop / snooze 5 minutes. A voice that is not downloaded falls back to the bundled Makkah recording, so the alarm is never silent. |
| Silent during prayer | Native `AudioManager`: saves the previous ringer mode, switches to silent/vibrate, and a native AlarmManager receiver restores it after the chosen duration — only if the member has not changed the mode meanwhile (an interruption is never overwritten). |
| Persistence | `RepoPrayerStore` over the app's existing `SharedPreferences`; settings, صلاتي tracking (bounded to 400 days) and the GPS-prompt flag. No Supabase table or query. |
| Travel refresh | `workmanager` periodic task (hourly at most) behind the explicit opt-in **and** «all the time» location. It compares the latest fix with the stored position and, past 20 km, updates the coordinates, recalculates and reschedules — without opening the app. With the opt-in off, times refresh on app open. |
| Timezone/DST | `timezone` package with the city's IANA zone and the **date's** offset (London +1 July / 0 January); GPS mode uses the device zone. Comparisons use the location's wall clock, so travel and DST are correct. |
| Battery exemption | Native `PowerManager` check + the system request dialog; status row in Settings → الأذونات. |

## Permissions added (and why)

| Permission | Why |
|---|---|
| `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION` | city-level prayer times in GPS mode; requested only in the prayer section |
| `ACCESS_BACKGROUND_LOCATION` | only behind the travel opt-in; never requested silently |
| `USE_FULL_SCREEN_INTENT` | the full-screen adhan alarm |
| `MODIFY_AUDIO_SETTINGS` | silent-during-prayer ringer switch/restore |
| (`SCHEDULE_EXACT_ALARM`, `RECEIVE_BOOT_COMPLETED`, `POST_NOTIFICATIONS`, `WAKE_LOCK`, `VIBRATE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` already existed for reminders/recitation) | exact alarms, reboot restore, permission, wake lock, vibration, adhan/recitation foreground playback |

`RECEIVE_BOOT_COMPLETED` and the notification plugin's boot/package-replaced
receiver re-arm scheduled alarms after a reboot or app update. A **force-stop**
clears Android alarms; that is an OS limit — the app re-arms on its next open.

## Adhan recordings (verified 2026-12-18)

| Voice | Source / item | Licence | Delivery |
|---|---|---|---|
| أذان مكة المكرمة | `archive.org/details/MakkahAzan-ramadan` | CC0 1.0 | bundled (Ogg, 1.17 MB) |
| أذان الفجر — الصلاة خير من النوم | `archive.org/details/28MayFajrAdhanMakkah` | CC0 1.0 | bundled (Ogg, 3.24 MB) |
| أذان مصري — عبدالناصر حرك | `archive.org/details/adhan-from-egypt-abdulnasser-harak` | Public Domain Mark 1.0 | download once (MP3, 4.32 MB) |
| أذان مسجد كلانتان — كوالالمبور | `archive.org/details/AzanZhurMasjidKlcc` | CC0 1.0 | download once (MP3, 1.87 MB) |
| أذان عبدالمجيد السريحي | `archive.org/details/abdulmajid-al-suraihi-hayya-ala-salah-adhan-clip` | Public Domain Mark 1.0 | download once (MP3, 1.62 MB) |

No attribution is legally required for CC0/Public Domain Mark; the credit is
recorded anyway in About → «المصادر والتراخيص». Downloads are written `.part`
first and resumed with an HTTP `Range`; a transfer is complete only when every
byte the response promised arrived. They never block the core feature.

## Hero images — licence STOP-GATE

The four files are the owner's, placed verbatim:

| File | Metadata / finding |
|---|---|
| `hero_dawn.jpg` | 1080×1350, **visible partial © mark at the right edge**, no usable metadata. Source/licence **unverified**. |
| `hero_day.jpg` | 1080×720, XMP creator **Sarath Raj** (`pexels.com/@sarathraj`); multiple published uses credit “Sarath Raj / Pexels”. Pexels' Free License permits app use, but the exact photo page was not reachable (Pexels blocks the checkout) so this is **probable, not proven**. |
| `hero_sunset.jpg` | 1125×750, no metadata. **Unverified.** |
| `hero_night.jpg` | 1125×750, no metadata. **Unverified.** |

**Do not ship these unverified.** As instructed, none was replaced or redrawn.
Before any release the owner must either prove the licence for each file or
approve licence-clear replacements. Candidates that are explicitly free (Pexels
Licence) and visually close, for the owner's approval — **not** used yet:

- sunset: `pexels.com/photo/mosque-with-minarets-at-dusk-14930017` (Oktay Köseoğlu)
- dawn/dusk reflection: `pexels.com/photo/sheikh-zayed-grand-mosque-in-the-evening-27644722` (Horacio Lander)
- day domes: `pexels.com/photo/sheikh-zayed-grand-mosque-in-abu-dhabi-15594914` (Muhammad Asad Ullah Khalid)
- night: `pexels.com/photo/mosque-reflection-in-water-on-sunset-19085900` (Gizem Çelebi)

## Hijri

The tabular (Kuwaiti) conversion is kept. It can differ one day from Umm al-Qura
around month starts (on 2026-12-18 it reads ٨ رجب ١٤٤٨ while the official
calendar reads ٩). When a sighting-based calendar is adopted, pass it to both the
prayer screen and the «عُدّة» pill so they agree.

## Tests

- All 17 package tests are kept: exact Aladhan values (Makkah/Cairo), Istanbul
  within a minute, owner-verified Maarrat Misrin (6:06 / 12:31 / 3:04 / 5:23 /
  6:48), Hanafi Asr, Ramadan Isha, high latitude, country mapping, qibla, city
  search, tracking/streak, and the light/dark/1.3× widget tests.
- Added: the ten-day notification plan (no past instants, at least seven days,
  silent/bell-off suppression, reminders/Friday/Fajr, stable unique ids),
  store round-trip and tracking bound, London DST (summer/winter), GPS-vs-city
  offset resolution, and controller permission/reschedule behaviour.
- No real notifications are posted by tests.

## Experimental build and size

- Branch `feature/prayer-screen-experimental`, draft PR #59 against `main`.
- A test APK was built from the throwaway branch `test/prayer-preview-apk`
  (the feature branch itself keeps `version: 1.1.0+15`; the preview branch
  carries only a temporary `+9001` build number so Android accepts it as a
  newer install and `flutter_patcher` does not collide with the archived
  `+15` baseline): run **50306703962**, workflow `ci.yml`,
  `test_build=true`. It built and signed **both** APKs and published nothing.
  Download the run's artifact `khatwa-v1.1.0` (50.5 MB zipped), then install
  `release-assets/Khatwa.apk` on a 64-bit phone or
  `release-assets/Khatwa-armeabi-v7a.apk` on a 32-bit one with
  `adb install -r`, or copy the APK to the phone and tap it. Because the
  preview uses build number 9001, it installs over the released 1.1.0 without
  uninstalling and keeps the app's local data.
- Actual preview APK sizes: **arm64 `Khatwa.apk` 40,301,762 B (≈38.4 MiB)** and
  **arm32 `Khatwa-armeabi-v7a.apk` 38,298,744 B (≈36.5 MiB)**. The previous
  released 1.1.0 arm64 APK is 34,610,717 B, so this feature adds **≈5.4 MiB
  (+16%)** to the 64-bit APK. Of that, the bundled assets are hero images
  **429,831 B ≈ 0.41 MiB** and adhan **4,407,697 B ≈ 4.20 MiB** (Ogg Vorbis);
  the rest is the geolocator/workmanager native code. Downloadable voices are
  not in the APK.
- The preview build's OTA host check passed (`PATCH_NO_CHANGES` on its own
  build); nothing was published, patched or mirrored.

## Decisions still needed

1. **Hero-image licences** (stop-gate above): prove them or approve replacements.
2. The «عُدّة» Vecteezy icons are still Pro-licensed (see
   `docs/udda-gateway.md`); they must be resolved before the same release.
3. Whether to bundle the Fajr voice (3.24 MB) or make it downloadable; current
   APK includes it so the special Fajr alarm works offline out of the box.

## Remaining work, in priority order

1. Resolve the hero-image licences and the «عُدّة» icon licences.
2. Owner device test: location flow, adhan closed/screen-off, reboot, compass,
   travel, dark/large font, city search.
3. Add a dedicated native timezone-change receiver that enqueues the background
   refresh immediately (today the hourly travel task and app resume cover it;
   without the travel opt-in a timezone change is applied on the next open).
4. Verify full-screen intent behaviour on the owner's Android version (some OEMs
   revoke it); if it is withheld, the notification still opens the adhan screen
   when tapped but audio starts only then.
5. Consider a small Umm al-Qura swap (kept tabular as fallback) if the owner
   wants the civil calendar exactly.