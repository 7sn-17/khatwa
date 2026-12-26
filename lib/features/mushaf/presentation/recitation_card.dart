import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/reader_chrome.dart';
import 'package:khatwa/features/mushaf/presentation/reciter_sheet.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The recitation's own card, floating over the page wherever the member puts
/// it.
///
/// It used to be a strip pinned to the bottom of the screen, and that was
/// wrong twice over: it took the page's space, and the only way to change the
/// reciter was to tap the sheikh's own name — a target nobody guesses is a
/// button (owner, 2026-12-16c). The card now:
///
/// * **floats** over the page and takes no space from it;
/// * **moves** where the member drags it, and stays there — the place is kept
///   on the device, as a fraction of the free space, so it survives a restart
///   and a rotation;
/// * names the reciter on a **real button of its own** — a pill with the
///   microphone, the name and a chevron — so changing the voice is a thing the
///   member can see;
/// * keeps the transport, the ayah it is reciting, and a hairline for how far
///   through the ayah the voice is.
class RecitationCard extends ConsumerStatefulWidget {
  /// Creates the card.
  const RecitationCard({this.bottomInset = 0, super.key});

  /// Space the card keeps clear at the bottom of the screen — the reader's own
  /// bottom strip and the system's inset — so a freshly placed card never lands
  /// on top of the chrome that stops the reading.
  final double bottomInset;

  /// Where the card's place is kept on the device (two fractions).
  static const String positionXKey = 'mushaf.recitation.card.x';
  static const String positionYKey = 'mushaf.recitation.card.y';

  /// The card's own width, before a narrow phone caps it.
  static const double preferredWidth = 344;

  /// A first guess at the card's height, used for one frame before the real
  /// one is measured, so the card never flickers off the screen.
  static const double estimatedHeight = 148;

  @override
  ConsumerState<RecitationCard> createState() => _RecitationCardState();
}

class _RecitationCardState extends ConsumerState<RecitationCard> {
  final GlobalKey _cardKey = GlobalKey();

  /// Where the card sits, as fractions of the free space around it: (1, 1) is
  /// the bottom-start corner, which is where it starts.
  Offset _fraction = const Offset(1, 1);

  Size _size = const Size(
    RecitationCard.preferredWidth,
    RecitationCard.estimatedHeight,
  );

  @override
  void initState() {
    super.initState();
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final x = prefs.getDouble(RecitationCard.positionXKey);
      final y = prefs.getDouble(RecitationCard.positionYKey);
      if (x != null && y != null) {
        _fraction = Offset(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));
      }
    } on Object {
      // A preferences store that is not there yet is not a reason to fail:
      // the card simply starts where it always does.
    }
  }

  /// Keeps the card's measured size, so the drag can clamp it inside the page.
  void _measure() {
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final next = box.size;
    if ((next.width - _size.width).abs() < 0.5 &&
        (next.height - _size.height).abs() < 0.5) {
      return;
    }
    if (mounted) setState(() => _size = next);
  }

  void _drag(Offset delta, Size bounds) {
    final free = Offset(
      math.max(1, bounds.width - _size.width),
      math.max(1, bounds.height - widget.bottomInset - _size.height),
    );
    final next = Offset(
      (_fraction.dx * free.dx + delta.dx) / free.dx,
      (_fraction.dy * free.dy + delta.dy) / free.dy,
    );
    setState(() {
      _fraction = Offset(next.dx.clamp(0.0, 1.0), next.dy.clamp(0.0, 1.0));
    });
  }

  void _remember() {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      unawaited(prefs.setDouble(RecitationCard.positionXKey, _fraction.dx));
      unawaited(prefs.setDouble(RecitationCard.positionYKey, _fraction.dy));
    } on Object {
      // Keeping the place is a convenience; losing it is not a failure.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(recitationControllerProvider);
    final controller = ref.read(recitationControllerProvider.notifier);
    final theme = resolveReaderTheme(
      ref.watch(readerThemeControllerProvider),
      Theme.of(context).brightness,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = Size(constraints.maxWidth, constraints.maxHeight);
        final width = math.min<double>(
          RecitationCard.preferredWidth,
          math.max<double>(0, bounds.width - 24),
        );
        final freeX = math.max<double>(0, bounds.width - _size.width);
        final usable = math.max<double>(0, bounds.height - widget.bottomInset);
        final freeY = math.max<double>(0, usable - _size.height);
        final left = (_fraction.dx * freeX).clamp(0.0, freeX);
        final top = (_fraction.dy * freeY).clamp(0.0, freeY);
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: left,
              top: top,
              width: width,
              child: GestureDetector(
                key: _cardKey,
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) => _drag(details.delta, bounds),
                onPanEnd: (_) => _remember(),
                onPanCancel: _remember,
                child: _Card(
                  state: state,
                  l10n: l10n,
                  theme: theme,
                  onToggle: () => unawaited(controller.toggle()),
                  onSkip: (delta) => unawaited(controller.skipVerse(delta)),
                  onClose: () => unawaited(controller.stop()),
                  onRetry: state.location == null
                      ? null
                      : () => unawaited(
                          controller.start(location: state.location!),
                        ),
                  onChooseReciter: state.failed
                      ? null
                      : () => unawaited(
                          showReciterSheet(
                            context,
                            currentId: state.reciter?.id ?? kDefaultReciterId,
                            onPick: (reciter) =>
                                unawaited(controller.setReciter(reciter)),
                          ),
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The card itself: its ground, its shadow, its three rows.
class _Card extends StatelessWidget {
  const _Card({
    required this.state,
    required this.l10n,
    required this.theme,
    required this.onToggle,
    required this.onSkip,
    required this.onClose,
    required this.onChooseReciter,
    this.onRetry,
  });

  final RecitationState state;
  final AppLocalizations l10n;
  final ReaderTheme theme;
  final VoidCallback onToggle;
  final ValueChanged<int> onSkip;
  final VoidCallback onClose;
  final VoidCallback? onChooseReciter;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.62);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final names = mushafSurahNames(l10n);
    final chapter = state.chapter;
    final surahName = chapter != null && chapter >= 1 && chapter <= names.length
        ? names[chapter - 1]
        : '';
    final ayah = state.location?.split(':').last;
    final reference = ayah == null ? surahName : '$surahName $ayah';
    return ReaderGlass(
      theme: theme,
      radius: 22,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 0),
            child: Row(
              children: <Widget>[
                // The drag affordance: the one thing on the card that says
                // "you may move me".
                Icon(Lu.ellipsisVertical, size: 16, color: muted),
                const SizedBox(width: 6),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: active.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Lu.waves, size: 16, color: active),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        state.preparing ? l10n.listenPreparing : reference,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.rowTitle(fg).copyWith(fontSize: 13.5),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        state.reciter?.label ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.meta(muted).copyWith(fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onClose,
                  tooltip: l10n.listenClose,
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  color: muted,
                  icon: const Icon(Lu.x),
                ),
              ],
            ),
          ),
          // The reciter is a control of its own, named and chevroned: the
          // member never has to guess that a sheikh's name is a button.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _ReciterButton(
                label: state.reciter?.label ?? l10n.reciters,
                theme: theme,
                enabled: onChooseReciter != null,
                onTap: onChooseReciter,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: state.failed
                ? _FailedRow(l10n: l10n, theme: theme, onRetry: onRetry)
                : _Transport(
                    state: state,
                    l10n: l10n,
                    theme: theme,
                    onToggle: onToggle,
                    onSkip: onSkip,
                  ),
          ),
          // How far through the ayah the voice is: a hairline, never a
          // second slider. Full width and 3 px so it is visible on every
          // screen density.
          SizedBox(
            width: double.infinity,
            height: 3,
            child: LinearProgressIndicator(
              key: const ValueKey('recitation_progress'),
              value: state.ayahProgress,
              minHeight: 3,
              backgroundColor: Colors.transparent,
              color: theme.glassDark ? const Color(0xFFE3B95C) : kReaderGold,
            ),
          ),
        ],
      ),
    );
  }
}

