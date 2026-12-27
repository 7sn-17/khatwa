import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The fixed brand accents of the approved reader chrome preview.
const Color kReaderEmerald = Color(0xFF0E5A4F);
const Color kReaderEmeraldBright = Color(0xFF2FBF9B);
const Color kReaderGold = Color(0xFFC08A2E);
const Color kReaderGoldText = Color(0xFF9C6D1C);

/// The height the floating progress pill keeps clear at the bottom.
const double kReaderBottomBarHeight = 74;

/// The chrome's foreground for [theme].
Color readerChromeFg(ReaderTheme theme) =>
    theme.glassDark ? Colors.white : const Color(0xFF17302A);

/// The reader's calm glass surface: no drop shadow, one thin luminous border,
/// tinted harmoniously by the reader theme.
///
/// Small chrome elements keep a light blur (sigma 18) so the page still shows
/// through softly without the heavy save-layer cost of the old sigma-46 glass.
/// Large overlays and the floating recitation card pass [blurred] false and
/// use the same theme-tinted surface flat, which keeps opening the tafsir /
/// reciter sheets and ticking recitation progress smooth on every device.
class ReaderGlass extends StatelessWidget {
  const ReaderGlass({
    required this.theme,
    required this.radius,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.blurred = true,
    super.key,
  });

  final ReaderTheme theme;
  final double radius;
  final Widget child;
  final EdgeInsets padding;

  /// Whether this surface uses the light backdrop blur.
  final bool blurred;

  @override
  Widget build(BuildContext context) {
    final dark = theme.glassDark;
    final border = Color.lerp(Colors.white, theme.accent, 0.11)!;
    final List<Color> colors;
    if (blurred) {
      final tintedTop = Color.lerp(
        Colors.white,
        theme.accent,
        dark ? 0.10 : 0.04,
      )!;
      final tintedBottom = Color.lerp(
        Colors.white,
        theme.accent,
        dark ? 0.06 : 0.02,
      )!;
      colors = <Color>[
        tintedTop.withValues(alpha: dark ? 0.26 : 0.82),
        tintedBottom.withValues(alpha: dark ? 0.14 : 0.68),
      ];
    } else {
      // Opaque-enough theme paper for overlays that carry read-heavy content
      // or update while the player ticks; nothing behind them needs blurring.
      final topBase = dark ? theme.paper : Colors.white;
      final bottomBase = dark ? theme.bg.last : theme.bg.first;
      final solidTop = Color.lerp(topBase, theme.accent, dark ? 0.10 : 0.03)!;
      final solidBottom = Color.lerp(
        bottomBase,
        theme.accent,
        dark ? 0.05 : 0.02,
      )!;
      colors = <Color>[
        solidTop.withValues(alpha: dark ? 0.97 : 0.98),
        solidBottom.withValues(alpha: dark ? 0.95 : 0.97),
      ];
    }
    final surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: blurred ? Alignment.topCenter : Alignment.topLeft,
          end: blurred ? Alignment.bottomCenter : Alignment.bottomRight,
          colors: colors,
        ),
        border: Border.all(
          color: border.withValues(alpha: dark ? 0.28 : 0.88),
          width: blurred ? 0.8 : 1,
        ),
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: blurred
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: surface,
            )
          : surface,
    );
  }
}

TextStyle _ui(
  double size,
  Color color, [
  FontWeight weight = FontWeight.w500,
  double height = 1.2,
]) => TextStyle(
  fontFamily: 'IBM Plex Sans Arabic',
  fontSize: size,
  fontWeight: weight,
  height: height,
  color: color,
);

/// The floating top chrome: close circle, title capsule, tools capsule.
///
/// The gap between the title capsule and the tools capsule is exactly 6dp.
class ReaderChromeTopBar extends StatelessWidget {
  const ReaderChromeTopBar({
    required this.page,
    required this.bookmarked,
    required this.menuActive,
    required this.theme,
    required this.onClose,
    required this.onToggleBookmark,
    required this.onShowBookmarks,
    required this.onShare,
    required this.onOpenMenu,
    super.key,
  });

