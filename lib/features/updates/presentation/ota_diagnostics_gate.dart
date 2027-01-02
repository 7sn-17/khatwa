import 'dart:async';

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/updates/presentation/ota_diagnostics_card.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// Hidden access to the OTA diagnostics: a repeated long-press gesture on an
/// otherwise ordinary target (the version number in About).
///
/// Five long presses within [resetWindow] of each other open
/// [OtaDiagnosticsScreen]; nothing is visible or interactive for an ordinary
/// user, and no splash or ripple gives the gesture away.
class OtaDiagnosticsGate extends StatefulWidget {
  /// Creates the gate around [child].
  const OtaDiagnosticsGate({
    required this.child,
    this.requiredLongPresses = defaultLongPresses,
    this.resetWindow = defaultResetWindow,
    super.key,
  });

  /// The number of consecutive long presses needed to open diagnostics.
  static const int defaultLongPresses = 5;

  /// How long after one long press the next one must arrive.
  static const Duration defaultResetWindow = Duration(seconds: 6);

  /// The ordinary target widget (the version number).
  final Widget child;

  /// Number of consecutive long presses required.
  final int requiredLongPresses;

  /// Idle time after which the count resets.
  final Duration resetWindow;

  @override
  State<OtaDiagnosticsGate> createState() => _OtaDiagnosticsGateState();
}

class _OtaDiagnosticsGateState extends State<OtaDiagnosticsGate> {
  int _count = 0;
  Timer? _resetTimer;

  void _onLongPress() {
    _resetTimer?.cancel();
    _count++;
    if (_count >= widget.requiredLongPresses) {
      _count = 0;
      _openDiagnostics();
      return;
    }
    _resetTimer = Timer(widget.resetWindow, () {
      if (mounted) _count = 0;
    });
  }

  void _openDiagnostics() {
    if (!mounted) return;
    Navigator.of(
      context,
    ).push(KhatwaSubRoute<void>(builder: (_) => const OtaDiagnosticsScreen()));
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: _onLongPress,
      child: widget.child,
    );
  }
}

/// The hidden full diagnostics screen opened by [OtaDiagnosticsGate].
class OtaDiagnosticsScreen extends StatelessWidget {
  /// Creates the screen.
  const OtaDiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return KhatwaBackScope(
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
            children: <Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Material(
                    color: t.card,
                    shape: CircleBorder(side: BorderSide(color: t.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Icon(Lu.chevronRight, size: 22, color: t.ink),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const OtaDiagnosticsCard(),
            ],
          ),
        ),
      ),
    );
  }
}
