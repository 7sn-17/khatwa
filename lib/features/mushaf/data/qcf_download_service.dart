import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';

/// The Android foreground service that keeps the sweep alive.
///
/// Deliberately tiny and **fail-soft**: when there is no channel (a test, a
/// platform that is not Android, or an app built before the service existed)
/// every call is a no-op and the sweep simply runs in-process. Nothing about
/// the download may ever depend on the notification.
abstract interface class QcfServiceHost {
  /// Starts (or re-arms) the service and shows its first frame.
  Future<void> start({
    required String title,
    required String text,
    required int progress,
    required bool paused,
  });

  /// Moves the notification's bar. Returns whether the service is live.
  Future<bool> update({
    required int progress,
    String? text,
    required bool paused,
  });

  /// Takes the notification down.
  Future<void> stop();

  /// Listens for the member's own answers **in the shade**: the notification
  /// carries «إيقاف مؤقت»/«متابعة» and «إلغاء», and those taps come back here.
  void listen({
    required VoidCallback onPause,
    required VoidCallback onResume,
    required VoidCallback onCancel,
  });
}

/// The real host: one method channel to the generated `QcfDownloadService`.
class MethodChannelQcfServiceHost implements QcfServiceHost {
  /// Creates the host over [channel].
  const MethodChannelQcfServiceHost([
    this.channel = const MethodChannel('khatwa/download_service'),
  ]);

  /// The channel `MainActivity` answers on.
  final MethodChannel channel;

  @override
  Future<void> start({
    required String title,
    required String text,
    required int progress,
    required bool paused,
  }) async {
    await _invoke('start', <String, Object?>{
      'title': title,
      'text': text,
      'progress': progress,
      'paused': paused,
    });
  }

  @override
  Future<bool> update({
    required int progress,
    String? text,
    required bool paused,
  }) async {
    final live = await _invoke('update', <String, Object?>{
      'progress': progress,
      'text': ?text,
      'paused': paused,
    });
    return live == true;
  }

  @override
  Future<void> stop() => _invoke('stop', const <String, Object?>{});

  @override
  void listen({
    required VoidCallback onPause,
    required VoidCallback onResume,
    required VoidCallback onCancel,
  }) {
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'pause':
          onPause();
        case 'resume':
          onResume();
        case 'cancel':
          onCancel();
      }
      return null;
    });
  }

  /// Never throws: a missing channel is not an error the member should meet.
  Future<Object?> _invoke(String method, Map<String, Object?> args) async {
    try {
      return await channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// A host that does nothing, for tests and for every non-Android platform.
class NoopQcfServiceHost implements QcfServiceHost {
  /// Creates the no-op host.
  const NoopQcfServiceHost();

  @override
  Future<void> start({
    required String title,
    required String text,
    required int progress,
    required bool paused,
  }) async {}

  @override
  Future<bool> update({
    required int progress,
    String? text,
    required bool paused,
  }) async => false;

  @override
  Future<void> stop() async {}

  @override
  void listen({
    required VoidCallback onPause,
    required VoidCallback onResume,
    required VoidCallback onCancel,
  }) {}
}

/// Mirrors the sweep into the Android notification shade.
///
/// It watches the downloader's own `running` and `paused`, so the shade says
/// exactly what the sweep is doing — and it is where the member's taps in the
/// shade come back to the queue: «إيقاف مؤقت» holds it, «متابعة» carries on,
/// «إلغاء» stops it and takes the notification down. The queue keeps the state;
/// this only ever mirrors it.
class QcfServiceNotifier {
  /// Creates the notifier and starts listening.
  QcfServiceNotifier({required this.downloader, required this.host}) {
    downloader.running.addListener(_onState);
    downloader.paused.addListener(_onState);
    downloader.revision.addListener(_onProgress);
    host.listen(
      onPause: downloader.pause,
      onResume: downloader.start,
      onCancel: downloader.cancel,
    );
    if (downloader.running.value || downloader.paused.value) {
      unawaited(_sync());
    }
  }

  /// The sweep being mirrored.
  final QcfDownloader downloader;

  /// Where the notification is posted.
  final QcfServiceHost host;

  bool _live = false;
  bool _busy = false;
  bool _pending = false;
  bool _disposed = false;
  int _lastPercent = -1;
  bool _lastPaused = false;

  /// Whether the service is currently up.
  bool get isLive => _live;

  void _onState() => unawaited(_sync());

  void _onProgress() {
    if (downloader.running.value || downloader.paused.value) {
      unawaited(_sync());
    }
  }

  /// Brings the notification into step with the sweep: one place decides
  /// whether it should be up, so a late callback can never leave it behind.
  Future<void> _sync() async {
    if (_disposed) return;
    if (_busy) {
      _pending = true;
      return;
    }
    _busy = true;
    try {
      while (true) {
        _pending = false;
        if (downloader.running.value || downloader.paused.value) {
          await _show();
        } else {
          await _hide();
        }
        if (!_pending || _disposed) break;
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _show() async {
    final stats = downloader.stats;
    final percent = stats.percent;
    final paused = downloader.paused.value;
    if (percent == _lastPercent && _live && paused == _lastPaused) return;
    _lastPercent = percent;
    _lastPaused = paused;
    final body = paused
        ? AppConstants.mushafDownloadPausedNotificationBodyAr
        : AppConstants.mushafDownloadNotificationBodyAr(
            stats.installed,
            stats.total,
          );
    _live = await host.update(progress: percent, text: body, paused: paused);
    if (_live) return;
    await host.start(
      title: AppConstants.mushafDownloadNotificationTitleAr,
      text: body,
      progress: percent,
      paused: paused,
    );
    _live = true;
  }

  Future<void> _hide() async {
    _lastPercent = -1;
    if (!_live) return;
    _live = false;
    await host.stop();
  }

  /// Stops listening. The notification is taken down by the sweep's own end.
  void dispose() {
    _disposed = true;
    downloader.running.removeListener(_onState);
    downloader.paused.removeListener(_onState);
    downloader.revision.removeListener(_onProgress);
  }
}
