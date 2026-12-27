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
| Providers, ready/activate, notification bootstrap | `application/prayer_providers.dart` |
| Notification launch gate | `application/prayer_gate.dart`, `application/prayer_launch.dart` |
| Engine + city database | `data/calc.dart`, `data/cities.dart` |
| Shared models/interfaces | `data/services.dart` |
| Persistence | `data/prayer_store.dart` |
| GPS | `data/location_service.dart` |
| Notification plan + scheduler (regular notification tone) | `data/adhan_plan.dart`, `data/adhan_scheduler.dart` |
| IANA/DST + location wall clock | `data/time_zone.dart` |
| Travel + timezone background refresh (WorkManager) | `data/travel_service.dart` |
| UI, theme | `presentation/` |
| Android generator (permissions, receivers, channels, fallback alarm) | `tool/patch_android_release.py` |
| Bundled hero images | `assets/prayer/hero_{dawn,day,sunset,night}.jpg` |

The package's files were copied with repo conventions only: `package:material_ui`
imports, absolute `package:khatwa/...` imports, the app's bundled font and theme
extensions kept around the prayer palette, and the liquid-glass bar's
`BackdropFilter` replaced by a translucent bar (the app draws no blur layers
anywhere — see `AGENTS.md`). Behaviour and layout are otherwise unchanged.

## Routing and the location question

- `PrayerEntryScreen` loads the controller, saves the defaults the first time
  (this is when notifications are first armed), then opens `PrayerScreen`.
- On entering, a one-time Arabic rationale explains that coordinates are used
  **on the device only**. «استخدام موقعي» requests the OS permission; a refusal
  (or location being unavailable) goes **straight to the city picker**, never to
  a dead end or silently wrong times. «اختيار المدينة يدوياً» (or closing the
  window) opens the same picker.
- The picker is `PrayerLocationScreen`; choosing a city auto-selects its
  country's method and the Syria/Lebanon precaution defaults (MWL, Dhuhr +1,
  Maghrib +2).
- Settings sub-screens are wrapped in the same prayer theme when pushed.

## Native wiring (every `TODO(opencode)` is gone)

| Service | Implementation |
|---|---|
| GPS | `geolocator`: permission only from the prayer section; exact coordinates; display label resolved **offline** from the bundled city list (`nearestCity`), so coordinates never leave the phone. Denied/disabled/timeout → `null` → city picker. |
| Exact alarms | `flutter_local_notifications`, ten days planned ahead, rolled forward on every open. Exact when granted, inexact with a clear status otherwise. Dated one-shots with stable ids; stale ids cancelled exactly (`staleAdhanIds`). Boot/app-update restore is the plugin's receivers. Per-prayer notification mode and bell respected; pre-prayer, iqama and Friday notifications are ordinary system notifications with the regular notification tone. |
| Timezone / clock change | Native `PrayerTimezoneReceiver` for `TIMEZONE_CHANGED`, `TIME_CHANGED` and `DATE_CHANGED`: while the app is alive it signals Dart immediately (`khatwa/prayer_timezone`), and it always enqueues a one-off WorkManager task (`khatwa.prayer.timezone`) that reloads settings and reschedules in the background — never waiting for the hourly travel worker or app open. Re-posts the same stable ids and cancels only stale ones, so no duplicate alarm remains. |
| Prayer notifications | Ordinary `flutter_local_notifications` notifications on the fresh `prayer_notifications_v2` channel, `Importance.max` + sound/vibration (heads-up on existing installs too), default system notification sound. Saved settings are re-armed on the new channel at app launch. **No adhan audio, no full-screen alarm, no voice downloads or custom recordings.** |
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
| `MODIFY_AUDIO_SETTINGS` | silent-during-prayer ringer switch/restore |
| (`SCHEDULE_EXACT_ALARM`, `RECEIVE_BOOT_COMPLETED`, `POST_NOTIFICATIONS`, `WAKE_LOCK`, `VIBRATE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` already existed for reminders/recitation) | exact alarms, reboot restore, notification permission, recitation foreground playback |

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
kept for the website copy; the in-app About sources section was removed.

## Adhan audio (removed in 1.3.3)

No call-to-prayer audio, full-screen adhan screen, voice download, custom MP3
or in-app recording exists any more. Prayer times schedule ordinary system
notifications with the regular notification tone; the bell icon beside each
row toggles تنبيه / بدون. `hosting/adhan/` was deleted.

## Share today's prayer times (2026-12-26)

