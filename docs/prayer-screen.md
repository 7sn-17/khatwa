# Prayer screen (مواقيت الصلاة)

The second card of the «عُدّة» gateway opens the real prayer section: the
approved `khatwa-prayer-flutter` UI and pure-Dart calculation engine integrated
into `lib/features/prayer/`, with every native service behind it now real.
Back returns to «عُدّة». The adhkar card now opens the real adhkar landing
(`docs/adhkar-screen.md`); the Mushaf card still opens the existing Mushaf
screen unchanged.

**This feature ships in Khatwa 1.2.0 on `release/v1.2.0` (draft PR #61).**
Nothing is merged or released until the owner tests the preview APK and
approves. It adds native plugins and permissions, so the release is a **full
APK**, never an OTA patch.

## Files

| Area | Path |
|---|---|
| Feature entry, exports | `lib/features/prayer/prayer.dart` |
| Controller (settings, wall clock, reschedule, timezone event) | `application/prayer_controller.dart` |
| Providers, ready/activate, notification bootstrap, voice downloads | `application/prayer_providers.dart` |
| Notification launch gate | `application/prayer_gate.dart`, `application/prayer_launch.dart` |
| Engine + city database | `data/calc.dart`, `data/cities.dart` |
| Shared models/interfaces | `data/services.dart` |
| Persistence | `data/prayer_store.dart` |
| GPS | `data/location_service.dart` |
| Notification plan + scheduler + fallback channel | `data/adhan_plan.dart`, `data/adhan_scheduler.dart` |
| Adhan voices, player, download state machine | `data/adhan_voices.dart`, `data/adhan_player.dart`, `data/voice_store.dart` |
| IANA/DST + location wall clock | `data/time_zone.dart` |
| Travel + timezone background refresh (WorkManager) | `data/travel_service.dart` |
| UI, theme, adhan screen | `presentation/` |
| Android generator (permissions, receivers, channels, fallback alarm) | `tool/patch_android_release.py` |
| Hosted voice files + licence record | `hosting/adhan/` (mirror branch `prayer-adhan-assets`) |
| Bundled hero images | `assets/prayer/hero_{dawn,day,sunset,night}.jpg` |

The package's files were copied with repo conventions only: `package:material_ui`
imports, absolute `package:khatwa/...` imports, the app's bundled font and theme
extensions kept around the prayer palette, and the liquid-glass bar's
`BackdropFilter` replaced by a translucent bar (the app draws no blur layers
anywhere — see `AGENTS.md`). Behaviour and layout are otherwise unchanged.

## Routing and the location question

- `PrayerEntryScreen` loads the controller, saves the defaults the first time
  (this is when alarms are first armed), then opens `PrayerScreen`. It also
  starts the background adhan-voice download queue (never blocking the screen).
- On entering, a one-time Arabic rationale explains that coordinates are used
  **on the device only**. «استخدام موقعي» requests the OS permission; a refusal
  (or location being unavailable) goes **straight to the city picker**, never to
  a dead end or silently wrong times. «اختيار المدينة يدوياً» (or closing the
  window) opens the same picker.
- The picker is `PrayerLocationScreen`; choosing a city auto-selects its
  country's method and the Syria/Lebanon precaution defaults (MWL, Dhuhr +1,
  Maghrib +2).
- Settings sub-screens and the adhan screen are wrapped in the same prayer
  theme when pushed.

## Native wiring (every `TODO(opencode)` is gone)

