import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The one quiet offline marker on the wird card: centred at its top, no
/// icon and no extra explanation. The screen itself already shows the saved
/// data and the member knows the controls work offline.
class OfflineSavedLabel extends StatelessWidget {
  const OfflineSavedLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      key: const ValueKey('offline-saved-label'),
      child: Text(
        l10n.offlineSavedLabel,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.8),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}
