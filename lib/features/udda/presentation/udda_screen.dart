import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// «عُدّة» — the gateway tab approved by حسن (simulation
/// `mhk-tbwyb-khtw-ljm`, arches design).
///
/// A simple link between screens, nothing more: three cards only
/// (Mushaf wide on top, prayer times and adhkar side by side below),
/// each card is the colourful 3D icon inside a mihrab-arch pastel
/// panel with the section name under it. No subtitles, no counters,
/// no progress, no hadith card (a future idea, not shown to users).
///
/// Navigation is injected: the shell wires [onOpenMushaf] to the
/// existing mushaf screen unchanged, [onOpenPrayer] to the real prayer
/// section, and [onOpenAdhkar] to the real adhkar landing, so this screen
/// never changes as those features evolve.
///
/// The 3D icons are bundled assets used **verbatim** — never redrawn,
/// never replaced. Licence: Vecteezy free licence, attribution in
/// About «المصادر والتراخيص» (see the integration notes; verify each
/// icon's licence text before release).
class UddaScreen extends StatelessWidget {
  const UddaScreen({
    super.key,
    required this.onOpenMushaf,
    required this.onOpenPrayer,
    required this.onOpenAdhkar,
    this.scrollController,
    this.hijriLabel,
  });

  final VoidCallback onOpenMushaf;
  final VoidCallback onOpenPrayer;
  final VoidCallback onOpenAdhkar;

  /// The shell's per-tab scroll controller (tab re-tap scrolls to top).
  final ScrollController? scrollController;