| Service | Implementation |
|---|---|
| GPS | `geolocator`: permission only from the prayer section; exact coordinates; display label resolved **offline** from the bundled city list (`nearestCity`), so coordinates never leave the phone. Denied/disabled/timeout → `null` → city picker. |
| Exact alarms | `flutter_local_notifications`, ten days planned ahead, rolled forward on every open. Exact when granted, inexact with a clear status otherwise. Dated one-shots with stable ids; stale ids cancelled exactly (`staleAdhanIds`). Boot/app-update restore is the plugin's receivers. Per-prayer mode and bell respected; pre-adhan, iqama, Friday and special Fajr alarms real. |
| Timezone / clock change | Native `PrayerTimezoneReceiver` for `TIMEZONE_CHANGED`, `TIME_CHANGED` and `DATE_CHANGED`: while the app is alive it signals Dart immediately (`khatwa/prayer_timezone`), and it always enqueues a one-off WorkManager task (`khatwa.prayer.timezone`) that reloads settings and reschedules in the background — never waiting for the hourly travel worker or app open. Re-posts the same stable ids and cancels only stale ones, so no duplicate alarm remains. |
| Adhan audio | Native Media3 `MediaSessionService`/ExoPlayer (`KhatwaPlayback.kt`, same media session as the recitation): full-screen intent opens `PrayerAdhanScreen`, which pauses any recitation, plays the chosen voice, holds a partial wake lock, vibrates when enabled, and offers stop / snooze 5 minutes. **No audio is bundled.** All five voices download once to the device on the first prayer-screen open (default voice first, sequential, in the background), resumable with HTTP `Range`, from jsDelivr → Statically → GitHub raw. Stored files are never downloaded again; choosing an undownloaded voice starts its download with progress in its own row. Until a voice is stored, the notification uses the dedicated «صوت النظام» channel (Android's default alarm sound) and the full-screen screen plays Android's default alarm ringtone — the alarm is never silent. |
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

## Hero images (bundled, licence-clear)

All four were replaced on the owner's instruction (2026-12-18) with Pexels
photos under the **Pexels License** (free to use, modify and bundle in apps; no
attribution required). Each was downloaded from Pexels' CDN at 1400×875,
`auto=compress`, quality 75 — optimised for the 300dp-tall hero without visible
quality loss. Total **494,292 B ≈ 0.47 MiB** (previously 429,831 B).

| File | Photo / photographer | Source page | Licence | Size |
|---|---|---|---|---|
| `hero_dawn.jpg` | «Sultan Ahmed Mosque at Dawn in Istanbul» — Konevi | `pexels.com/photo/sultan-ahmed-mosque-at-dawn-in-istanbul-38065252/` | Pexels License | 117,447 B |
| `hero_day.jpg` | «Photo Of Mosque During Daytime» — Pavlo Luchkovski | `pexels.com/photo/photo-of-mosque-during-daytime-337904/` | Pexels License | 136,056 B |
| `hero_sunset.jpg` | «Blue Mosque at Sunset, Istanbul, Turkey» — Soner Arkan | `pexels.com/photo/blue-mosque-at-sunset-istanbul-turkey-13337127/` | Pexels License | 131,716 B |
| `hero_night.jpg` | «The Moon Behind a Mosque» — Yasir Gürbüz | `pexels.com/photo/the-moon-behind-a-mosque-13592039/` | Pexels License | 109,073 B |

The previous images (one with a visible partial © mark, the others without
usable provenance) are no longer in the app. The source and licence are also
shown in About → «المصادر والتراخيص» → «صور الواجهة».

## Adhan recordings (verified 2026-12-18; all downloaded once)

| Voice | Source / item | Licence | Delivery |
|---|---|---|---|
| أذان مكة المكرمة | `archive.org/details/MakkahAzan-ramadan` | CC0 1.0 | download once (`makkah.ogg`, 1.17 MB) |
| أذان الفجر — الصلاة خير من النوم | `archive.org/details/28MayFajrAdhanMakkah` | CC0 1.0 | download once (`fajr.ogg`, 3.24 MB) |
| أذان مصري — عبدالناصر حرك | `archive.org/details/adhan-from-egypt-abdulnasser-harak` | Public Domain Mark 1.0 | download once (`egypt.mp3`, 4.32 MB) |
| أذان مسجد كلانتان — كوالالمبور | `archive.org/details/AzanZhurMasjidKlcc` | CC0 1.0 | download once (`klcc.mp3`, 1.87 MB) |
| أذان عبدالمجيد السريحي | `archive.org/details/abdulmajid-al-suraihi-hayya-ala-salah-adhan-clip` | Public Domain Mark 1.0 | download once (`suraihi.mp3`, 1.62 MB) |

**Nothing is bundled in the APK** (`assets/prayer/` contains only the four hero
images; the two old Ogg files were removed). The recordings live under
`hosting/adhan/` and are served from the `prayer-adhan-assets` branch through
three free mirrors in order: jsDelivr, Statically, GitHub raw (`adhan_voices.dart`
→ `adhanMirrorUrls`). The branch holds a copy of `hosting/adhan/` so the
experimental test APK can download before anything is merged; after a merge the
ref can move to `main`. See `hosting/adhan/README.md`.

The download state machine is `AdhanVoiceDownloads` (`voice_store.dart`):
`notStarted → downloading → stored` (or `failed`, retried on the next open).
The first prayer-screen open queues the whole library in the background, current
voices first; stored files are never re-downloaded. A transfer writes
`<file>.part`, keeps it on interruption, resumes with an HTTP `Range`, and
rotates through the mirror tiers; a 200 to a ranged request restarts that file,
and a 416 deletes the unusable part. Progress is shown only in the voice's own
settings row. Until a voice is stored, the alarm notification uses the
`prayer_adhan_fallback` channel (default system alarm sound) and the full-screen
screen loops Android's default alarm ringtone; once a chosen voice is stored the
scheduler is rescheduled to the silent adhan channel and the voice plays.
CC0/Public Domain Mark require no attribution; the credit is shown in About →
«المصادر والتراخيص».

## «عُدّة» icons — owner decision

The three 3D gateway icons stay **unchanged** (owner decision, 2026-12-18: keep
as they are, do not replace). The licence record remains in
`docs/udda-gateway.md`.

## Hijri

The tabular (Kuwaiti) conversion is kept. It can differ one day from Umm al-Qura
around month starts (on 2026-12-18 it reads ٨ رجب ١٤٤٨ while the official
calendar reads ٩). When a sighting-based calendar is adopted, pass it to both the
prayer screen and the «عُدّة» pill so they agree.

## Tests

- All 17 package tests are kept: exact Aladhan values (Makkah/Cairo), Istanbul
  within a minute, owner-verified Maarrat Misrin (6:06 / 12:31 / 3:04 / 5:23 /
  6:48), Hanafi Asr, Ramadan Isha, high latitude, country mapping, city search,
  tracking/streak, and the light/dark/1.3× widget tests.
- Added: the ten-day notification plan (no past instants, at least seven days,
  silent/bell-off suppression, reminders/Friday/Fajr, stable unique ids, stale
  ids after rollover), store round-trip and tracking bound, London DST
  (summer/winter), GPS-vs-city offset resolution, and controller
  permission/reschedule behaviour.
- Voice downloads: `notStarted → downloading → stored` with progress states,
  stored voices never requested again (including a fresh manager on next open),
  resume after a dropped connection with HTTP `Range` from the `.part`, and
  fallback-sound selection before/after download.
- Timezone: the background refresh reschedules stored settings once (and does
  nothing with no saved settings), the in-app timezone event reschedules
  immediately, a zone change re-posts the same stable ids without duplicates,
  and a day rollover cancels yesterday's stale ids.
- No real notifications are posted by tests.
- CI on `release/v1.2.0` (2026-12-18): `flutter analyze` clean, **581 tests
  passed**, isolated SQL suites green (245 checks).

## Release candidate and size

- Branch `release/v1.2.0`, draft PR #61 against `main`; version
  `1.2.0+16` (full APK, never an OTA patch).
- Preview APKs are built from this branch with `test_build=true` (both
  architectures, signed, uploaded as run artifacts, nothing published). The
  owner installs them over 1.1.0; the release only happens after approval.
- Bundled prayer additions: four hero images **494,292 B ≈ 0.47 MiB**; adhan
  audio adds **0 B** to the APK (downloaded once to the device). The adhkar
  section adds its own artwork/content (2.83 MB, owner-approved) and is not
  compressed or resized. Native plugin code (geolocator/workmanager) is the
  remainder of the size difference against released 1.1.0.

## Remaining work, in priority order

1. Owner device test: hero images offline, voice downloads/resume/fallback,
   timezone change, location flow, adhan closed/screen-off, reboot, travel,
   dark/large font, city search.
2. Verify full-screen intent behaviour on the owner's Android version (some OEMs
   revoke it); if it is withheld, the notification still opens the adhan screen
   when tapped but audio starts only then.
