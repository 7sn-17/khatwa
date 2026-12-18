import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Temporary destination for a «عُدّة» section that is not built yet
/// (prayer times, adhkar): the section's 3D icon, its name, and
/// «قريباً بإذن الله», with back returning to the gateway.
///
/// When the real feature lands, the shell swaps this widget for the
/// real screen on the same route — the gateway does not change.
class UddaPlaceholderScreen extends StatelessWidget {
  const UddaPlaceholderScreen({
    super.key,
    required this.title,
    required this.asset,
  });

  final String title;

  /// The section's bundled 3D icon (same file as its gateway card).
  final String asset;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: tokens.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(
                  // RTL: back points right. Directionality decides, so
                  // this stays correct if English ever ships.
                  Directionality.of(context) == TextDirection.rtl
                      ? LucideIcons.arrowRight
                      : LucideIcons.arrowLeft,
                  color: tokens.ink,
                ),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
                child: Column(
                  children: <Widget>[
                    const SizedBox(height: 48),
                    Image.asset(
                      asset,
                      width: 168,
                      height: 168,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stack) =>
                          const SizedBox(width: 168, height: 168),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.uddaComingSoon,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