The top bar adds a share icon beside the widget and settings icons. It draws
today's prayer-times card offline with `PictureRecorder` (compact 1080×1180
PNG) in Khatwa's emerald/gold identity: localised today's date, Umm al-Qura
Hijri date (or tabular fallback), the member's city/location with a
location-pin mark, the five obligatory prayer times in the app's 12-hour display
in one compact gradient/border panel with the time on the left and the prayer
name flush to the right edge (no prayer glyph discs), and the smaller unified
Khatwa QR badge at the bottom (classic 29×29 square blocks with a vertical
emerald gradient, solid rounded finders, large centred app icon, no border,
wave or app name; dark palette matching the card, encoding
`https://7sn-17.github.io` with version 3-H error correction). The separate
footer icon/name lockup is gone because the badge carries the mark once. The
PNG is checked for the complete
signature + `IEND` (and read back after writing) before `SharePlus` is called
with the file alone — no caption, subject or text.
Any render/share failure shows one honest Arabic sentence and never shares a
partial image. No monthly view is added. Test: `test/features/prayer/prayer_share_test.dart`.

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
- Bundled prayer additions: four hero images **494,292 B ≈ 0.47 MiB**. The adhkar
  section adds its own artwork/content (2.83 MB, owner-approved) and is not
  compressed or resized. Native plugin code (geolocator/workmanager) is the
  remainder of the size difference against released 1.1.0.

## Remaining work, in priority order

1. Owner device test: hero images offline, timezone change, location flow,
   regular prayer notification sound, reboot, travel, dark/large font, city
   search.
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


## 1.3.3 — call-to-prayer (adhan) removed (2026-12-19)

* **Removed completely:** the full-screen adhan screen, `USE_FULL_SCREEN_INTENT`
  permission and permission row, adhan audio playback, adhan voices/downloads,
  custom MP3 import and in-app recording, voice picker/preview, adhan volume,
  full-screen/Fajr-special switches, adhan channels/actions, `hosting/adhan/`,
  and the About entry for adhan recordings. `RECORD_AUDIO` is gone from the
  manifest.
* **Prayer notifications:** regular local notifications on
  `prayer_notifications` with the system's default notification tone; no
  full-screen intent, no alarm audio, no adhan wording.
* **Bell kept:** the icon-only bell beside each prayer time remains, toggling
  between **تنبيه** (bell) and **بدون** (bell-off); no «أذان» mode remains.
  Saved `adhan` modes migrate to `notification`.
* **Unchanged from 1.3.2:** transparent circular widget + new «الصلاة القادمة»
  family, per-instance widget colours, qibla removed, «صليت في المسجد» wording,
  native Media3 recitation notification.


## 1.3.4 — widgets redesign (2026-12-19)

* **Circular widget:** transparent composition matched to Hassan's reference —
  compact sizes (105/135/175 dp), a thin white-by-default ring with a soft
  track and rounded caps, countdown inside the top (without the old «بعد»
  label that clipped), Amiri Bold prayer name centred, and a compact zero-padded
  12-hour time below. After adhan the same layout shows the iqama countdown
  when the prayer has iqama configured.
* **Per-element colours:** `PrayerWidgetConfig` now stores `ringColor`,
  `countdownColor`, `nameColor`, `timeColor`, `titleColor`,
  `backgroundColor` and `opacity`. The curated palette in
  `widget_snapshot.dart` starts with white and black, then fourteen restrained
  colours. Legacy configs fall back to their ring colour for new text elements.
  Native `KhatwaWidgets.kt` reads every field per widget id and the gallery
  saves each placed instance separately (`widget_config_<id>`).
* **All families rebuilt:** `minimal` (next-prayer card), `gridImage`
  (time-of-day photo with tint overlay), `grid` (five-prayer tiles) and
  `list` (five clean rows) share the same palette, Amiri names, Plex times,
  compact countdown, header location and next-prayer highlight. Provider min
  sizes and three layout buckets per family keep content centred and unclipped;
  `onAppWidgetOptionsChanged` re-renders on resize.
* **Gallery:** live preview in `widget_preview.dart` mirrors the native
  layouts, with dark/light wallpaper preview toggles, horizontal curated colour
  rows per element, per-instance editing (pin a new family/size starts a new
  pin), and the pin flow unchanged. Screenshot harness now captures gallery and
  home-screen-like preview boards for every family (still Flutter harness, not
  a launcher capture; real home-screen verification is manual on device).
* **Data:** snapshot adds `timeShort` per prayer and `previousIshaMs` for
  pre-Fajr progress; the 32-day schedule, iqama, offsets and app engine are
  unchanged. Version bumped to `1.3.4+22` for the preview artifact.

## 1.3.5 — eight-design widget family, app iqama (2026-12-19)

* **Design source:** the owner-approved simulation (eight designs, one visual
  language, white-on-transparent default, black on light). Implemented
  natively and in the in-app preview from the same spec; visual boards
  (dark/light/iqama) render in `test/ui/widget_verification_test.dart`
  under `KHATWA_SHOTS=1`.