3. Consider a small Umm al-Qura swap (kept tabular as fallback) if the owner
   wants the civil calendar exactly.
4. Wrong-device-clock behaviour remains an honest OS limit (prayer times follow
   the phone clock).

## 1.2.1 polish (2026-12-18)

* **Theme:** `PrayerTheme` now only fixes RTL; it installs no palette.
  `PrayerColors` and the cream/paper theme functions are gone. Every surface,
  card, text, accent and control reads `KhatwaTokens.of(context)`; hero photos
  keep only a `KhatwaTokens.dark` scrim. `prayerLightTheme()` / `prayerDarkTheme()`
  are aliases to `AppTheme.light` / `AppTheme.dark` for tests.
* **Qibla:** later removed completely in 1.3.2; no entry, route, string or
  compass code remains.
* **Two tabs:** the shell is المواقيت | صلاتي only; تدبّر, its copy and its
  carousel are deleted. صلاتي animates a completed prayer (pop/ring/check) and
  animates the top ring and count.
* **Permissions:** «الأذونات» in adhan settings is an inline `AnimatedSize`
  accordion on the same route (notification, exact alarm, battery), re-reading
  status on resume; no `_PermissionsScreen` route exists.
* **Cities:** the location screen lists **all 499** bundled cities, grouped by
  country and scrollable, with search filtering the full list; the GPS button
  and search field stay pinned above the list.
