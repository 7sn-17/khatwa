import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A clean, pure-Dart header for the supplication screens.
///
/// No image, no gradient placeholder, no boxed back button and no border:
/// just a centred title and subtitle on the page ground, with a plain back
/// control above them. Used by «أبواب الأدعية» and every dua category screen.
class DuaScreenHeader extends StatelessWidget {
  /// Creates the header.
  const DuaScreenHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.subtitle,
  });

  /// Centred page title.
  final String title;

  /// Centred subtitle under [title].
  final String? subtitle;

  /// Called by the clean back control.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final sub = subtitle?.trim();
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 54, vertical: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      height: 1.35,
                      color: t.ink,
                    ),
                  ),
                  if (sub != null && sub.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      sub,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13.5,
                        height: 1.5,
                        color: t.muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      width: 34,
                      height: 3,
                      decoration: BoxDecoration(
                        color: t.gold.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              child: IconButton(
                key: const ValueKey('dua_screen_back'),
                onPressed: onBack,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: Icon(Lu.arrowLeft, color: t.ink, size: 23),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
