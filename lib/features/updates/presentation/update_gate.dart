import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/router/app_router.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/application/update_state.dart';
import 'package:khatwa/features/updates/application/whats_new.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/presentation/patch_banner.dart';
import 'package:khatwa/features/updates/presentation/update_failure_text.dart';
import 'package:khatwa/features/updates/presentation/whats_new_dialog.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/update_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Sits above the router and owns every "the app changed under you" moment:
/// the silent OTA patch flow, its subtle progress strip, the "what's new"
/// celebration after a patch runs, and the full-APK update dialog.
///
/// The two update systems never fight: a newer full release supersedes any
/// patch of the current build — the patch flow steps aside — so the user is
/// shown at most one thing at a time. On a cold start a just-applied patch is
/// announced first, before any release prompt is considered.
class UpdateGate extends ConsumerStatefulWidget {
  /// Wraps [child] with the update machinery.
  const UpdateGate({required this.child, super.key});

  /// The app content.
  final Widget child;

  @override
  ConsumerState<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends ConsumerState<UpdateGate>
    with WidgetsBindingObserver {
  bool _dialogOpen = false;
  bool _bannerDismissed = false;
  int? _presentedVersionCode;
  int _lastRequestId = 0;
  bool _started = false;

  /// One **release** check per foreground session: Android can deliver many
  /// resume events, and none of them should start another request. The patch
  /// channel keeps its own cooldown and is never delayed by this.
  bool _releaseCheckedThisSession = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_resume());
  }

  /// Cold start: announce a just-applied patch first, then check for a full
  /// release, then run the OTA check even if the APK check was cooled down.
  ///
  /// Each step is guarded: one failure can never abort the ones behind it, so
  /// the patch channel always gets its turn.
  Future<void> _start() async {
    if (_started) return;
    _started = true;

    final patch = ref.read(patchControllerProvider.notifier);

    try {
      final announcement = await patch.boot().timeout(
        const Duration(seconds: 15),
      );
      if (announcement != null) await _presentWhatsNew(announcement);
    } on Object catch (error) {
      debugPrint('UpdateGate: boot failed: $error');
    }

    await _checkUpdates(coldStart: true);
  }

  /// Foreground: re-check the release, then the patch flow.
  Future<void> _resume() => _checkUpdates(coldStart: false);

  Future<void> _checkUpdates({required bool coldStart}) async {
    final patch = ref.read(patchControllerProvider.notifier);

    if (!_releaseCheckedThisSession) {
      _releaseCheckedThisSession = true;
      try {
        await ref.read(updateControllerProvider.notifier).maybeCheck();
      } on Object catch (error) {
        debugPrint('UpdateGate: release check failed: $error');
      }
    }

    try {
      if (coldStart) {
        // A cold start always checks: the release updater's cooldown must not
        // silence the OTA channel.
        await patch.checkOnStart();
      } else {
        await patch.maybeApply();
      }
    } on Object catch (error) {
      debugPrint('UpdateGate: patch check failed: $error');
    }
  }

  Future<void> _presentWhatsNew(WhatsNew announcement) async {
    _dialogOpen = true;
    try {
      final context = await _rootContext();
      if (context != null && context.mounted) {
        await showWhatsNewDialog(context, announcement: announcement);
      }
    } finally {
      _dialogOpen = false;
    }
  }

  /// Presents the result of a check: the release card, the "you're up to
  /// date" card, or one honest failure sentence. A manual check always
  /// presents; a background check only announces a newer release, once per
  /// version.
  Future<void> _presentUpdate(UpdateState state, {required bool manual}) async {
    if (_dialogOpen) return;
    final manifest = state.manifest;
    if (state.status == UpdateStatus.available) {
      if (manifest == null) return;
      if (!manual && _presentedVersionCode == manifest.versionCode) return;
    } else if (state.status == UpdateStatus.upToDate ||
        state.status == UpdateStatus.failed) {
      if (!manual) return;
    } else {
      // idle / checking: nothing to present yet.
      return;
    }

    _lastRequestId = state.requestId;
    if (state.status == UpdateStatus.available) {
      _presentedVersionCode = manifest!.versionCode;
    }

    final context = await _rootContext();
    if (context == null || !context.mounted) return;

    if (state.status == UpdateStatus.failed) {
      KhatwaToast.show(
        context,
        title: updateFailureText(
          AppLocalizations.of(context),
          state.errorKind ?? UpdateFailureKind.unknown,
        ),
        type: ToastType.error,
      );
      return;
    }

    final installed = await _installedLabel();
    if (!context.mounted) return;

    _dialogOpen = true;
    try {
      if (state.status == UpdateStatus.upToDate) {
        await UpdateDialog.showLatest(context, currentVersion: installed);
        return;
      }
      final release = manifest!;
      await UpdateDialog.show(
        context,
        currentVersion: installed,
        newVersion: release.versionName,
        whatsNew: (release.notes ?? '').trim(),
        onUpdate: () =>
            ref.read(updateControllerProvider.notifier).openDownload(release),
        onTelegram: () =>
            ref.read(updateControllerProvider.notifier).openTelegramChannel(),
      );
    } finally {
      _dialogOpen = false;
    }
  }

  /// The installed build's marketing version, for the dialog's "current" side.
  Future<String> _installedLabel() async {
    try {
      final version = await ref.read(installedVersionProvider.future);
      return version.label;
    } on Object {
      return '—';
    }
  }

  /// The router's root navigator context, waited for briefly.
  Future<BuildContext?> _rootContext() async {
    var context = rootNavigatorKey.currentContext;
    for (var i = 0; i < 20 && (context == null || !context.mounted); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      context = rootNavigatorKey.currentContext;
    }
    return context != null && context.mounted ? context : null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UpdateState>(updateControllerProvider, (previous, next) {
      // A silent release is presented once per version; a manual check (its
      // requestId changed) may present again, and also reports "up to date"
      // or an honest failure.
      final manual = next.requestId != _lastRequestId;
      if (!next.hasUpdate && !manual) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_presentUpdate(next, manual: manual));
      });
    });

    // A new download re-arms the dismissible "ready to apply" strip.
    ref.listen<PatchState>(patchControllerProvider, (previous, next) {
      if (next.busy && _bannerDismissed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _bannerDismissed) {
            setState(() => _bannerDismissed = false);
          }
        });
      }
    });

    final patch = ref.watch(patchControllerProvider);
    final showBanner = patch.shouldShowBanner && !_bannerDismissed;

    // While the strip is up it owns the status-bar inset, so the app below must
    // not also reserve it (that would double the gap under the notch).
    final content = showBanner
        ? MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: widget.child,
          )
        : widget.child;

    return Column(
      children: [
        if (showBanner)
          PatchProgressBanner(
            state: patch,
            onDismiss: () => setState(() => _bannerDismissed = true),
          ),
        Expanded(child: content),
      ],
    );
  }
}
