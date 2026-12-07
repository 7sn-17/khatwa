import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/router/app_router.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/application/update_state.dart';
import 'package:khatwa/features/updates/presentation/update_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Runs a silent, throttled update check after the first frame and whenever the
/// app returns to the foreground. It never blocks the widget tree; when a newer
/// release is found it presents the update dialog over the app.
class UpdateGate extends ConsumerStatefulWidget {
  /// Wraps [child] with the update checker.
  const UpdateGate({required this.child, super.key});

  /// The app content.
  final Widget child;

  @override
  ConsumerState<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends ConsumerState<UpdateGate>
    with WidgetsBindingObserver {
  bool _dialogOpen = false;
  int? _presentedVersionCode;
  int _lastRequestId = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(updateControllerProvider.notifier).maybeCheck());
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(updateControllerProvider.notifier).maybeCheck());
    }
  }

  Future<void> _present(UpdateState state) async {
    final manifest = state.manifest;
    if (_dialogOpen || manifest == null) return;

    // A silent release is presented once per version. A manual check bumps
    // `requestId`, which is allowed to re-open the same release.
    final manual = state.requestId != _lastRequestId;
    if (!manual && _presentedVersionCode == manifest.versionCode) return;

    _lastRequestId = state.requestId;
    _dialogOpen = true;
    _presentedVersionCode = manifest.versionCode;
    try {
      // The gate sits above the navigator, so present on the router's root
      // navigator context, waiting briefly for it to exist.
      BuildContext? context = rootNavigatorKey.currentContext;
      for (var i = 0; i < 20 && (context == null || !context.mounted); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        context = rootNavigatorKey.currentContext;
      }
      if (context != null && context.mounted) {
        await showUpdateDialog(context, manifest: manifest);
      }
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UpdateState>(updateControllerProvider, (previous, next) {
      if (!next.hasUpdate) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_present(next));
      });
    });
    return widget.child;
  }
}
