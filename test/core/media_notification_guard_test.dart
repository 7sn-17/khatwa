import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The recitation media card must exist outside the app (owner, Samsung
/// One UI, 2026-12-19: three claimed fixes, still no notification, no
/// lock-screen or media-panel controls, sound only stoppable in-app).
///
/// Root cause: `MediaSessionService` only posts its MediaStyle
/// notification and promotes itself to a mediaPlayback foreground service
/// for sessions added to it — by a `MediaController` binding through
/// `onGetSession`, or by `addSession()`. Khatwa drives the player over
/// the Dart bridge and never creates a controller, so the session was
/// never added and the card never existed, however correct the channel,
/// permissions and manifest were. This guard holds the load-bearing
/// pieces in place so a refactor cannot silently drop them again.
void main() {
  final kotlin = File('tool/android_assets/kotlin/KhatwaPlayback.kt')
      .readAsStringSync();
  final patcher = File('tool/patch_android_release.py').readAsStringSync();

  test('the session is added to the service (the missing media card)', () {
    expect(kotlin, contains('addSession(session)'));
    // A stop removes the session so the card comes down; the next load
    // must re-add it if a bound controller kept the service alive.
    expect(kotlin, contains('removeSession(session)'));
    expect(kotlin, contains('isSessionAdded(session)'));
  });

  test('the media channel is fresh and never the shared default', () {
    // Channel importance is immutable once created; the shared
    // `default_channel_id` may already exist at IMPORTANCE_LOW on a
    // member's phone, which One UI hides from shade and lock screen.
    expect(kotlin, contains('CHANNEL_ID = "khatwa_media_playback"'));
    expect(kotlin, isNot(contains('"default_channel_id"')));
    expect(kotlin, contains('IMPORTANCE_DEFAULT'));
    expect(kotlin, contains('VISIBILITY_PUBLIC'));
  });

  test('the card carries previous, play/pause, next and stop', () {
    expect(kotlin, contains('CommandButton.ICON_PREVIOUS'));
    expect(kotlin, contains('Player.COMMAND_PLAY_PAUSE'));
    expect(kotlin, contains('CommandButton.ICON_NEXT'));
    expect(kotlin, contains('CommandButton.ICON_STOP'));
  });

  test('previous/next move one ayah natively and fall back at surah edges', () {
    final controller = File(
      'lib/features/mushaf/application/recitation_controller.dart',
    ).readAsStringSync();
    final playback = File('lib/core/media/audio_playback.dart')
        .readAsStringSync();
    expect(kotlin, contains('"الآية السابقة"'));
    expect(kotlin, contains('"الآية التالية"'));
    expect(
      kotlin,
      contains('ACTION_NEXT -> mainHandler.post { skipVerse(1) }'),
    );
    expect(
      kotlin,
      contains('ACTION_PREVIOUS -> mainHandler.post { skipVerse(-1) }'),
    );
    expect(kotlin, contains('private fun skipVerse(delta: Int)'));
    expect(
      kotlin,
      contains('emitSurahCommand(if (delta > 0) "next" else "previous")'),
    );
    expect(kotlin, contains('verseStartsMs'));
    expect(kotlin, contains('verseLabels'));
    expect(playback, contains("'verseStartsMs': verseStartsMs"));
    expect(playback, contains("'verseLabels': verseLabels"));
    expect(controller, contains('verseStartsMs: <int>['));
    expect(controller, contains('verseLabels: <String>['));
    expect(controller, contains('token != _navigation'));
    expect(controller, contains('await skipSurah(delta, atEnd: delta < 0);'));
  });

  test('manifest declares the media service and media-button receiver', () {
    expect(patcher, contains('foregroundServiceType="mediaPlayback"'));
    expect(patcher, contains('androidx.media3.session.MediaSessionService'));
    expect(patcher, contains('androidx.media3.session.MediaButtonReceiver'));
    expect(patcher, contains('android.intent.action.MEDIA_BUTTON'));
    expect(
      patcher,
      contains('android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK'),
    );
    expect(patcher, contains('android.permission.POST_NOTIFICATIONS'));
  });
}