  /// Overrides the computed Hijri date label (tests / a future exact
  /// Umm al-Qura source). Null computes today's label locally.
  final String? hijriLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return ColoredBox(
      color: tokens.bg,
      child: Stack(
        children: <Widget>[
          // The large faint ring behind the title, edge to edge,
          // never cut off (the approved simulation's background arc).
          PositionedDirectional(
            top: -260,
            start: -90,
            end: -90,
            child: IgnorePointer(
              child: AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: tokens.gold.withValues(
                        alpha: tokens.isDark ? 0.16 : 0.22,
                      ),
                      width: 1.4,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: scrollController,
              // 122px bottom padding: the wave nav floats above the
              // tab views (same convention as the other tabs).
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 122),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    l10n.udda,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      color: tokens.ink,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.soft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        child: Text(
                          hijriLabel ?? uddaHijriLabel(DateTime.now()),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.pri,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  _UddaCard(
                    asset: 'assets/images/udda/udda_mushaf.png',
                    name: l10n.mushaf,
                    archHeight: 196,
                    iconSize: 156,
                    nameSize: 21,
                    gradient: tokens.isDark
                        ? const <Color>[Color(0xFF173B32), Color(0xFF10291F)]
                        : const <Color>[Color(0xFFDDEEE6), Color(0xFFF3EAD2)],
                    onTap: onOpenMushaf,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: _UddaCard(
                          asset: 'assets/images/udda/udda_prayer.png',
                          name: l10n.uddaPrayerTimes,
                          archHeight: 158,
                          iconSize: 112,
                          nameSize: 18,
                          gradient: tokens.isDark
                              ? const <Color>[
                                  Color(0xFF3A2E12),
                                  Color(0xFF241C0B),
                                ]
                              : const <Color>[
                                  Color(0xFFF6E9CC),
                                  Color(0xFFFBF3DE),
                                ],
                          onTap: onOpenPrayer,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _UddaCard(
                          asset: 'assets/images/udda/udda_adhkar.png',
                          name: l10n.uddaAdhkar,
                          archHeight: 158,
                          iconSize: 112,
                          nameSize: 18,
                          gradient: tokens.isDark
                              ? const <Color>[
                                  Color(0xFF1B332B),
                                  Color(0xFF12241D),
                                ]
                              : const <Color>[
                                  Color(0xFFE2EFEA),
                                  Color(0xFFF0F7F2),
                                ],
                          onTap: onOpenAdhkar,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One gateway card: arch panel + floating 3D icon + name. Nothing else.
class _UddaCard extends StatelessWidget {
  const _UddaCard({
    required this.asset,
    required this.name,
    required this.archHeight,
    required this.iconSize,
    required this.nameSize,
    required this.gradient,
    required this.onTap,
  });

  final String asset;
  final String name;
  final double archHeight;
  final double iconSize;
  final double nameSize;
  final List<Color> gradient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return Semantics(
      button: true,
      label: name,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.card,
          borderRadius: BorderRadius.circular(28),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: tokens.shadowSoft,
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(28),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ClipPath(
                    clipper: const _MihrabArchClipper(),
                    child: Container(
                      height: archHeight,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: gradient,
                        ),
                      ),
                      alignment: Alignment.bottomCenter,
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Image.asset(
                        asset,
                        width: iconSize,
                        height: iconSize,
                        fit: BoxFit.contain,
                        // A missing asset must never crash the gateway;
                        // the name below still carries the card.
                        errorBuilder: (context, error, stack) =>
                            SizedBox(width: iconSize, height: iconSize),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: nameSize,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                      height: 1.25,
                    ),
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

/// Mihrab arch silhouette: straight sides, shoulders curving to a
/// gently pointed apex — the approved simulation's arch panel.
class _MihrabArchClipper extends CustomClipper<Path> {
  const _MihrabArchClipper();

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final shoulder = h * 0.42;
    return Path()
      ..moveTo(0, h)
      ..lineTo(0, shoulder)
      ..quadraticBezierTo(0, h * 0.10, w / 2, 0)
      ..quadraticBezierTo(w, h * 0.10, w, shoulder)
      ..lineTo(w, h)
      ..close();
  }

  @override
  bool shouldReclip(_MihrabArchClipper oldClipper) => false;
}

const List<String> _hijriMonths = <String>[
  'محرم',
  'صفر',
  'ربيع الأول',
  'ربيع الآخر',
  'جمادى الأولى',
  'جمادى الآخرة',
  'رجب',
  'شعبان',
  'رمضان',
  'شوال',
  'ذو القعدة',
  'ذو الحجة',
];

/// Today's Hijri label, computed locally (arithmetic/tabular Islamic
/// calendar, the Kuwaiti algorithm) — no new package. It can differ
/// by one day from the official Umm al-Qura calendar around month
/// starts; when the prayer-times feature lands with its own calendar
/// source, pass [UddaScreen.hijriLabel] from there instead.
String uddaHijriLabel(DateTime date) {
  // Gregorian -> Julian day number (Fliegel–Van Flandern).
  final a = (14 - date.month) ~/ 12;
  final y = date.year + 4800 - a;
  final m = date.month + 12 * a - 3;
  final jd =
      date.day +
      (153 * m + 2) ~/ 5 +
      365 * y +
      y ~/ 4 -
      y ~/ 100 +
      y ~/ 400 -
      32045;
  // Julian day -> tabular Islamic date (Kuwaiti algorithm).
  var l = jd - 1948440 + 10632;
  final n = (l - 1) ~/ 10631;
  l = l - 10631 * n + 354;
  final j =
      ((10985 - l) ~/ 5316) * ((50 * l) ~/ 17719) +
      (l ~/ 5670) * ((43 * l) ~/ 15238);
  l =
      l -
      ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) -
      (j ~/ 16) * ((15238 * j) ~/ 43) +
      29;
  final month = (24 * l) ~/ 709;
  final day = l - (709 * month) ~/ 24;
  final year = 30 * n + j - 30;
  return '${_arabicDigits(day)} ${_hijriMonths[month - 1]} '
      '${_arabicDigits(year)}هـ';
}

String _arabicDigits(int value) {
  const digits = <String>['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  return value.toString().split('').map((c) => digits[int.parse(c)]).join();
}
