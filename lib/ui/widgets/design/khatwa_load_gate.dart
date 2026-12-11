// The no-flash loading engine's two pieces, in one place:
//
// * `KhatwaLoadingPlaceholder` — *when* a loading UI may appear at all. It
//   shows **nothing** for the first `delay` (300 ms by default), so a quick
//   fetch produces no skeleton, no spinner and no flicker; only a genuinely
//   slow wait reveals the skeleton, and a failure states itself with a Retry
//   instead of spinning forever. Use it where the screen already knows it is
//   loading (it branches on `hasValue` itself).
// * `KhatwaLoadGate` — the same rules, driven by an `AsyncValue`, for the
//   common case: data → the content, instantly; nothing yet → the placeholder.
//
// The rule order matters and is the whole point of the engine: **existing data
// always wins.** A warm read, a Realtime push or a background refresh paints
// its value at once and never flashes a skeleton over it — which is what makes
// the app feel native rather than reloaded.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [skeleton] only after [delay]; shows the honest failure state — one
/// sentence and a Retry — whenever [failed] is true.
///
/// The skeleton is the caller's and should be drawn at the exact size of the
/// real widget (`KhatwaSkeleton` is built for that), so revealing it cannot
/// shift the layout. The reveal is a 150 ms cross-fade, so it dissolves in
/// rather than snapping.
class KhatwaLoadingPlaceholder extends StatefulWidget {
  /// Creates the placeholder.
  const KhatwaLoadingPlaceholder({
    required this.failed,
    required this.skeleton,
    required this.onRetry,
    this.delay = const Duration(milliseconds: 300),
    this.errorTitle,
    this.errorDetail,
    super.key,
  });

  /// The read failed with no value to show: state it, never spin.
  final bool failed;

  /// What to reveal once the wait is worth showing something for.
  final Widget skeleton;

  /// Re-runs the failed read (usually `ref.invalidate(provider)`).
  final VoidCallback onRetry;

  /// How long a load may take before a skeleton is worth showing.
  final Duration delay;

  /// The error's title. Defaults to the generic «حدث خطأ».
  final String? errorTitle;

  /// The error's detail line. Defaults to the honest «تعذّر التحميل…» sentence.
  final String? errorDetail;

  @override
  State<KhatwaLoadingPlaceholder> createState() =>
      _KhatwaLoadingPlaceholderState();
}

/// What the placeholder is showing — also the [AnimatedSwitcher] key, so only a
/// real change of state triggers the fade.
enum _PlaceholderState { waiting, skeleton, error }

class _KhatwaLoadingPlaceholderState extends State<KhatwaLoadingPlaceholder> {
  Timer? _timer;
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(KhatwaLoadingPlaceholder old) {
    super.didUpdateWidget(old);
    // A retry (failed → not failed) starts the clock again.
    if (old.failed && !widget.failed) _revealed = false;
    _arm();
  }

  void _arm() {
    if (_revealed || _timer != null || widget.failed) return;
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _revealed = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _PlaceholderState state;
    final Widget child;
    if (widget.failed) {
      state = _PlaceholderState.error;
      child = _errorState(context);
    } else if (_revealed) {
      state = _PlaceholderState.skeleton;
      child = widget.skeleton;
    } else {
      state = _PlaceholderState.waiting;
      child = const SizedBox.shrink();
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(
        key: ValueKey<_PlaceholderState>(state),
        child: child,
      ),
    );
  }

  /// One honest sentence and a retry — never a spinner that never ends.
  Widget _errorState(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KhatwaSpace.page,
        vertical: 30,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Lu.circleAlert, size: 38, color: t.warn),
          const SizedBox(height: 12),
          Text(
            widget.errorTitle ?? l10n.errorGeneric,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.errorDetail ?? l10n.errorLoadFailed,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13,
              height: 1.7,
              color: t.muted,
            ),
          ),
          const SizedBox(height: 16),
          KhatwaButton(
            label: l10n.retry,
            icon: Lu.refreshCw,
            kind: KhatwaButtonKind.soft,
            onPressed: widget.onRetry,
          ),
        ],
      ),
    );
  }
}

/// The no-flash gate for one provider's value.
///
/// 1. **Any value → the value.** A warm read, a Realtime push or a refresh
///    paints at once; no skeleton ever appears over data that exists.
/// 2. **Nothing yet → [KhatwaLoadingPlaceholder].** Nothing for 300 ms, then
///    the skeleton — so a quick fetch shows no loading UI at all.
/// 3. **A failure with no value → the truth.** One sentence and a Retry.
///
/// A failure *after* data has arrived keeps showing that data: a working screen
/// is not blanked by a background refresh that failed (the refresh paths report
/// that separately, honestly).
class KhatwaLoadGate<T> extends StatelessWidget {
  /// Creates a gate over one provider's value.
  const KhatwaLoadGate({
    required this.value,
    required this.builder,
    required this.skeleton,
    required this.onRetry,
    this.delay = const Duration(milliseconds: 300),
    this.errorTitle,
    this.errorDetail,
    super.key,
  });

  /// The provider's value being watched.
  final AsyncValue<T> value;

  /// Builds the real content from the data.
  final Widget Function(BuildContext context, T data) builder;

  /// The placeholder, drawn after [delay] while the first read is in flight.
  final Widget skeleton;

  /// Re-runs the failed read (usually `ref.invalidate(provider)`).
  final VoidCallback onRetry;

  /// How long a read may take before a skeleton is worth showing.
  final Duration delay;

  /// The error's title. Defaults to the generic «حدث خطأ».
  final String? errorTitle;

  /// The error's detail line. Defaults to the honest «تعذّر التحميل…» sentence.
  final String? errorDetail;

  @override
  Widget build(BuildContext context) {
    if (value.hasValue) return builder(context, value.requireValue);
    return KhatwaLoadingPlaceholder(
      failed: value.hasError,
      skeleton: skeleton,
      onRetry: onRetry,
      delay: delay,
      errorTitle: errorTitle,
      errorDetail: errorDetail,
    );
  }
}