  final int page;
  final bool bookmarked;
  final bool menuActive;
  final ReaderTheme theme;
  final VoidCallback onClose;
  final VoidCallback onToggleBookmark;
  final VoidCallback onShowBookmarks;
  final VoidCallback onShare;
  final VoidCallback onOpenMenu;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fg = readerChromeFg(theme);
    final names = mushafSurahNames(l10n);
    final surah = mushafSurahOfPage(page);
    final name = surah >= 1 && surah <= names.length ? names[surah - 1] : '';
    final title = l10n.mushafSurahName(name);
    final pageLabel = l10n.readerPageOf(l10n.page, page, kMushafPageCount);
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Row(
          children: <Widget>[
            _GlassCircleButton(
              theme: theme,
              icon: LucideIcons.x,
              tooltip: l10n.commonClose,
              onTap: onClose,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: ReaderGlass(
                        theme: theme,
                        radius: 23,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _ui(14.5, fg, FontWeight.w700),
                            ),
                            Text(
                              pageLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _ui(10.5, fg.withValues(alpha: 0.66)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ReaderGlass(
                      theme: theme,
                      radius: 21,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _GlassIconAction(
                            icon: bookmarked ? Lu.bookMarked : Lu.bookmark,
                            color: bookmarked ? kReaderGold : fg,
                            tooltip: bookmarked
                                ? l10n.bookmarkRemove
                                : l10n.bookmarkAdd,
                            onTap: onToggleBookmark,
                            onLongPress: onShowBookmarks,
                          ),
                          const SizedBox(width: 12),
                          _GlassIconAction(
                            icon: Lu.share2,
                            color: fg,
                            tooltip: l10n.readerSharePage,
                            onTap: onShare,
                          ),
                          const SizedBox(width: 12),
                          _GlassIconAction(
                            icon: LucideIcons.moreVertical,
                            color: menuActive ? kReaderEmeraldBright : fg,
                            tooltip: l10n.readerMore,
                            active: menuActive,
                            onTap: onOpenMenu,
                          ),
                        ],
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

/// Polished press feedback for the reader chrome: a rounded/circular wash
/// plus a small spring-like scale, never a square Material ripple that spills
/// past the glass capsule.
class _ChromePress extends StatefulWidget {
  const _ChromePress({
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.radius = 21,
    this.circle = false,
    this.pressedColor = const Color(0x1F000000),
    this.pressedScale = 0.93,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final bool circle;
  final Color pressedColor;
  final double pressedScale;

  @override
  State<_ChromePress> createState() => _ChromePressState();
}

class _ChromePressState extends State<_ChromePress> {
  bool _pressed = false;
  bool _cancelled = false;

  void _setPressed(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    if (!enabled) return widget.child;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final shape = widget.circle
        ? const BoxDecoration(shape: BoxShape.circle)
        : BoxDecoration(borderRadius: BorderRadius.circular(widget.radius));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        _cancelled = false;
        _setPressed(true);
      },
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () {
        _cancelled = true;
        _setPressed(false);
      },
      onTap: widget.onTap == null
          ? null
          : () {
              if (_cancelled) return;
              widget.onTap!.call();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _setPressed(false);
              widget.onLongPress!.call();
            },
      child: AnimatedScale(
        scale: _pressed && !reduce ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  curve: Curves.easeOut,
                  decoration: shape.copyWith(
                    color: _pressed
                        ? widget.pressedColor
                        : widget.pressedColor.withValues(alpha: 0),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  const _GlassCircleButton({
    required this.theme,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final ReaderTheme theme;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = readerChromeFg(theme);
    return ReaderGlass(
      theme: theme,
      radius: 21,
      child: Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          child: _ChromePress(
            onTap: onTap,
            circle: true,
            radius: 21,
            pressedColor: fg.withValues(alpha: 0.14),
            child: SizedBox(
              width: 42,
              height: 42,
              child: Icon(icon, size: 19, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassIconAction extends StatelessWidget {
  const _GlassIconAction({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
    this.onLongPress,
    this.active = false,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: _ChromePress(
          onTap: onTap,
          onLongPress: onLongPress,
          circle: true,
          radius: 18,
          pressedColor: color.withValues(alpha: 0.14),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: active
                ? Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: kReaderEmeraldBright.withValues(alpha: 0.28),
                    ),
                    child: Icon(icon, size: 19, color: color),
                  )
                : Icon(icon, size: 19, color: color),
          ),
        ),
      ),
    );
  }
}

/// The glass three-dot menu panel.
class ReaderMenuPanel extends StatelessWidget {
  const ReaderMenuPanel({
    required this.theme,
    required this.currentThemeLabel,
    required this.onAppearance,
    required this.onGoToPage,
    required this.onBookmarks,
    required this.onTafsir,
    required this.onRecitation,
    required this.onCopyPage,
    required this.onSettings,
    super.key,
  });

  final ReaderTheme theme;
  final String currentThemeLabel;
  final VoidCallback onAppearance;
  final VoidCallback onGoToPage;
  final VoidCallback onBookmarks;
  final VoidCallback onTafsir;
  final VoidCallback onRecitation;
  final VoidCallback onCopyPage;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fg = readerChromeFg(theme);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final width = math.min(screenWidth - 32, 238 + (scale - 1) * 80);
    final items = <_MenuEntry>[
      _MenuEntry(
        icon: LucideIcons.palette,
        label: l10n.readerAppearance,
        trailing: currentThemeLabel,
        onTap: onAppearance,
      ),
      _MenuEntry(icon: Lu.search, label: l10n.goToPage, onTap: onGoToPage),
      _MenuEntry(
        icon: LucideIcons.bookmark,
        label: l10n.mushafBookmarksTab,
        onTap: onBookmarks,
      ),
      _MenuEntry(icon: Lu.bookOpen, label: l10n.tafsirTitle, onTap: onTafsir),
      _MenuEntry(
        icon: LucideIcons.headphones,
        label: l10n.readerMenuRecitation,
        onTap: onRecitation,
      ),
      _MenuEntry(icon: Lu.copy, label: l10n.readerCopyPage, onTap: onCopyPage),
      _MenuEntry(
        icon: LucideIcons.settings,
        label: l10n.readerQuickSettings,
        onTap: onSettings,
      ),
    ];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.68,
      ),
      child: ReaderGlass(
        theme: theme,
        radius: 24,
        blurred: false,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: SizedBox(
          width: width,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (var i = 0; i < items.length; i++) ...<Widget>[
                  _MenuRow(entry: items[i], theme: theme),
                  if (i < items.length - 1)
                    Padding(
                      padding: const EdgeInsets.only(right: 55, left: 10),
                      child: Container(
                        height: 0.7,
                        color: fg.withValues(alpha: 0.12),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuEntry {
  const _MenuEntry({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? trailing;
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.entry, required this.theme});

  final _MenuEntry entry;
  final ReaderTheme theme;

  @override
  Widget build(BuildContext context) {
    final fg = readerChromeFg(theme);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: entry.onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: kReaderEmeraldBright.withValues(alpha: 0.16),
                ),
                child: Icon(
                  entry.icon,
                  size: 17,
                  color: theme.glassDark
                      ? kReaderEmeraldBright
                      : kReaderEmerald,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  entry.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ui(13.5, fg, FontWeight.w600),
                ),
              ),
              if (entry.trailing != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: Text(
                    entry.trailing!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _ui(11.5, fg.withValues(alpha: 0.55)),
                  ),
                ),
              Icon(
                LucideIcons.chevronRight,
                size: 17,
                color: fg.withValues(alpha: 0.4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The reader-theme picker: sixteen preview circles, selected gold ring.
class ReaderThemePickerPanel extends StatelessWidget {
  const ReaderThemePickerPanel({
    required this.theme,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final ReaderTheme theme;
  final ReaderTheme selected;
  final ValueChanged<ReaderTheme> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fg = readerChromeFg(theme);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.55,
      ),
      child: ReaderGlass(
        theme: theme,
        radius: 26,
        blurred: false,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.palette,
                    size: 18,
                    color: theme.glassDark
                        ? kReaderEmeraldBright
                        : kReaderEmerald,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.readerAppearance,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _ui(15, fg, FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.readerThemesMushafOnly,
                    maxLines: 1,
                    style: _ui(11, fg.withValues(alpha: 0.55)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 8.0;
                  final columns = scale > 1.5 ? 3 : 4;
                  final itemWidth =
                      (constraints.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: 10,
                    children: <Widget>[
                      for (final candidate in kReaderThemes)
                        _ThemeChoice(
                          candidate: candidate,
                          selected: candidate.id == selected.id,
                          darkChrome: theme.glassDark,
                          fg: fg,
                          width: itemWidth,
                          onTap: () => onSelect(candidate),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.candidate,
    required this.selected,
    required this.darkChrome,
    required this.fg,
    required this.width,
    required this.onTap,
  });

  final ReaderTheme candidate;
  final bool selected;
  final bool darkChrome;
  final Color fg;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final labelColor = selected
        ? (darkChrome ? const Color(0xFFE3B95C) : kReaderGoldText)
        : fg.withValues(alpha: 0.75);
    // Exact opaque swatch colours: never blended with the glass panel or the
    // page behind it. Light circles on a light panel get a subtle ink border so
    // pale papers still separate cleanly from the surface.
    final swatch = <Color>[
      for (final color in candidate.bg) color.withValues(alpha: 1),
    ];
    final lightOnLight = !candidate.glassDark && !darkChrome;
    final borderColor = selected
        ? kReaderGold
        : lightOnLight
        ? Color.lerp(candidate.paper, candidate.ink, 0.34)!
        : fg.withValues(alpha: 0.24);
    return Semantics(
      button: true,
      selected: selected,
      label: candidate.label(l10n),
      child: InkResponse(
        onTap: onTap,
        radius: 32,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                key: ValueKey<String>('theme_swatch_${candidate.id}'),
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: swatch.last,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: swatch,
                  ),
                  border: Border.all(
                    color: borderColor,
                    width: selected ? 2.4 : (lightOnLight ? 1.2 : 1),
                  ),
                ),
                child: Center(
                  child: Text(
                    'ع',
                    style: TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: candidate.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                candidate.label(l10n),
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: _ui(
                  10.5,
                  labelColor,
                  selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The glass «الانتقال إلى صفحة» picker.
class ReaderGoToPagePanel extends StatefulWidget {
  const ReaderGoToPagePanel({
    required this.theme,
    required this.currentPage,
    required this.onConfirm,
    required this.onCancel,
    super.key,
  });

  final ReaderTheme theme;
  final int currentPage;
  final ValueChanged<int> onConfirm;
  final VoidCallback onCancel;

  @override
  State<ReaderGoToPagePanel> createState() => _ReaderGoToPagePanelState();
}

class _ReaderGoToPagePanelState extends State<ReaderGoToPagePanel> {
  late final TextEditingController _controller;
  late int _page;

  @override
  void initState() {
    super.initState();
    _page = widget.currentPage.clamp(1, kMushafPageCount);
    _controller = TextEditingController(text: '$_page');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setPage(int page, {bool updateText = true}) {
    final clamped = page.clamp(1, kMushafPageCount);
    setState(() => _page = clamped);
    if (updateText && _controller.text != '$clamped') {
      _controller.value = TextEditingValue(
        text: '$clamped',
        selection: TextSelection.collapsed(offset: '$clamped'.length),
      );
    }
  }

  void _confirm() {
    final page = int.tryParse(_controller.text.trim());
    if (page == null || page < 1 || page > kMushafPageCount) {
      final l10n = AppLocalizations.of(context);
      KhatwaToast.show(
        context,
        title: l10n.invalidPageTitle,
        detail: l10n.invalidPageDetail,
        type: ToastType.error,
        icon: Lu.bookOpen,
      );
      return;
    }
    widget.onConfirm(page);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = widget.theme;
    final fg = readerChromeFg(theme);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final names = mushafSurahNames(l10n);
    final surah = mushafSurahOfPage(_page);
    final name = surah >= 1 && surah <= names.length ? names[surah - 1] : '';
    final juz = mushafJuzOfPage(_page);
    final surahLine =
        '${l10n.mushafSurahName(name)} · ${l10n.juz} ${arabicDigits(juz)}';
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: math.max(
          220,
          MediaQuery.sizeOf(context).height -
              MediaQuery.viewInsetsOf(context).bottom -
              130,
        ),
      ),
      child: ReaderGlass(
        theme: theme,
        radius: 26,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active.withValues(alpha: 0.16),
                    ),
                    child: Icon(Lu.search, size: 17, color: active),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.goToPage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _ui(15, fg, FontWeight.w700),
                    ),
                  ),
                  _GlassIconAction(
                    icon: LucideIcons.x,
                    color: fg.withValues(alpha: 0.6),
                    tooltip: l10n.commonClose,
                    onTap: widget.onCancel,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: fg.withValues(alpha: 0.08),
                  border: Border.all(color: active.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    SizedBox(
                      width: 88,
                      child: TextField(
                        controller: _controller,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                        style: _ui(26, fg, FontWeight.w700, 1.1),
                        cursorColor: active,
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(3),
                        ],
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null &&
                              parsed >= 1 &&
                              parsed <= kMushafPageCount) {
                            _setPage(parsed, updateText: false);
                          }
                        },
                        onSubmitted: (_) => _confirm(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      l10n.readerPageOfTotal(kMushafPageCount),
                      style: _ui(13, fg.withValues(alpha: 0.55)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                surahLine,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: _ui(12, active, FontWeight.w600),
              ),
              const SizedBox(height: 12),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  activeTrackColor: active,
                  inactiveTrackColor: fg.withValues(alpha: 0.18),
                  thumbColor: active,
                  overlayColor: active.withValues(alpha: 0.16),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 8,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 16,
                  ),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: Slider(
                  value: _page.toDouble(),
                  min: 1,
                  max: kMushafPageCount.toDouble(),
                  divisions: kMushafPageCount - 1,
                  onChanged: (value) => _setPage(value.round()),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text('1', style: _ui(11, fg.withValues(alpha: 0.5))),
                    Text(
                      '$kMushafPageCount',
                      style: _ui(11, fg.withValues(alpha: 0.5)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _GlassActionButton(
                      height: 46,
                      radius: 16,
                      onTap: _confirm,
                      gradient: const LinearGradient(
                        colors: <Color>[kReaderEmerald, Color(0xFF12836F)],
                      ),
                      child: Text(
                        l10n.readerGo,
                        style: _ui(15, Colors.white, FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _GlassActionButton(
                    height: 46,
                    radius: 16,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    color: fg.withValues(alpha: 0.08),
                    onTap: widget.onCancel,
                    child: Text(
                      l10n.cancel,
                      style: _ui(
                        14,
                        fg.withValues(alpha: 0.8),
                        FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassActionButton extends StatelessWidget {
  const _GlassActionButton({
    required this.height,
    required this.radius,
    required this.onTap,
    required this.child,
    this.gradient,
    this.color,
    this.padding = EdgeInsets.zero,
  });

  final double height;
  final double radius;
  final VoidCallback onTap;
  final Widget child;
  final Gradient? gradient;
  final Color? color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return _ChromePress(
      onTap: onTap,
      radius: radius,
      pressedColor: Colors.white.withValues(alpha: 0.16),
      pressedScale: 0.97,
      child: Container(
        height: height,
        padding: padding,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: gradient,
          color: color,
        ),
        child: child,
      ),
    );
  }
}

/// The floating glass progress pill: settings, emerald scrubber, page number.
class ReaderProgressPill extends StatefulWidget {
  const ReaderProgressPill({
    required this.theme,
    required this.page,
    required this.onSeek,
    required this.onSeekStart,
    required this.onSeekEnd,
    required this.onQuickSettings,
    super.key,
  });

  final ReaderTheme theme;
  final int page;
  final ValueChanged<int> onSeek;
  final VoidCallback onSeekStart;
  final VoidCallback onSeekEnd;
  final VoidCallback onQuickSettings;

  @override
  State<ReaderProgressPill> createState() => _ReaderProgressPillState();
}

class _ReaderProgressPillState extends State<ReaderProgressPill> {
  late final ValueNotifier<int> _shownPage = ValueNotifier<int>(widget.page);

  @override
  void didUpdateWidget(covariant ReaderProgressPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      _shownPage.value = widget.page;
    }
  }

  @override
  void dispose() {
    _shownPage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = widget.theme;
    final fg = readerChromeFg(theme);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    return ReaderGlass(
      theme: theme,
      radius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: <Widget>[
          Tooltip(
            message: l10n.readerQuickSettings,
            child: Semantics(
              button: true,
              label: l10n.readerQuickSettings,
              child: _ChromePress(
                onTap: widget.onQuickSettings,
                circle: true,
                radius: 20,
                pressedColor: fg.withValues(alpha: 0.14),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Lu.slidersHorizontal,
                    size: 20,
                    color: fg.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _ReaderPageScrubber(
              page: widget.page,
              theme: theme,
              onPreview: (page) => _shownPage.value = page,
              onSeek: widget.onSeek,
              onSeekStart: widget.onSeekStart,
              onSeekEnd: widget.onSeekEnd,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: active.withValues(alpha: theme.glassDark ? 0.22 : 0.12),
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: _shownPage,
              builder: (context, page, _) =>
                  Text('$page', style: _ui(13, active, FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReaderPageScrubber extends StatefulWidget {
  const _ReaderPageScrubber({
    required this.page,
    required this.theme,
    required this.onPreview,
    required this.onSeek,
    required this.onSeekStart,
    required this.onSeekEnd,
  });

  final int page;
  final ReaderTheme theme;
  final ValueChanged<int> onPreview;
  final ValueChanged<int> onSeek;
  final VoidCallback onSeekStart;
  final VoidCallback onSeekEnd;

  @override
  State<_ReaderPageScrubber> createState() => _ReaderPageScrubberState();
}

class _ReaderPageScrubberState extends State<_ReaderPageScrubber> {
  double? _seeking;
  int _labelPage = 0;
  String? _label;

  String _labelFor(int page) {
    final cached = _label;
    if (cached != null && _labelPage == page) return cached;
    final l10n = AppLocalizations.of(context);
    _labelPage = page;
    return _label = l10n.readerPageOf(l10n.page, page, kMushafPageCount);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final fg = readerChromeFg(theme);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final value = (_seeking ?? widget.page.toDouble()).clamp(
      1.0,
      kMushafPageCount.toDouble(),
    );
    final sliderTheme = SliderTheme.of(context).copyWith(
      trackHeight: 4,
      activeTrackColor: active,
      inactiveTrackColor: fg.withValues(alpha: 0.18),
      thumbColor: active,
      overlayColor: active.withValues(alpha: 0.16),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      showValueIndicator: ShowValueIndicator.never,
    );
    return RepaintBoundary(
      child: SliderTheme(
        data: sliderTheme,
        child: Slider(
          value: value,
          min: 1,
          max: kMushafPageCount.toDouble(),
          divisions: kMushafPageCount - 1,
          label: _labelFor(value.round()),
          onChanged: (next) {
            final page = next.round();
            setState(() => _seeking = next);
            widget.onPreview(page);
          },
          onChangeStart: (_) => widget.onSeekStart(),
          onChangeEnd: (next) {
            final page = next.round();
            setState(() => _seeking = null);
            widget.onPreview(page);
            widget.onSeek(page);
            widget.onSeekEnd();
          },
        ),
      ),
    );
  }
}
