import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The admin's own filter over the active list.
///
/// It is **not** a public tab: a regular member never sees it, and «الكل» here
/// means the active board (implemented suggestions stay in their own section).
enum SuggestionsAdminFilter {
  /// Every active suggestion.
  all,

  /// Only the new ones.
  fresh,

  /// Only the ones being worked on.
  inProgress,
}

/// «وضع المشرف» — drawn **only** for an app admin, and only while the dashboard
/// says so.
///
/// It is a preview switch, not a permission: turning it off hides the tools and
/// changes nothing on the server.
class AdminModePanel extends StatelessWidget {
  /// Builds the panel.
  const AdminModePanel({
    required this.enabled,
    required this.onEnabledChanged,
    required this.filter,
    required this.onFilterChanged,
    required this.allCount,
    required this.newCount,
    required this.inProgressCount,
    super.key,
  });

  /// Whether the management tools are showing.
  final bool enabled;

  /// Turns them on or off.
  final ValueChanged<bool> onEnabledChanged;

  /// The admin work-list filter.
  final SuggestionsAdminFilter filter;

  /// Changes the filter.
  final ValueChanged<SuggestionsAdminFilter> onFilterChanged;

  /// How many active suggestions there are.
  final int allCount;

  /// How many are new.
  final int newCount;

  /// How many are being worked on.
  final int inProgressCount;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final wash = Color.alphaBlend(
      KhatwaColors.gold.withValues(alpha: t.isDark ? 0.14 : 0.08),
      t.card,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: enabled ? wash : t.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: enabled ? KhatwaColors.gold2 : t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: enabled ? t.goldSoft : t.soft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  LucideIcons.shield,
                  size: 20,
                  color: enabled ? t.goldText : t.pri,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        l10n.suggestionsAdminPanel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _StatePill(enabled: enabled),
                  ],
                ),
              ),
              // Themed globally (gold thumb, emerald track), like every switch.
              Switch(value: enabled, onChanged: onEnabledChanged),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            enabled
                ? l10n.suggestionsAdminPanelBodyOn
                : l10n.suggestionsAdminPanelBodyOff,
            style: TextStyle(
              fontSize: 12,
              height: 1.8,
              color: t.muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          if (enabled) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: _FilterChip(
                    label: l10n.suggestionsAdminFilterAll,
                    count: allCount,
                    selected: filter == SuggestionsAdminFilter.all,
                    onTap: () => onFilterChanged(SuggestionsAdminFilter.all),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _FilterChip(
                    label: l10n.suggestionsAdminFilterNew,
                    count: newCount,
                    selected: filter == SuggestionsAdminFilter.fresh,
                    onTap: () => onFilterChanged(SuggestionsAdminFilter.fresh),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _FilterChip(
                    label: l10n.suggestionsAdminFilterInProgress,
                    count: inProgressCount,
                    selected: filter == SuggestionsAdminFilter.inProgress,
                    onTap: () =>
                        onFilterChanged(SuggestionsAdminFilter.inProgress),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// «مفعّل» / «موقوف».
class _StatePill extends StatelessWidget {
  const _StatePill({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: enabled ? KhatwaColors.gold : t.soft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        enabled ? l10n.suggestionsAdminOn : l10n.suggestionsAdminOff,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: enabled ? const Color(0xFF1B1405) : t.muted,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// One of the admin's three counters.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? t.soft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? t.pri.withValues(alpha: 0.35) : t.line,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? t.pri : t.muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? t.pri : t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