* **Eight families × 3 sizes = 24 providers:** circular (transparent ring,
  countdown/label/Amiri name/time inside the central 66%), glassBar (frosted
  pill, countdown in a solid capsule), gridImage (existing hero images,
  five equal columns), grid (frosted card, Gregorian+Hijri header), arc
  (sun-path bitmap, six dots incl. sunrise from snapshot `sunriseMs`), list
  (status circles, iqama sub-row), minimal (transparent calligraphy), date
  (vocalised weekday, Gregorian + Umm al-Qura Hijri via `IslamicCalendar`).
  Existing 15 provider class names kept so placed widgets survive; the patch
  script now inserts manifest receivers per-receiver so upgrades gain the
  new nine. All type is proportional to the real widget size
  (`OPTION_APPWIDGET_MIN_WIDTH/HEIGHT`), font scale capped at 1.15×.
* **Gallery replaced:** visual grid of true previews → one short
  customisation screen (base colour, per-element rows expanding one palette
  at a time, background segmented transparent/glass/dark/light, iqama show
  toggle, size, one save/add). No light/dark preview toggles. Config gains
  `backgroundMode` + `showIqama`, saved per placed instance.
* **Iqama is app-determined:** fixed offsets Fajr 20, Dhuhr 15, Asr 15,
  Maghrib 10, Isha 15 minutes; no user editing. Widgets switch
  adhan → iqama countdown (clamped, never negative) → next prayer.
* **Notification copy:** title states the event, body adds new information
  (times/iqama), never duplicated. Hijri everywhere from the native
  Umm al-Qura calendar (`PrayerDevice.hijriLabel`), tabular only as fallback.
* Version bumped to `1.3.5+23` for the preview artifact. Not merged or
  released without the owner's device test and approval.

## 1.3.6 — widget polish, reader smoothness, media card (2026-12-19)

Owner review of the 1.3.5 verification boards: day-list rows are clean
(name + time, next prayer softly washed, no status circles/checkmarks in
preview, Kotlin or layouts); image-card shade lightened so the hero is
vivid; countdown chip pinned to the physical left corner in every family
(the header `Flexible` that centred it is gone); gallery is exactly two
columns with larger true previews; customisation grouped into calm cards
with section labels. Mushaf: neighbour pages pre-warmed (pack, font,
glyph raster) after settle, ±2 cache extent, Brotli inflate off the UI
isolate, pager subtree identical across chrome rebuilds — first swipe no
longer pays first-render cost. Recitation: the Media3 session is now
`addSession`-ed to the `MediaSessionService` (it never was — that is why
no media card ever appeared), fresh `khatwa_media_playback` channel,
prev/play-pause/next/stop card buttons, `MediaButtonReceiver` declared.
Version `1.3.6+24` preview; not merged or released without owner device
test and approval.


## 1.3.8 — widgets: preview parity, fixed surfaces, working designs (2026-12-19)

Owner review found that many home-screen widgets failed to load or showed only
text, and that the applied widget did not match the beautiful gallery preview.
Root causes and fixes:

* **Circular failed to load:** `applyBackground` called `setViewVisibility` on
  `widget_panel_border`, an id that exists in other layouts but not in the
  circular layout; RemoteViews throws on an action for a missing view, so the
  launcher showed "couldn't load widget". Every RemoteViews action now targets
  only views present in that family's layout, and each family has one layout
  (`widget_<family>.xml`) instead of three size buckets.
* **Preview ≠ home screen:** Dart serialised the selected `backgroundMode`,
  `backgroundColor` and `opacity` into config, while the preview computed
  glass/dark surfaces from fixed values; native used the saved dark
  background/opacity for every mode (so glass/light/dark looked the same), and
  `gridImage` never entered its image mode because Dart sent `dark` instead of
  `image`. The background picker is **removed**: every family has one fixed
  surface, painted natively as a bitmap with the exact radii/fills/borders the
  preview draws (glass pill, dark frosted card, transparent ring/calligraphy,
  and a hero image + gradient card for `gridImage`). `PrayerWidgetConfig` no
  longer stores size/background fields; old JSON keys are ignored.
* **Size picker removed:** eight resizable providers remain (one per family);
  the member resizes on the home screen. Each provider's `minWidth`,
  `minHeight`, `targetCellWidth` and `targetCellHeight` match its design shape
  (circle 3×3, glass bar 4×1, grid/image/arc/date 4×2, list 4×3, minimal 2×2).
* **Native geometry aligned with the preview:** circular ring radius/stroke,
  countdown/name/time ratios and label colour; glass-bar height-based sizes,
  chip padding and capsule; header title/subtitle/chip sizes and alignment;
  grid weekday in the subtitle, column highlight/highlight-ink and past-row
  alphas; arc rewritten as the preview's ellipse (six dots including sunrise,
  no sun marker); list rows with the «القادمة» tag and the iqama row as a real
  equal-height row under its prayer; minimal sizes and countdown colour; date
  sizes/alpha and the vocalised weekday strings.
* **Chip backgrounds:** the pill ImageView inside a wrap-content FrameLayout
  measured to a few pixels, so chips had no visible background; chips are now
  layout containers with a rounded shape background, tinted through the remote
  background tint on API 31+ (default white/glass colours otherwise).