* **Voices:** ten recordings (added Doha Fajr, Doha Dhuhr, Fes, Aaqib Azeez,
  Beautiful adhan). Every row has play/pause preview; only one preview plays,
  tapping again stops it, and leaving the screen stops it. Selecting a
  downloading voice starts it immediately without restarting an active
  transfer. Files live in `hosting/adhan/` (also on `prayer-adhan-assets`);
  every listed URL answered `200`; MP3s skip Statically because it answers
  `403` for them.
* **Playback notification:** `JustAudioBackground.init` now names the channel
  «التلاوة والأذان», sets the notification colour, uses `drawable/ic_notification`
  and keeps media-session controls (play/pause/stop) for previews and recitation;
  media items carry title/artist/album «خطوة».
* **Performance:** hero/card images decode at bounded widths/heights
  (`cacheWidth`/`cacheHeight`) and are precached after the first frame on the
  prayer, adhkar landing and reading screens.

## 1.3.0 — adhan takeover, custom voices, prayer widgets (2026-12-19)

* **Full-screen adhan:** Android's `USE_FULL_SCREEN_INTENT` permission is now
  checked/requested from Settings → الأذان والتنبيهات → الأذونات → «شاشة الأذان
  الكاملة» (`Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT` on Android 14+).
  `MainActivity` is declared `showWhenLocked`, `turnScreenOn` and `singleTop`;
  `PrayerAdhanScreen` also calls `enterAdhanWindow` (show when locked + turn
  screen on + keep screen on) and holds a partial wake lock while playing.
  `PrayerAdhanScreen` was redesigned: full-bleed time-of-day hero photo, prayer
  name/time prominent, live clock, live iqama countdown when that prayer has an
  iqama, next-prayer countdown otherwise, stop/snooze actions, and a visible
  notice if a custom file falls back to the system alarm. If full-screen
  permission is withheld the scheduler posts a **heads-up fallback** on the
  `prayer_adhan_fallback` channel with Android's alarm sound plus «إيقاف» and
  «تأجيل ٥ دقائق» actions (never silent, never a silent notification).
* **Three modes:** every prayer row shows a compact `أذان / تنبيه / بدون`
  selector (popup) and persists `notifyModes` + `bellEnabled`. `أذان` is the
  only mode that can open full-screen and use Fajr's own voice; `تنبيه` is a
  notification only; `بدون` schedules nothing. Per-prayer iqama minutes live in
  `iqamaMinutes` (legacy global `iqamaReminderMinutes` is read as a fallback).
  The Iqama screen edits each prayer separately.
* **Custom voices:** `CustomAdhanLibrary` stores metadata in
  `khatwa.prayer.custom_voices.v1`; native `PrayerNativeExtras` copies a picked
  MP3 (Storage Access Framework) or records AAC `.m4a` with `MediaRecorder`
  into private `filesDir/adhan_custom/` (microphone rationale first, max 120 s,
  record/pause/resume/stop/preview/re-record). Files are never uploaded. Every
  built-in and custom voice has separate «الفجر» and «باقي الصلوات» assignment
  chips. Deleting a custom voice falls back to `fajr`/`makkah`; a missing or
  corrupt file emits a visible notice and plays Android's system alarm instead
  of silence. Built-in downloads now expose pause/resume/cancel controls
  (`.part` kept for pause, removed for cancel).
