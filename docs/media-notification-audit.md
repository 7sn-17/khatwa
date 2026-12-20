# Media notification — research, root cause and Media3 implementation (1.3.2)

## What the research found

Android's current standard for media playback outside the app is **Media3**
(`androidx.media3:media3-session` + `media3-exoplayer`) with a
`MediaSessionService`, an active `MediaSession`, and a `MediaStyle`
notification posted by that foreground service (`foregroundServiceType=
"mediaPlayback"`). Samsung One UI's media card in the shade, lock screen and
media output panel is driven by that active platform media session plus a
visible notification on a channel the user has not silenced. A channel created
at `IMPORTANCE_LOW` can be treated as silent and hidden from the status bar,
lock screen and media panel on One UI.

The legacy `audio_service` + `just_audio_background` stack predates Media3 and
keeps its own Dart-side player plus a Java `MediaSessionCompat`/service. In
this app the previous attempt failed for two compounding reasons:

1. `just_audio_background` accepts only one active `AudioPlayer`; the app had
   two (recitation and adhan audio, since removed), and the Dart init was
   wrapped in a silent catch. When the background handler did not bind, the
   fallback `AudioPlayer` still played in-app — audio with no notification.
2. `audio_service`'s notification provider created its channel at
   `IMPORTANCE_LOW` and used its own legacy session/notification path. On One
   UI the card could be absent from the status bar, lock screen and media panel
   even though the player was running.

The 1.3.1 manifest already had the service, `mediaPlayback` type and Android 14
foreground-service permissions, which proved the missing link was the
notification/session engine and channel, not a missing manifest permission.

## What was implemented instead

- Removed `audio_service` and `just_audio` completely; the app no longer has a
  Dart `AudioPlayer` or a second silent playback path.
- Native **`KhatwaPlayback.kt`**:
  - `KhatwaPlaybackService : MediaSessionService()` owns an **ExoPlayer** and a
    **Media3 `MediaSession`**. It is the only thing that produces recitation,
    recitation sound (adhan audio was removed in 1.3.3).
  - `KhatwaNotificationProvider : DefaultMediaNotificationProvider` sets the
    Khatwa notification icon and exposes exactly **play/pause** and **stop**
    actions (`khatwa.playback.STOP`), with compact-view indices for both.
  - The channel `default_channel_id` is pre-created at **IMPORTANCE_DEFAULT**,
    `VISIBILITY_PUBLIC`, silent sound, no badge, no vibration, so One UI shows
    the media card in the status bar, shade, lock screen and media panel.
  - `KhatwaPlaybackBridge` is the method/event channel (`khatwa/media` /
    `khatwa/media_events`); Dart sends load/play/pause/stop/seek/metadata and
    receives position/state/ended events.
  - `onTaskRemoved()` stops playback and removes the notification on swipe-away;
    the stop action and `stopSelf` remove it cleanly on stop/end.
- `MainActivity` is the standard `FlutterActivity`; the manifest declares
  `KhatwaPlaybackService` exported with
  `foregroundServiceType="mediaPlayback"` and the
  `androidx.media3.session.MediaSessionService` intent filter.
- Recitation sets the Media3 metadata **before** loading: title
  `سورة … · آية …`, artist = reciter; it updates the metadata as the ayah
  changes. If native load fails, recitation reports a failure
  instead of playing invisibly.
- Android 13+ `POST_NOTIFICATIONS` is requested and awaited before the first
  load (the first-run prompt remains the primary path).

## Evidence available from this environment

- Source/architecture evidence: no `just_audio`/`audio_service` imports or
  dependencies remain; only `KhatwaPlaybackService`/ExoPlayer produces sound;
  the Media3 service is declared in the generated manifest (checked in the
  built APK); notification provider actions are play/pause + stop; channel is
  DEFAULT/public.
- CI evidence: `flutter analyze` clean, full Flutter tests green, SQL suites
  green, both APKs built and signed for the preview run named in the handover.
- **Device-side evidence (shade/lock-screen screenshots and logcat from a real
  Samsung One UI phone) cannot be captured from this Termux checkout**: there
  is no Android SDK/emulator or physical Samsung device here. That evidence has
  to be collected by Hassan on the preview APK; the steps are below and the
  report states this plainly rather than claiming it.

## Device verification (Samsung One UI)

1. Open Mushaf → tap **استماع** on an ayah; sound starts.
2. Press **Home**; open the notification shade: Khatwa's media card shows the
   surah/ayah title + reciter, play/pause and stop. Check the status bar/media
   output panel too.
3. Lock the screen: the same controls appear on the lock screen.
4. Tap **pause** from the notification/lock screen: sound pauses, the button
   becomes play, the card stays.
5. Tap **play**: recitation resumes at the same ayah.
6. Tap **stop**: sound stops and the card disappears from shade, lock screen and
   media panel.
7. Start again and swipe the app away from Recents: sound and notification
   disappear together.

## 1.3.10 — أزرار السورة، صورة القارئ، وتخفيف الاستهلاك (2026-12-20)

* **السابق/التالي بالسورة:** البطاقة الإعلامية تستخدم أمرين مخصّصين
  (`khatwa.playback.PREVIOUS` / `khatwa.playback.NEXT`) يصلان إلى Dart
  فينفّذ `skipSurah(-1/1)`؛ أُزيلت أوامر ExoPlayer الأصلية للانتقال
  (`COMMAND_SEEK_TO_NEXT/PREVIOUS[_MEDIA_ITEM]`) لأن السورة ملف واحد وكان
  الزرّ يعيد الآية الأولى. زر السابق ظاهر دائماً بجانب التشغيل/الإيقاف
  والتالي والإيقاف، ويتغيّر أيقونة التشغيل/الإيقاف مع الحالة.
* **صورة القارئ:** `Reciter.photoUrl` (صور مجانية من QuranCDN / Way2Quran)
  تُمرَّر في `MediaMetadata.artworkUri` عند التحميل وتحديث الآية. القارئ بلا
  صورة يحصل على بطاقة مرسومة بالزمردي والذهبي تحمل اسمه (`fallbackArtwork`)
  بدل صورة فارغة.
* **طاقة:** مؤقّت الإشعارات (250ms) يعمل أثناء التشغيل فقط؛ عند الإيقاف
  المؤقت/الجاهز يتوقف ولا يُرسل حالات مكرّرة، ويستأنف عند `onIsPlayingChanged`
  أو `play()`. كما يوقف `pause()` المؤقّت فوراً.


## 1.3.0 — native ayah transport

The card's previous/next buttons now move one ayah and are executed inside
`KhatwaPlaybackService` from the verse timings sent with `load`
(`verseStartsMs` / `verseLabels`). That keeps them alive after the app task is
swiped away and the Flutter engine is gone; only a surah-edge move falls back
to a Dart custom command. `RecitationController` serialises navigation with a
generation token, so rapid taps can never resolve out of order or move
backwards.


## 1.3.0 (+31) — back to surah transport

The owner clarified the notification buttons should move whole **surahs**,
not ayahs. The replacement 1.3.0 build restores the surah-level custom commands (handled in
`RecitationController.skipSurah`) and keeps the reliability fixes: the target
is committed synchronously, a generation token discards stale in-flight opens,
and `_playWanted` preserves play/pause across rapid taps. The native ayah-timing
path added in 1.3.0 is removed.
