# Recitation media notification — root-cause audit (1.3.1)

## Root cause in one paragraph

The APK's manifest was **not** missing the service, its mediaPlayback type, or
the Android 14 foreground-service permissions: inspecting the built APK's
binary AndroidManifest confirmed `FOREGROUND_SERVICE`,
`FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `WAKE_LOCK` and `POST_NOTIFICATIONS`, and
`com.ryanheise.audioservice.AudioService` with
`foregroundServiceType="mediaPlayback"` and `exported="true"`. The broken link
was the **background engine**: the app used `just_audio_background`, whose own
source rejects a second active `AudioPlayer` (`just_audio_background supports
only a single player instance`), while this app has two independent players
(`RecitationController` and `RepoAdhanPlayer`). In addition, the notification
channel was left to `audio_service`'s default creator, which creates it with
`IMPORTANCE_LOW`; on Samsung One UI that silent/low channel is suppressed from
the status bar and lock screen / media panel. `JustAudioBackground.init` was
also wrapped in a silent catch, so a failed binding never surfaced. The app
now uses a direct `audio_service` handler with one shared `AudioPlayer` and a
native, pre-created `DEFAULT`-importance channel (`khatwa_playback_v2`), so
every recitation and adhan playback owns one real foreground media session
with visible controls.

## Chain audit (what is true in the APK)

| Link | State | Evidence |
|---|---|---|
| Foreground service | Present | Binary manifest dump of preview 1.3.0: `AudioService`, `exported=true`, `foregroundServiceType=mediaPlayback (2)` |
| Android 14 typed grants | Present | `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `WAKE_LOCK`, `POST_NOTIFICATIONS` in the same manifest |
| Activity engine | Correct | `MainActivity` extends `com.ryanheise.audioservice.AudioServiceActivity` |
| Notification permission | Requested before playback | `MediaNotificationPermission.ensure()` → native `ensureNotificationPermission`; first-run app prompt also asks |
| Background handler | **Broken** | `just_audio_background` beta.17 `setup` sets a single global platform and `init()` throws on the second player; `RecitationController` and `RepoAdhanPlayer` both constructed `AudioPlayer()` |
| Notification channel | **Broken on One UI** | `audio_service` `createChannel()` uses `NotificationManager.IMPORTANCE_LOW`; the app never created a visible channel itself |
| Reciter player binding | Now one player | `KhatwaAudioHandler.player` is the only player; both `RecitationController` and `RepoAdhanPlayer` call `handler.load(...)` |
| Foreground while backgrounded | Yes | `AudioService` starts foreground on `playbackState.playing=true`; `androidStopForegroundOnPause:false`; wake lock owned by AudioService |
| Swipe-away cleanup | Yes | `KhatwaAudioHandler.onTaskRemoved()` clears playback and media item; `AudioService` stops foreground/notification |

## What changed

- Removed `just_audio_background`; added direct `audio_service: 0.18.19`.
- New `lib/core/media/audio_playback.dart`: `KhatwaAudioHandler` owns the
  single shared `AudioPlayer`, publishes `MediaItem` **before** load, maps
  `just_audio` state to `PlaybackState`, exposes play/pause/stop/seek, and
  clears on task removal. Notification controls are play/pause and stop.
- `RecitationController` now uses the shared handler/player: title is
  `سورة … · آية …`, artist is the reciter label; the ayah line updates as the
  recitation moves; stop/pause/resume from the notification drive the same
  player; `onTaskRemoved` dismisses everything.
- `RepoAdhanPlayer` (preview and scheduled adhan) uses the same handler/player;
  previews clear the notification when they finish, and remain controllable
  while paused.
- Native `PrayerNativeExtras.ensurePlaybackChannel()` creates
  `khatwa_playback_v2` with `IMPORTANCE_DEFAULT`, `VISIBILITY_PUBLIC`, silent
  channel sound and no badge before playback, so `audio_service` reuses it
  instead of creating its low-importance fallback.
- `AudioPlayer` is created in the handler before `runApp`; no code path creates
  a second active player in the app.

## Evidence from the built preview (reproducible)

1. `unzip -p app-armeabi-v7a-release.apk AndroidManifest.xml` parsed: service
   `com.ryanheise.audioservice.AudioService` with `foregroundServiceType=2`,
   `exported=true`; permissions listed above present; `MainActivity` exported
   with the intended attributes.
2. Package source `just_audio_background-0.0.1-beta.17/lib/just_audio_background.dart`:
   `init()` throws `just_audio_background supports only a single player
   instance` when `_playerId != null`.
3. Package source `audio_service-0.18.19/android/.../AudioService.java`:
   `createChannel()` uses `NotificationManager.IMPORTANCE_LOW`.
4. `verify` CI after the change: `flutter analyze` clean, **605 tests
   passed**, SQL suites green; preview build run link in the handover report.

## حسن's Samsung One UI verification steps (what he should see)

1. Open the mushaf, tap **استماع** on an ayah. Audio starts.
2. Press **Home** (do not force-stop). Open the notification shade: a Khatwa
   media card is visible with the surah/ayah title and reciter name, a
   pause/play button and a stop button. It is also in the status bar and media
   output panel.
3. Lock the screen: the same Khatwa media controls appear on the lock screen.
4. Tap **pause** on the lock screen/shade: the reciter pauses, the button turns
   to play, and the card stays (it does not silently disappear).
5. Tap **play**: recitation resumes from the same ayah.
6. Tap **stop**: recitation stops and the Khatwa notification disappears from
   the shade, status bar and lock screen.
7. Restart recitation and **swipe the app away** from Recents: the notification
   and sound disappear together.
8. Repeat with an adhan preview from **الإعدادات ← صوت الأذان**: the voice name
   is in the media card while playing; stop/pause work; finishing clears it.
9. First prayer entry on a fresh install shows **أذونات مواقيت الصلاة** with
   notifications, exact alarms, location, and **تنبيهات الشاشة الكاملة** with
   «حتى يظهر الأذان على شاشتك وقت الصلاة» and a direct **فتح الإعدادات**
   button. Declining still leaves the live state and enable button in
   **إعدادات الأذان ← الأذونات**; it is asked gently once more at most.
