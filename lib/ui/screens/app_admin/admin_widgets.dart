import 'dart:async';

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The dashboard's shared pieces: the search field, the list/grid toggle, the
/// small badges and cards, the stepper, and the three quiet states.
///
/// Everything reads the design tokens, so the dashboard looks like the rest of
/// Khatwa in both themes and never hardcodes a colour.

/// Tabular figures — a counter never jitters as it changes.
const List<FontFeature> kAdminTabular = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// A search field that waits for a brief pause in typing before it asks the
/// server anything (spec §12: never one query per keystroke).
class AdminSearchField extends StatefulWidget {
  /// Creates the field.
  const AdminSearchField({
    required this.hint,
    required this.onChanged,
    super.key,
  });

  /// The placeholder (already localized).
  final String hint;

  /// Called with the trimmed text once typing pauses, and immediately on clear.
  final ValueChanged<String> onChanged;

  @override
  State<AdminSearchField> createState() => _AdminSearchFieldState();
}

class _AdminSearchFieldState extends State<AdminSearchField> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    // 350 ms is below the threshold where a search feels laggy and well above
    // the gap between two keystrokes.
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => widget.onChanged(value.trim()),
    );
    setState(() {});
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    widget.onChanged('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final hasText = _controller.text.isNotEmpty;
    return Container(
      height: 48,
      padding: const EdgeInsetsDirectional.only(start: 14, end: 6),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
      ),
      child: Row(
        children: <Widget>[
          Icon(LucideIcons.search, size: 18, color: t.muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _controller,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 14,
                color: t.ink,
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: widget.hint,
                hintStyle: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13,
                  color: t.muted,
                ),
              ),
            ),
          ),
          if (hasText)
            IconButton(
              onPressed: _clear,
              tooltip: l10n.adminDashClearSearch,
              icon: Icon(LucideIcons.x, size: 18, color: t.muted),
            ),
        ],
      ),
    );
  }
}

/// The two-button segmented control beside the search: list and grid.
///
/// Toggling it is free — it changes no data, so it never asks the server
/// anything.
class AdminViewToggle extends StatelessWidget {
  /// Creates the toggle.
  const AdminViewToggle({
    required this.mode,
    required this.onChanged,
    super.key,
  });

  /// The current mode.
  final AdminListMode mode;

  /// Called when the mode changes.
  final ValueChanged<AdminListMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
      ),
      child: Row(
        children: <Widget>[
          _ToggleButton(
            icon: LucideIcons.list,
            label: l10n.adminDashList,
            selected: mode == AdminListMode.list,
            onPressed: () => onChanged(AdminListMode.list),
          ),
          _ToggleButton(
            icon: LucideIcons.layoutGrid,
            label: l10n.adminDashGrid,
            selected: mode == AdminListMode.grid,
            onPressed: () => onChanged(AdminListMode.grid),
          ),
        ],
      ),
    );
  }
}

class _ToggleButton extends StatelessWidget {
  const _ToggleButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(9),
        child: AnimatedContainer(
          duration: KhatwaMotion.control,
          curve: Curves.easeOutCubic,
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: selected ? t.card : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 18, color: selected ? t.ink : t.muted),
        ),
      ),
    );
  }
}

/// A small state pill. Colour is never the only signal: the pill always carries
/// its word too (spec §3).
class AdminBadge extends StatelessWidget {
  /// Creates a badge.
  const AdminBadge({
    required this.label,
    this.tone = AdminBadgeTone.neutral,
    super.key,
  });

  /// The word.
  final String label;

  /// Which colour pair to use.
  final AdminBadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final (Color bg, Color fg) = switch (tone) {
      AdminBadgeTone.neutral => (t.soft, t.muted),
      AdminBadgeTone.gold => (t.goldSoft, t.goldText),
      AdminBadgeTone.danger => (t.danger.withValues(alpha: 0.12), t.danger),
      AdminBadgeTone.ok => (t.ok.withValues(alpha: 0.14), t.ok),
    };
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 9,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      ),
      child: Text(
        label,
        softWrap: true,
        style: TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontSize: 11,
          height: 1.7,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

/// The badge tones.
enum AdminBadgeTone {
  /// A quiet fact.
  neutral,

  /// A privileged state (the owner, an app admin).
  gold,

  /// A blocked state.
  danger,

  /// A settled outcome.
  ok,
}

/// One headline number: label, value, and one quiet icon.
///
/// `hero` is the deep-green lead card; `wide` is a horizontal card for a
/// full-width metric. Every variant grows with its label and scales its own
/// number down rather than clipping or ellipsising it at large system fonts.
class AdminStatCard extends StatelessWidget {
  /// Creates a card.
  const AdminStatCard({
    required this.label,
    required this.value,
    required this.icon,
    this.hero = false,
    this.wide = false,
    super.key,
  });

  /// The small label under the number.
  final String label;

  /// The number itself.
  final String value;

  /// One outline glyph.
  final IconData icon;

  /// Whether this is the deep-green hero (the completed khatmahs).
  final bool hero;

  /// Whether this is the full-width horizontal card (total pages).
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final ink = hero ? const Color(0xFFF3FBF8) : t.ink;
    final sub = hero ? const Color(0xFFB9D8CE) : t.muted;
    final iconColor = hero ? const Color(0xFFE7C26E) : t.pri;
    final iconTile = Container(
      width: wide ? 44 : 40,
      height: wide ? 44 : 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: hero ? Colors.white.withValues(alpha: 0.12) : t.soft,
        borderRadius: BorderRadius.circular(14),
        border: hero
            ? Border.all(color: Colors.white.withValues(alpha: 0.12))
            : null,
      ),
      child: Icon(icon, size: wide ? 21 : 19, color: iconColor),
    );
    final cardDecoration = BoxDecoration(
      gradient: hero
          ? const LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: <Color>[Color(0xFF115E52), Color(0xFF0A3A33)],
            )
          : null,
      color: hero ? null : t.card,
      border: hero
          ? Border.all(color: Colors.white.withValues(alpha: 0.08))
          : Border.all(color: t.line),
      borderRadius: BorderRadius.circular(22),
      boxShadow: hero
          ? <BoxShadow>[
              BoxShadow(
                color: KhatwaColors.hero.withValues(
                  alpha: t.isDark ? 0.30 : 0.18,
                ),
                blurRadius: 22,
                offset: const Offset(0, 10),
                spreadRadius: -8,
              ),
            ]
          : null,
    );
    if (wide) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: cardDecoration,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            iconTile,
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                softWrap: true,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  color: t.ink,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              fit: FlexFit.loose,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 30,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                    fontFeatures: kAdminTabular,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: EdgeInsets.all(hero ? 18 : 16),
      decoration: cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          iconTile,
          SizedBox(height: hero ? 18 : 14),
          SizedBox(
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: hero ? 38 : 29,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: kAdminTabular,
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            softWrap: true,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: hero ? 13.5 : 12.5,
              height: 1.55,
              fontWeight: hero ? FontWeight.w600 : FontWeight.w500,
              color: sub,
            ),
          ),
        ],
      ),
    );
  }
}