/// The named button that opens the reciters.
class _ReciterButton extends StatelessWidget {
  const _ReciterButton({
    required this.label,
    required this.theme,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final ReaderTheme theme;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.58);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final color = enabled ? active : muted;
    return Semantics(
      button: true,
      label: l10n.reciters,
      child: Container(
        decoration: BoxDecoration(
          color: fg.withValues(alpha: theme.glassDark ? 0.10 : 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: fg.withValues(alpha: theme.glassDark ? 0.18 : 0.12),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 8, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Lu.volume2, size: 14, color: color),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 190),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.meta(color)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Lu.chevronDown, size: 14, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Play, hold, and one ayah either way.
class _Transport extends StatelessWidget {
  const _Transport({
    required this.state,
    required this.l10n,
    required this.theme,
    required this.onToggle,
    required this.onSkip,
  });

  final RecitationState state;
  final AppLocalizations l10n;
  final ReaderTheme theme;
  final VoidCallback onToggle;
  final ValueChanged<int> onSkip;

  @override
  Widget build(BuildContext context) {
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.6);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        _RoundButton(
          icon: LucideIcons.skipBack,
          label: l10n.listenPrevious,
          color: fg,
          onTap: () => onSkip(-1),
        ),
        const SizedBox(width: 10),
        if (state.preparing)
          SizedBox(
            width: 46,
            height: 46,
            child: Center(child: KhatwaSpinner(color: muted, size: 20)),
          )
        else
          Material(
            color: active,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onToggle,
              child: SizedBox(
                width: 46,
                height: 46,
                child: Icon(
                  state.playing ? LucideIcons.pause : LucideIcons.play,
                  size: 22,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        const SizedBox(width: 10),
        _RoundButton(
          icon: LucideIcons.skipForward,
          label: l10n.listenNext,
          color: fg,
          onTap: () => onSkip(1),
        ),
      ],
    );
  }
}

/// A quiet round control beside the play button.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    iconSize: 22,
    color: color,
    icon: Icon(icon),
  );
}

/// What the card says when the recitation could not be opened.
class _FailedRow extends StatelessWidget {
  const _FailedRow({
    required this.l10n,
    required this.theme,
    required this.onRetry,
  });

  final AppLocalizations l10n;
  final ReaderTheme theme;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.65);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            l10n.listenFailed,
            maxLines: 2,
            style: KhatwaText.body(muted),
          ),
        ),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(foregroundColor: active),
            child: Text(l10n.retry),
          ),
      ],
    );
  }
}