* **Docs/tests:** gallery no longer shows background or size controls;
  snapshot/preview/gallery tests updated; release notes and version bumped to
  `1.3.8+26` for the preview artifact.


## 1.3.9 — widget load failure, smaller circle, glass gap, functional arc (2026-12-20)

Owner device review found that the four widgets containing a spacer still could
not be added at all: circular, gridImage, grid, and list. Root cause: those
layouts used a Space tag, which is **not** annotated @RemoteView and therefore
is rejected by the launcher when it inflates a widget layout (the same failure
as a RemoteViews action on a missing id). All spacers are now plain FrameLayout
(allowed by RemoteViews); every other layout view is an allowed layout/widget
class. Two extra safety rules were added:

* tintBackground uses only the stable View.setBackgroundColor remote method
  (no API-specific setColorStateList call); default white/glass chips keep
  their XML rounded shape, custom colours tint safely.
* render wraps rendering in a try/catch and falls back to the known-safe
  minimal layout if anything throws, so a future rendering bug can never leave
  a widget provider unloadable.

Design changes requested by the owner:

* **Circular:** smaller default footprint (2×2, min 110dp, fallback 140dp instead
  of 175dp), ring radius 0.410 (was 0.465) and stroke 0.026, content padding
  0.21 and slightly smaller type; preview and native match. Subtle text shadow
  added to transparent widgets so white text stays legible on light wallpapers.
* **Glass bar:** capsule moved left (end padding 12dp instead of 20dp, gap 20dp
  instead of 14dp, slimmer horizontal padding); native text also scales down by
  available column width so it can never run into the capsule; layout clips the
  text column. Preview spacing updated to match.
* **Arc redesigned (preview + native):** five obligatory prayers only (sunrise
  is no longer a labelled node), placed on five evenly spaced nodes inside the
  arch with labels in five equal columns underneath — no overlapping text.
  Completed prayers carry a drawn check mark in contrast ink, the next prayer
  has a halo/double ring, upcoming prayers are hollow; the base arc is a subtle
  22% track and the filled arc grows in prayer-node space (0 at Fajr, 1 at Isha)
  so completed prayers and the arc are visually distinct and functional. The
  native arc bitmap is 1080×420 with identical geometry/ratios.
* **Provider cell spans corrected** to Android's pre-12 formula
  (minWidth = 70·n − 30, minHeight = 70·m − 30) alongside
  targetCellWidth/Height: circular 2×2 (110dp), glass 4×1 (250×40dp),
  gridImage/grid/arc/date 4×2 (250×110dp), list 4×3 (250×180dp), minimal 2×2
  (110dp). The 1.3.8 sizes were too large for their intended cell spans on
  launchers that use minWidth/minHeight.
* Version bumped to 1.3.9+27; preview arc test updated for the five prayer
  labels.

## 1.3.10 — الوقت والتاريخ، الخلفيات وعجلة الألوان، والتذكير (2026-12-20)

* **التصميم التاسع «الوقت والتاريخ»:** دائرة 2×2 (بلا صورة خلفية) بقوس
  تقدّم سميك من الأعلى بحواف مستديرة فوق مسار خفيف؛ في الوسط التاريخ الهجري
  (اليوم بالأرقام العربية واسم الشهر من مصدر أم القرى نفسه)، وساعة ١٢ ساعة
  رقيقة مع ص/م، وسطر الصلاة القادمة ووقتها، والوقت المتبقي المضغوط
  («5س 29د»، و«الإقامة …» أثناء الإقامة، ولا ينزل تحت الصفر). الحجم والتنسيق
  نسبيان لحجم الأداة، مع هوامش آمنة، وتُحدَّث كل دقيقة عبر منبّه دقيق واحد
  بينما توجد أداة وقت وتاريخ مثبّتة فقط.
* **حلقات أسمك:** سمك قوس/حلقة الدائرة والتصميم الجديد تضاعف تقريباً
  (`0.026 → 0.05`) في المعاينة وفي `ringBitmap` الأصلية دون تغيير التخطيط
  أو العدّاد أو الاسم أو الوقت.
* **خلفيات لكل أداة مثبتة:** شفافة / زجاجية / صلبة داكنة / صلبة فاتحة / سائلة
  (بطاقة الصورة تحتفظ بصورتها ولا تعرض الخيار). ترسم الأصلية الخلفية مرة
  واحدة لكل حجم وتخزّنها في `LruCache` وتعيد رسمها عند تغيير الحجم فقط.
  الافتراضيات تحفظ المظهر السابق (شفافة للدائرة والمصغّر والوقت والتاريخ،
  زجاجية للشريط، داكنة للشبكة والقوس والقائمة والتاريخ)، والتبديل إلى الفاتحة
  يتبع الأسود فقط إذا كانت الألوان ما زالت افتراضية، ولا يستبدل اختياراً
  خصّصه العضو.