/// A number with − and + steppers. The value changes in place; nothing rolls.
class AdminStepper extends StatelessWidget {
  /// Creates a stepper.
  const AdminStepper({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    super.key,
  });

  /// The current number.
  final int value;

  /// The smallest allowed value.
  final int min;

  /// The largest allowed value.
  final int max;

  /// Called with the new number.
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: <Widget>[
        _StepButton(
          icon: LucideIcons.minus,
          label: l10n.adminDashDecrease,
          onPressed: value > min ? () => onChanged(value - 1) : null,
          color: t.pri,
          background: t.soft,
        ),
        Expanded(
          child: Center(
            child: Text(
              '$value',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 30,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: t.ink,
                fontFeatures: kAdminTabular,
              ),
            ),
          ),
        ),
        _StepButton(
          icon: LucideIcons.plus,
          label: l10n.adminDashIncrease,
          onPressed: value < max ? () => onChanged(value + 1) : null,
          color: t.pri,
          background: t.soft,
        ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.color,
    required this.background,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: background, shape: BoxShape.circle),
          child: Icon(
            icon,
            size: 20,
            color: onPressed == null ? background : color,
          ),
        ),
      ),
    );
  }
}

/// A quiet centred line: what is empty, or that a read failed.
class AdminNotice extends StatelessWidget {
  /// Creates a notice.
  const AdminNotice({
    required this.message,
    this.icon,
    this.onRetry,
    super.key,
  });

  /// The one sentence.
  final String message;

  /// An optional glyph.
  final IconData? icon;

  /// When set, an «إعادة المحاولة» button follows.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 26, color: t.muted),
            const SizedBox(height: 10),
          ],
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13.5,
              height: 1.7,
              color: t.muted,
            ),
          ),
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: 14),
            TextButton(
              onPressed: onRetry,
              child: Text(
                l10n.adminDashRetry,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.pri,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The calm spinner a section shows while its first page loads.
class AdminLoading extends StatelessWidget {
  /// Creates the spinner.
  const AdminLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(child: KhatwaSpinner(color: t.pri, size: 22)),
    );
  }
}

/// The footer of an incremental list: a spinner while a page is in flight.
class AdminListFooter extends StatelessWidget {
  /// Creates the footer.
  const AdminListFooter({required this.loading, super.key});

  /// Whether another page is loading.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (!loading) return const SizedBox(height: 8);
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(child: KhatwaSpinner(color: t.pri, size: 18)),
    );
  }
}

/// A small action button used inside cards (`إزالة`, `حظر`, …).
class AdminCardAction extends StatelessWidget {
  /// Creates the button.
  const AdminCardAction({
    required this.label,
    required this.onPressed,
    this.icon,
    this.danger = false,
    this.busy = false,
    super.key,
  });

  /// The label.
  final String label;

  /// The action; null disables it.
  final VoidCallback? onPressed;

  /// An optional glyph.
  final IconData? icon;

  /// Danger styling.
  final bool danger;

  /// Shows a spinner instead of the label while the server answers.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final fg = danger ? t.danger : t.pri;
    final bg = danger ? t.danger.withValues(alpha: 0.10) : t.soft;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
      child: InkWell(
        onTap: busy ? null : onPressed,
        borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (busy)
                  KhatwaSpinner(color: fg, size: 15)
                else if (icon != null)
                  Icon(icon, size: 15, color: fg),
                if (busy || icon != null) const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    softWrap: true,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 12.5,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The head of a dashboard sheet: a title and a round close button.
class AdminSheetHeader extends StatelessWidget {
  /// Creates the header.
  const AdminSheetHeader({required this.title, super.key});

  /// The sheet's title.
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
        ),
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          tooltip: l10n.adminDashClose,
          icon: Icon(LucideIcons.x, size: 20, color: t.muted),
        ),
      ],
    );
  }
}

/// A hairline row inside a sheet or card: a label and a value.
class AdminFactRow extends StatelessWidget {
  /// Creates a fact row.
  const AdminFactRow({required this.label, required this.value, super.key});

  /// The label.
  final String label;

  /// The value.
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              color: t.muted,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: t.ink,
                fontFeatures: kAdminTabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
