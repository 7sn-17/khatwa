import 'dart:ui' as ui;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/suggestion_stats.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The board's introduction: the approved deep-green card with its three real
/// numbers.
///
/// The numbers come from `get_suggestion_stats` — never from the loaded page —
/// so "active" means the whole board, not the cards on screen right now.
class SuggestionsHero extends StatelessWidget {
  /// Builds the card from the server's snapshot.
  const SuggestionsHero({required this.stats, super.key});

  /// The three headline numbers.
  final SuggestionStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            // ~160°: deep emerald down towards the bottom corner.
            begin: Alignment(0.5, -1),
            end: Alignment(-0.5, 1),
            colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
          ),
        ),
        child: Stack(
          children: <Widget>[
            // A very quiet ring at the top edge, never competing with the text.
            Positioned(
              top: -58,
              left: -34,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 16,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.suggestionsHeroTitle,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      height: 1.6,
                      color: Colors.white,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.suggestionsHeroBody,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.9,
                      color: Color(0xFFCFE6DA),
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _Stat(
                          value: stats.active,
                          label: l10n.suggestionsStatActive,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Stat(
                          value: stats.inProgress,
                          label: l10n.suggestionsStatInProgress,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Stat(
                          value: stats.done,
                          label: l10n.suggestionsStatDone,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the three numbers: a 12% white surface and a 14% white border.
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        children: <Widget>[
          Text(
            '$value',
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontFamily: AppTheme.fontFamily,
              fontFeatures: <ui.FontFeature>[ui.FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              color: Color(0xFFCFE6DA),
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}