* **عجلة ألوان كاملة:** بجانب لوحة الألوان المختصرة لكل عنصر (بما فيها عناصر
  التصميم الجديد: التاريخ والساعة وسطر الصلاة والمتبقي) زر «عجلة الألوان»
  يفتح قرص تدرّج مع شريط إضاءة ومعاينة سداسية فورية؛ التغيير يُحفظ فوراً
  للأداة المثبتة ويُعاد رسمها، والتخصيص يبقى قابلاً للتمرير عند تكبير خط
  النظام أو على الشاشات الصغيرة.
* **تذكير بأدوات الصلاة:** بطاقة هادئة داخل «المواقيت» أثناء النظر إلى
  العدّاد، تظهر بعد ١٫٢ ثانية فقط، مرة كل ٣ أيام كحد أدنى و٣ مرات كحد أقصى
  في عمر التثبيت، ولا تظهر أبداً إذا كان أي أداة من خطوة مثبّتة؛ «لاحقاً»
  يؤجّلها بإعادة المدة، و«إضافة أداة» يفتح معرض الأدوات. الحالة على الجهاز:
  `khatwa.prayer.widget.reminder.last_shown.v1` و`shown_count.v1`.
* **بطارية وطاقة:** يتوقف مؤقّت الصلاة ذو الثانية عند انتقال التطبيق للخلفية
  ويستأنف عند العودة؛ نتائج حساب المواقيت تُخزَّن لكل يوم وتُلغى عند تغيير
  الإعدادات أو المنطقة الزمنية بدل إعادة الحساب كل ثانية؛ خدمات الأدوات تلغي
  منبّهها عند إزالة آخر أداة وتنام حتى تغيّر حقيقي بلا مراقب كل ١٥ دقيقة؛
  ومحرّك التلاوة يرسل تحديثات الموضع ٤ مرات/ثانية أثناء التشغيل فقط ويتوقف
  تماماً عند الإيقاف المؤقت.
* **اختبارات:** تحديث اختبارات الأدوات التسع، الخلفيات، عجلة الألوان،
  التذكير، حماية التخطيط والموارد، مع بقاء اختبارات Flutter/SQL في CI.

## 1.3.11 — مواد الخلفيات الحقيقية (2026-12-20)

* **تسع خلفيات بمظهر المادة لا بلون مسطّح:** شفافة، زجاجية، صلبة داكنة،
  صلبة فاتحة، سائلة، ليلية متدرجة، ذهبية، ضبابية، مموّجة. بطاقة الصورة تحتفظ
  بصورتها وتُخصَّص ألوان نصوصها فقط.
* **زجاجية:** لوح شفاف مثلّج بتدرّج ضوء من الأعلى، هالات ضوء ناعمة، حافة
  بيضاء رفيعة بلمعة علوية، ظل داخلي سفلي، وتدرّج زجاجي يقرأ زجاجاً على أي
  خلفية.
* **سائلة:** تدرّج زمردي متدفق إلى تركواز مع هالات ضوء عضوية، موجات ناعمة
  في الأسفل، لمسة ذهب خفيفة، ولمعة زجاجية علوية؛ حركة مجمّدة وهادئة بلا
  نيون.
* **جديدة:** ليلية متدرجة (أخضر داكن بتوهّج ناعم)، ذهبية (تدرّج ذهبي دافئ
  بلمعة ساتان ونص داكن افتراضياً)، ضبابية (ضباب فاتح أنعم من الزجاج للخلفيات
  الفاتحة)، مموّجة (طبقات موجات زمردية هادئة في الأسفل).
* **الداكنة والفاتحة:** سطح خطوة الأصلي (`#142520` / `#FFFFFF`) مع حدّ شعري
  وتدرّج ضوء علوي خفيف وظل داخلي، لا مستطيل مسطّح.
* **الشفافة:** بلا لوح، فقط ظل نصي خفيف تحت النصوص لتبقى مقروءة على أي
  خلفية.
* **افتراضيات الألوان:** أبيض على الشفافة/الداكنة/الزجاجية/السائلة/
  الليلية/المموّجة، وأسود على الفاتحة/الذهبية/الضبابية؛ لا تُستبدل ألوان
  اختارها العضو. الحفظ لكل أداة والعمل الفوري والبقاء بعد إعادة التشغيل أو
  التحجيم كما هو.
* **مصدر واحد للملمس:** `widget_surface.dart` (`PrayerWidgetSurfacePainter`)
  يرسم المعاينة وبطاقات اختيار الخلفية، و`KhatwaWidgets.kt`
  (`backgroundBitmap`) يرسم الطبقات نفسها إلى صورة نقطية مع dithering؛
  تُخزَّن في `surfaceCache` لكل عائلة/نوع/حجم ولا تُعاد إلا عند تغيير الحجم
  أو النوع، أبداً مع كل ثانية أو تحديث عدّاد. الأبعاد والزوايا والحواف
  مستديرة ومقصوصة بلا حواف مربعة.


