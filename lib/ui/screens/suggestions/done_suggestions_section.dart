import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// «تم تنفيذها» at the bottom of the board: closed by default, and never mixed
/// into the active list.
///
/// The cards inside keep the card's own layout — category and «تم تنفيذها»
/// badge, title, body, the centred like — with **no** rank circle and no
/// «الأكثر طلباً»: a position in like order means nothing once it ships.
class DoneSuggestionsSection extends StatelessWidget {
  /// Builds the bar and, when open, its cards.
  const DoneSuggestionsSection({
    required this.open,
    required this.onToggle,
    required this.items,
    required this.count,
    required this.cardBuilder,
    required this.hasMore,
    required this.loadingMore,
    required this.onLoadMore,
    super.key,
  });

  /// Whether the section is expanded.
  final bool open;

  /// Opens or closes it.
  final VoidCallback onToggle;

  /// The implemented suggestions loaded so far.
  final List<Suggestion> items;

  /// The server's implemented count (one of the three headline numbers).
  final int count;

  /// Builds one implemented card (the screen owns the like and the admin
  /// tools, exactly as it does for the active list).
  final Widget Function(BuildContext context, Suggestion suggestion)
  cardBuilder;

  /// Whether the server has another page of implemented suggestions.
  final bool hasMore;

  /// Whether a further page is in flight.
  final bool loadingMore;

  /// Asks for the next page.
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: open,
          child: KhatwaPressScale(
            pressedScale: 0.985,
            child: GestureDetector(
              onTap: onToggle,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: t.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: t.line),
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: t.soft,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(LucideIcons.check, size: 22, color: t.pri),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.suggestionsDoneBar,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: t.ink,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.suggestionsDoneBarBody,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.7,
                              color: t.muted,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      constraints: const BoxConstraints(minWidth: 28),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: t.soft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: t.pri,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 300),
                      child: Icon(
                        LucideIcons.chevronDown,
                        size: 20,
                        color: t.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox(width: double.infinity),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: items.isEmpty
                ? KhatwaEmptyState(
                    icon: LucideIcons.check,
                    title: l10n.suggestionsDoneEmptyTitle,
                    detail: l10n.suggestionsDoneEmptyBody,
                    compact: true,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (final item in items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: cardBuilder(context, item),
                        ),
                      if (hasMore)
                        Center(
                          child: KhatwaOutlineButton(
                            label: l10n.suggestionsLoadMore,
                            onPressed: loadingMore ? null : onLoadMore,
                          ),
                        ),
                    ],
                  ),
          ),
          crossFadeState: open
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 250),
          sizeCurve: Curves.easeOutCubic,
        ),
      ],
    );
  }
}