* **Media notification:** `JustAudioBackground.init` uses the fresh channel
  `khatwa_playback` (so an old disabled/low channel cannot hide it),
  `androidStopForegroundOnPause: false`, the app notification icon/colour and
  ongoing=false; playback calls `ensureNotificationPermission` (native
  `POST_NOTIFICATIONS` request as a second chance) before starting. Recitation
  and adhan previews both carry `MediaItem` title/artist/album «خطوة» and are
  controlled by the same media service/notification. (Device verification is
  in the owner's manual list.)
* **Home-screen widgets:** native `KhatwaWidgets.kt` adds **12 providers**
  (4 families × small/medium/large): `circular` (ring + prayer/countdown),
  `gridImage` (time-of-day hero photo behind the grid), `grid` (clean
  typographic grid) and `list` (elegant day rows). They are real
  `AppWidgetProvider`s backed by `RemoteViews`, with bundled Amiri/IBM Plex
  font resources, configurable ring/background colours + opacity, a live
  `Chronometer` countdown (no per-second Dart wakeups), iqama countdown when
  configured (then rolls to next prayer), and tap-to-open-prayer. Dart writes a
  self-contained 32-day schedule to SharedPreferences (`PrayerWidgetService`);
  native reads the same snapshot, schedules an `AlarmManager` tick at every
  prayer/iqama boundary (and a boot/package/timezone/date/locale receiver),
  and falls back to the last correct snapshot when unavailable. The top bar's
  compass button was replaced by `أدوات الصلاة` (`widgets_gallery.dart`); it
  now offers live preview, family/size/colour/opacity customisation, per-widget
  config and `requestPinAppWidget` with unsupported-launcher guidance. The old
  qibla row was removed in 1.3.2.
  The native extras live in `tool/android_assets/` and are copied by
  `tool/patch_android_release.py`; `RECORD_AUDIO` and widget receivers are
  added to the generated manifest.
* **Tests:** `prayer_modes_test.dart` (three modes/Fajr voice/iqama),
  `widget_snapshot_test.dart` (same engine, offsets, per-prayer iqama, config),
  `custom_voice_test.dart` (register/persist/fallback), plus the adhkar cleanup
  suite (`adhkar_content_cleanup_test.dart`).

## 1.3.1 — media notification root-cause fix + first-run full-screen permission

* Replaced the single-player `just_audio_background` proxy with direct
  `audio_service: 0.18.19` and one shared `KhatwaAudioHandler`/`AudioPlayer`
  (`lib/core/media/audio_playback.dart`). The notification title is
  `سورة … · آية …` + reciter label; play/pause/stop work from the shade, lock
  screen and media panel; previews clear on completion; `onTaskRemoved` clears
  on swipe-away. Native `PrayerNativeExtras` pre-creates
  `khatwa_playback_v2` at DEFAULT importance/public visibility so Samsung One
  UI cannot hide it as a silent channel. Full audit and device steps:
  `docs/media-notification-audit.md`.
* First prayer entry now shows one combined **أذونات مواقيت الصلاة** card:
  notifications, exact alarms, location, and **تنبيهات الشاشة الكاملة** with
  «حتى يظهر الأذان على شاشتك وقت الصلاة» and a direct system-settings button.
  The state and enable row remain in Settings → الأذونات; a declined
  full-screen permission is gently reminded at most once on a later entry.
  Store flags: `permissions_prompt_seen`, `fullscreen_retry_seen`.
* Theme contrast fix: the seeded color scheme keeps a light `onPrimary` on the
  brand emerald in both themes, so filled/primary buttons are never dark-green
  on dark-green.


## 1.3.2 — real-device follow-up fixes (2026-12-19)

* **Prayer mode:** the pill/written «أذان/تنبيه» selector is deleted. Rows are
  the old design again: prayer icon, name, time, then one icon-only button
  beside the time. Tapping cycles **أذان → تنبيه → بدون → أذان** with a distinct
  icon per mode; the tooltip states the mode, no text sits beside the icon and
  nothing is under the prayer name.
* **Circular widget:** fully transparent background (no panel/card/backdrop);
  a large ring fills the square widget; countdown at the top inside, prayer
  name in the middle, time below, iqama countdown in the same layout after
  adhan. Nothing is drawn outside the circle. Per-instance appearance is saved
  natively per widget id (`widget_config_<id>`); editing one placed widget in
  the gallery changes only that widget. A new **«الصلاة القادمة» (minimal)**
  family joins the gallery at small/medium/large with a matching preview.
  Native providers: 5 families × 3 sizes = 15.
* **Media notification:** replaced the audio_service/just_audio stack with a
  native Media3 `MediaSessionService` + ExoPlayer (`KhatwaPlayback.kt`),
  DEFAULT-importance public channel, play/pause + stop actions, per-ayah
  metadata, task-removal cleanup. Details in
  `docs/media-notification-audit.md`.
* **Qibla removed completely:** settings row, screen, routes, strings, compass
  service/controller plumbing, native sensor channel, tests, docs and visual
  screenshot capture are gone.
* **Wording:** صلاتي header now reads «صليت في المسجد ${prayed.length} من 5».
* **Screenshots:** CI visual harness now captures prayer times, صلاتي,
  prayer settings and the widgets gallery in light + dark. Real home-screen
  widget and device notification screenshots cannot be produced in this
  checkout (no Android SDK/device); they are in Hassan's manual list.