## 1.3.0 — الإصدار النهائي للجميع (2026-12-20)

* **ثمانية تصاميم فقط:** أُزيل تصميم «الوقت والتاريخ» (الوقت والتاريخ
  واللون المخصص له وعناصره ومنبّه الدقيقة) بناءً على مراجعة المالك، فبقيت
  التصاميم الثمانية: الدائرة، الشريط الزجاجي، بطاقة الصورة، الشبكة، القوس،
  القائمة، المصغّر، والتاريخ — في Dart والأصلي والقائمة والقائمة الأصلية
  والمانيفست والاختبارات.
* **إصلاح حفظ الخلفيات على الشاشة الرئيسية:** القارئ الأصلي للتهيئة في
  `KhatwaWidgets.kt` كان يقبل الخلفيات القديمة فقط (`transparent/glass/
  dark/light/liquid`) ويردّ الجديدة (`night/golden/mist/waves`) إلى الخلفية
  الافتراضية للعائلة، فتبدو الأدوات وكأن خلفية واحدة ثابتة لا تتغيّر. صار
  يقبل الخلفيات التسع كلها، ويتبع اللون الافتراضي نفسه في Dart: أسود على
  الفاتحة/الضبابية/الذهبية وأبيض على البقية. تُحفظ الخلفية والألوان لكل أداة
  مثبتة على حدة وتُطبَّق فوراً.
* **أزرار الإشعار للتلاوة:** صارت تنقل آيةً واحدة إلى الأمام أو الخلف، وتُنفَّذ
  أصلياً داخل خدمة Media3 بمواقيت الآيات التي تُرسل مع التحميل، فتعمل حتى لو
  أُزيل التطبيق من المهام وأُغلقت حلقته؛ وعند حدّ السورة تُسلَّم الحركة إلى
  Dart لينتقل إلى السورة المجاورة. يمنع حارس الجيل في المتحكم تداخل الطلبات
  السريعة، وأُزيلت مهلة إعادة الآية الحالية عند زر السابق، فكل ضغطة تنتقل
  آيةً واحدة بالاتجاه الصحيح. تصميم البطاقة ونصوصها وباقي الأزرار كما هي.
* **الإصدار:** جُمعت تغييرات المعاينات 1.3.1–1.3.11 في `1.3.0+30` للجميع،
  مع ملاحظات إصدار عربية جديدة تشمل ما تغيّر منذ 1.1.0.


## 1.3.0 (+31) — استبدال الإصدار: إعادة أزرار الإشعار إلى السور (2026-12-20)

* **السور لا الآيات:** بناءً على توضيح المالك، أزرار الإشعار تعود إلى
  الانتقال بين **السور كاملة** بنفس سلوك 1.3.10، مع الإبقاء على إصلاح
  التداخل: `_navigation` يلغي الطلبات القديمة، و`_playWanted` يحفظ حالة
  التشغيل/الإيقاف، وهدف السورة يُثبَّت قبل جلب المواقيت. أُزيلت خصائص
  المواقيت الأصلية (`verseStartsMs`/`verseLabels`) التي أُضيفت في 1.3.0.


## 1.3.1 — الوقت والتاريخ يعود، التاريخ يذهب، والأشكال المستديرة (2026-12-20)

* **الأداة التاسعة:** عاد تصميم **«الوقت والتاريخ»** إلى المعرض والأصلي
  (`KhatwaWidgetTimeDate`، `widget_time_date`، عناصره الأربعة: التاريخ
  والساعة وسطر الصلاة والمتبقي) وأُزيلت أداة **«التاريخ بخط عربي»** بدلاً
  منه، بناءً على توضيح المالك. المجموع ثمانية تصاميم كما هو.
* **الأشكال المستديرة لا تتحول لمربعات:** خلفيات الشرائح البيضاوية
  (`widget_chip_bg`) صارت `ImageView` بأشكال XML مستديرة تُصبغ بـ
  `setColorFilter` و`setImageAlpha` بدل `setBackgroundColor` الذي كان
  يستبدل الشكل المستدير بمستطيل مصمت عند تغيير الخلفية أو اللون. ينطبق على
  الشريط الزجاجي وكل شرائح العدّاد، مع بقاء تلوين الأعمدة والصفوف بنفس الطريقة.
* **أول دخول للمواقيت:** يُطلب إذن الموقع من النظام فوراً، ثم تظهر بطاقة
  الأذونات الحالية التي تعرض الممنوح وغير الممنوح وتتيح بقية الإجراءات.
* **الإصدار:** `1.3.1` مع نفس ملاحظات الإصدار السابق.


## 1.3.2 — إصلاح أداة الشاشة الرئيسية بعد 1.3.1 (2026-12-20)

