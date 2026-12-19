import 'dart:math' as math;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// What the member chose on the completion card.
enum WirdDoneChoice {
  /// «إنهاء الورد» — the day's reading ends here.
  finish,

  /// «مزايدة» — the day is finished and the member reads on in a session.
  mazayada,
}

/// The card the reader shows the moment today's wird is complete.
///
/// Two actions and **only two** (owner's rule): «إنهاء الورد» ends the day's
/// reading, «مزايدة» keeps the member on the page and opens a session of extra
/// reading. It is deliberately not dismissible — a third way out would leave
/// the question unanswered — and the caller (the reader) acts on the answer,
/// so this widget only shows, never decides.
///
/// The dim lives on the route's barrier, never inside the page, so an
/// outside tap stays the barrier's business.
Future<WirdDoneChoice?> showMushafWirdDoneDialog(
  BuildContext context, {
  required int pages,
  bool completed = true,
}) {
  final scheme = Theme.of(context).colorScheme;
  final isDark = scheme.brightness == Brightness.dark;
  return showDialog<WirdDoneChoice>(
    context: context,
    // Not dismissible: the member answers with one of the two buttons.
    barrierDismissible: false,
    barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
    builder: (_) => _WirdDoneCard(pages: pages, completed: completed),
  );
}

/// The completion card itself: the medallion, the owner's words, the pages, and
/// the two buttons.
class _WirdDoneCard extends StatefulWidget {
  const _WirdDoneCard({required this.pages, required this.completed});

  /// How many pages today's wird held (what "you finished your wird" means).
  final int pages;

  /// Whether the run was read in full. When false the member crossed the end
  /// of today's portion (perhaps by jumping) and the card asks the same
  /// question in honest words instead of congratulating them.
  final bool completed;

  @override
  State<_WirdDoneCard> createState() => _WirdDoneCardState();
}

class _WirdDoneCardState extends State<_WirdDoneCard>
    with SingleTickerProviderStateMixin {
  /// One quiet pass: the ring draws itself around the badge and the badge pops.
  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  )..forward();

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold;
    final curve = CurvedAnimation(parent: _play, curve: Curves.easeOutCubic);
    return Material(
      type: MaterialType.transparency,
      // The system's back press must not leave the question unanswered.
      child: PopScope(
        canPop: false,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 22),
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(26),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x6105140F),
                  blurRadius: 70,
                  offset: Offset(0, 30),
                ),
              ],
            ),
            child: KhatwaDialogBody(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _Medallion(
                    play: curve,
                    icon: widget.completed
                        ? LucideIcons.check
                        : LucideIcons.bookOpen,
                  ),
                  const SizedBox(height: 14),
                  _DoneBadge(
                    label: widget.completed
                        ? l10n.wirdDoneBadge
                        : l10n.wirdBeyondBadge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.completed
                        ? l10n.wirdDoneTitle
                        : l10n.wirdBeyondTitle,
                    textAlign: TextAlign.center,
                    style: KhatwaText.rowTitle(tokens.ink)
                        .copyWith(fontSize: 19, height: 1.6),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.completed ? l10n.wirdDoneBody : l10n.wirdBeyondBody,
                    textAlign: TextAlign.center,
                    style: KhatwaText.body(tokens.muted).copyWith(height: 1.9),
                  ),
                  const SizedBox(height: 14),
                  _PagesPill(
                    label: l10n.wirdDonePages(widget.pages),
                    color: gold,
                    background: isDark
                        ? KhatwaColors.gold.withValues(alpha: 0.16)
                        : const Color(0xFFFBF3DF),
                  ),
                  const SizedBox(height: 20),
                  KhatwaGoldButton(
                    label: l10n.finishWirdFromReader,
                    icon: LucideIcons.circleCheck,
                    onPressed: () =>
                        Navigator.of(context).pop(WirdDoneChoice.finish),
                  ),
                  const SizedBox(height: 8),
                  KhatwaOutlineButton(
                    label: l10n.mazayada,
                    icon: LucideIcons.gavel,
                    onPressed: () =>
                        Navigator.of(context).pop(WirdDoneChoice.mazayada),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The drawn badge: a gold disc with a check, a ring that draws itself around
/// it, and a small pop as the check lands.
class _Medallion extends StatelessWidget {
  const _Medallion({required this.play, required this.icon});

  final Animation<double> play;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ring = isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold;
    return SizedBox(
      width: 84,
      height: 84,
      child: AnimatedBuilder(
        animation: play,
        builder: (context, child) {
          // The check lands a touch after the ring has started.
          // The check lands a touch after the ring has started.
          final pop = Curves.easeOutBack.transform(
            const Interval(0.25, 1).transform(play.value),
          );
          return Stack(
            alignment: Alignment.center,
            children: <Widget>[
              CustomPaint(
                size: const Size.square(84),
                painter: _RingPainter(progress: play.value, color: ring),
              ),
              Transform.scale(
                scale: pop.clamp(0, 1.08),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[Color(0xFFD9B45C), KhatwaColors.gold],
                    ),
                  ),
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: Icon(icon, size: 28, color: const Color(0xFF3D2C05)),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The arc that draws itself around the medallion.
class _RingPainter extends CustomPainter {
  const _RingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      // The app's own gold, at the strength the draw has reached.
      ..color = color.withValues(alpha: 0.35 + 0.65 * progress);
    canvas.drawArc(
      (Offset.zero & size).deflate(2),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}

/// «أُنجز ورد اليوم» — the one-line visual answer to "is the goal done?".
class _DoneBadge extends StatelessWidget {
  const _DoneBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isDark
            ? KhatwaColors.emeraldDark.withValues(alpha: 0.20)
            : const Color(0xFFE7F5EF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            LucideIcons.badgeCheck,
            size: 15,
            color: isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
              color: isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
            ),
          ),
        ],
      ),
    );
  }
}

/// The pages line: a book and the number, in the card's own quiet pill.
class _PagesPill extends StatelessWidget {
  const _PagesPill({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(LucideIcons.bookOpen, size: 16, color: color),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