* **إصلاح كسر الأدوات:** التغيير في 1.3.1 الذي غلّف كبسولة العدّاد داخل
  `FrameLayout` مع `ImageView` مطابق للحجم أفسد قياس `RemoteViews` على
  الشاشة الرئيسية. أُعيدت تخطيطات الكبسولات الأصلية (`LinearLayout` بخلفية
  الشكل المستدير) كما كانت.
* **استدارة الخلفية دون كسر:** تُصبغ خلفية الكبسولة الآن عبر
  `setBackgroundTintList` مع `ColorStateList` على Android 12+ (يحافظ على
  استدارة XML)، مع رجوع لون مصمت على الإصدارات الأقدم فقط.
* **الإصدار:** `1.3.2+33` بنفس ملاحظات الإصدار السابق، بعد حذف منشوري
  1.3.0 و1.3.1.

AD

## 1.3.2 OTA — تذكير أدوات الصلاة كنافذة منبثقة (2026-12-20)

* **نافذة منبثقة بدل البطاقة السفلية:** تذكير «جرّب أدوات الصلاة على شاشتك
  الرئيسية» لم يعد بطاقةً داخل قائمة المواقيت قد يغطيها شريط التنقل؛ صار
  نافذة مركزية عبر `showKhatwaDialog` و`KhatwaDialogCard` بزرّي «إضافة
  أداة» و«لاحقاً» ومع زر إغلاق.
* **نفس القواعد الهادئة:** يظهر بعد ١٫٢ ثانية، مرة كل ٣ أيام كحد أدنى و٣
  مرات كحد أقصى، ولا يظهر إذا كانت أي أداة من «خطوة» مثبتة. «إضافة أداة»
  يفتح معرض الأدوات، و«لاحقاً» (أو النقر خارج النافذة) يؤجّل التذكير.
* **الحالة على الجهاز:** `khatwa.prayer.widget.reminder.last_shown.v1`
  و`shown_count.v1` كما هي.

## 2026-12-20 — إزالة سطر «الإقامة» من شاشة المواقيت

* أُزيل سطر «الإقامة …» من أعلى شاشة المواقيت (تحت العدّاد مباشرة)، وبقيت
  مواقيت الإقامة وإشعاراتها وعدّادها في أدوات الشاشة الرئيسية وإعدادات
  الصلاة كما هي. لا يظهر لفظ «الإقامة» الآن في تبويب المواقيت الرئيسي.


## 2026-12-21 — التحكم بحجم محتوى الأداة (70%–160%)

* **«حجم المحتوى» لكل أداة مثبتة:** أُضيف إلى شاشة تخصيص كل التصاميم الثمانية
  (ومنها بطاقة الصورة ونصوصها الداخلية) بطاقة مستقلة بعنوان **«حجم المحتوى»**
  فيها نسبة كبيرة، وشريط تمرير داخل مساحة غائرة من **70% إلى 160%**
  بطرفين مكتوبين، وزرّي خطوة سريعة **−10** و**+10** وزر إعادة إلى 100%،
  بنفس هوية «خطوة» (الزمردي والبطاقات والحواف المستديرة) وآمنة مع خطوط الهاتف
  الكبيرة واتجاه RTL. الشريط يقيس النصوص والعدّاد والمسافات الداخلية فقط،
  ولا يغيّر حجم الأداة على الشاشة الرئيسية ولا يتبع حجم خط الهاتف. المعاينة
  الحيّة تتحدّث أثناء السحب، والحفظ لكل أداة على حدة يطبّق التغيير فوراً ويبقى
  بعد إعادة التشغيل أو تحديث التطبيق أو تحجيم الأداة.
* **الحلقتان ثابتتان:** في الدائرة الشفافة ودائرة الوقت والتاريخ، **حلقة
  التقدّم لا تتأثر بـ«حجم المحتوى»** — تبقى بنفس السمك والحجم — والذي يتكبّر
  ويصغر هو المحتوى الداخلي فقط (النصوص والعدّاد والمسافات). أما علامات قوس
  النهار فتَكبر مع المحتوى.
* **الافتراضي لا يتغيّر:** الأدوات المثبتة سابقاً التي لا تحمل `contentScale`
  في إعدادها تبقى على 100% بلا أي تغيير بصري.
* **التنفيذ الأصلي:** يقرأ `KhatwaWidgets.kt` العامل من إعداد كل أداة
  (`widget_config_<id>`) ويطبّقه على أحجام النصوص بوحدة dp مستقلة عن
  `fontScale` (`TypedValue.COMPLEX_UNIT_DIP` بدل sp)، وعلى حشوات الحاويات
  والكبسولات؛ أما `ringBitmap` للدائرتين فيبقى ثابتًا لا يستقبل معامل الحجم.
  تُقاس النصوص وتتقلّص لتناسب حدود الأداة فقط عند الحاجة (الحد الأقصى 160%
  على الأحجام الصغيرة)، فلا يُقصّ شيء ولا يتجاوز حدود الأداة؛ وعند 70% يبقى
  كل شيء مقروءاً وفي الوسط. تبقى الخلفيات المخزّنة في `surfaceCache` بمفتاح
  العائلة/النوع/الحجم ولا تُعاد مع كل نبضة عدّاد أو تغيير للحجم الداخلي.
* **تأكيد الحفظ والتثبيت:** استُبدل `SnackBar` الأبيض السفلي في شاشة تخصيص
  الأدوات بتوست «خطوة» العلوي (`KhatwaToast`) بأيقونة ملوّنة وشريط تقدّم،
  فتأكيد الحفظ أو طلب اختيار مكان الأداة يظهر بهوية التطبيق لا كرسالة نظام
  بدائية.
* **اختبارات:** اختبارات لافتراضي 100% وحفظ النسبة لكل أداة والقصّ عند
  70–160%، واختبارات معاينة لكل التصاميم عند الطرفين مع دائرة الوقت والتاريخ
  والدائرة الشفافة بأحجام كبيرة وصغيرة، واختبارات حماية أصلية تمنع العودة
  إلى sp/fontScale وتؤكد أن حلقة الدائرتين لا تتأثر بالحجم.

## 2026-12-21 — تعطيل تنبيهات الإقامة وتنظيف ملاحظات التخصيص

* **خيار «تنبيهات الإقامة»:** في شاشة **الإقامة** ضمن إعدادات الصلاة مفتاح
  محفوظ (مفعّل افتراضياً) باسم **«تنبيهات الإقامة»**. إيقافه يلغي فقط تنبيه
  دخول وقت الإقامة (`AdhanEventKind.iqama`) من خطة التنبيهات ويعيد الجدولة
  لتُلغى التنبيهات المجدولة سابقاً؛ أما تنبيهات الأذان والتذكير قبل الصلاة
  والجمعة، وكذلك مفتاح «إظهار عدّاد الإقامة» الخاص بكل أداة، فتبقى مستقلة.
  الإعدادات القديمة التي لا تحمل `iqamaAlertsEnabled` تبقى مفعّلة.
* **إزالة الملاحظات من شاشة تخصيص الأداة:** أُزيل سطر الملاحظة وأيقونة
  المعلومات من بطاقة «حجم المحتوى»، وأُزيل النص التوضيحي أسفل اختيارات
  الخلفية؛ بقيت البطاقة والخيارات صافية بلا نصوص إرشادية زائدة.

## 1.3.3 (+34) — إصدار كامل: حجم محتوى الأدوات وتنبيهات الإقامة (2026-12-22)

* **أول إصدار كامل بعد 1.3.2** يجمع كل ما سبق (بما فيه تحسينات 1.3.2 التي
  وصلت سابقاً كتحديث سريع) مع الجديد: بطاقة **«حجم المحتوى»** لكل أداة
  (70%–160% مع الحلقتين ثابتتين)، وتوست «خطوة» العلوي عند الحفظ والتثبيت،
  وحذف الملاحظات الإرشادية من بطاقة الحجم والخلفية، ومفتاح **«تنبيهات
  الإقامة»** في إعدادات الإقامة. الإصدار `1.3.3+34` بنسختي arm64 و
  armeabi-v7a، مع ملاحظات إصدار عربية جديدة في `release_notes/ar.txt`.


## 2026-12-27 — widget tap, circular countdown, battery prompt

* **Widget tap:** a single tap on a placed Khatwa prayer widget refreshes it
  immediately (redraws every placed widget and reschedules the next boundary
  alarm) without leaving the home screen. A second tap within 380 ms opens the
  prayer screen. The root click uses a broadcast to `KhatwaWidgetTickReceiver`
  (`khatwa.widget.TAP`), not a direct activity intent.
* **Transparent circular countdown:** when one hour or more remains, the
  circular widget shows hours and minutes only (`H:MM`, e.g. `5:29`);
  under an hour it keeps minutes and seconds (`MM:SS`). Native uses a static
  `widget_countdown_static` TextView refreshed by the minute alarm beside the
  under-hour `Chronometer`; `formatCircleCountdown` mirrors it in the Dart
  preview and tests.
* **Battery exemption prompt:** when the member enters the prayer screen and at
  least one Khatwa widget is placed while Android's battery-optimisation
  exemption is still off, a `KhatwaDialogCard` appears once for that visit
  with a battery icon, a short reason (timely widget countdown/times and prayer
  alerts) and two actions: **«تفعيل الاستثناء»** (opens the system exemption
  request) and **«لاحقاً»** (closes it). It never appears when no widget is
  placed or when the exemption is already granted.

## 2026-12-27 — widget tap toast

A single tap on a home-screen prayer widget still refreshes immediately and
now shows the basic system toast «جاري التحديث» after the double-tap window is
missed. A second tap inside the 380 ms window opens the prayer screen and
cancels the pending single-tap toast, so the toast never flashes during a
double tap.
