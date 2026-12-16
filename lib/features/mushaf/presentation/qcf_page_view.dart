import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The cream of the printed page and the ink on it (light / dark).
const Color _paper = Color(0xFFFBF7EE);
const Color _paperDark = Color(0xFF0B1513);
const Color _ink = Color(0xFF14110B);
const Color _inkDark = Color(0xFFF3EEE2);

/// One printed page, drawn from the QCF glyph stream in its own page font.
///
/// While the font is not yet on the phone the page is **never blank**: it
/// shows a spinner and «جاري تحميل الصفحة», and — when the fetch is slow or
/// has failed — a small weak-signal icon, so the page reads as "downloading",
/// not "broken".
class QcfPageView extends ConsumerStatefulWidget {
  /// Creates a page view for [page] (1..604).
  const QcfPageView({required this.page, required this.wirdPages, super.key});

  /// The 1-based page.
  final int page;

  /// The wird's pages, fetched before the sweep reaches them.
  final List<int> wirdPages;

  @override
  ConsumerState<QcfPageView> createState() => _QcfPageViewState();
}

class _QcfPageViewState extends ConsumerState<QcfPageView> {
  Future<_PageReady>? _future;
  Timer? _slowTimer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void didUpdateWidget(covariant QcfPageView old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page) _begin();
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  void _begin() {
    _slowTimer?.cancel();
    _slow = false;
    final runtime = ref.read(qcfRuntimeProvider).valueOrNull;
    if (runtime == null) {
      _future = null;
      return;
    }
    final page = widget.page;
    runtime.downloader
      ..request(page)
      ..hint(<int>[
        page - 1,
        page + 1,
      ], priority: QcfDownloader.priorityNeighbour);
    if (widget.wirdPages.isNotEmpty) {
      runtime.downloader.hint(
        widget.wirdPages,
        priority: QcfDownloader.priorityWird,
      );
    }
    _slowTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _slow = true);
    });
    _future = _load(runtime, page);
  }

  Future<_PageReady> _load(QcfRuntime runtime, int page) async {
    final data = await runtime.data.page(page);
    final loaded = await runtime.fonts.ensure(page);
    return _PageReady(data, loaded);
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ref.watch(qcfRuntimeProvider).valueOrNull;
    if (runtime == null) return const _QcfPageLoading(slow: false);
    if (_future == null) _begin();
    return FutureBuilder<_PageReady>(
      future: _future,
      builder: (context, snapshot) {
        final ready = snapshot.data;
        if (ready == null || !ready.fontLoaded) {
          return _QcfPageLoading(slow: _slow);
        }
        return _QcfPageBody(page: ready.page);
      },
    );
  }
}

class _PageReady {
  const _PageReady(this.page, this.fontLoaded);
  final QcfPage page;
  final bool fontLoaded;
}

/// The loading state the member sees instead of a blank page.
class _QcfPageLoading extends StatelessWidget {
  const _QcfPageLoading({required this.slow});

  final bool slow;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? _paperDark : _paper,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            KhatwaSpinner(color: dark ? _inkDark : _ink, size: 24),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (slow) ...<Widget>[
                  Icon(Icons.wifi_off, size: 18, color: dark ? _inkDark : _ink),
                  const SizedBox(width: 6),
                ],
                Text(
                  l10n.mushafPageLoading,
                  style: TextStyle(
                    fontFamily: 'IBM Plex Sans Arabic',
                    fontSize: 14,
                    color: (dark ? _inkDark : _ink).withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The page itself: 15 fixed lines (8 on the two openings), justified.
class _QcfPageBody extends StatelessWidget {
  const _QcfPageBody({required this.page});

  final QcfPage page;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final family = 'QCF_P${page.page.toString().padLeft(3, '0')}';
    final lines = page.lines;
    return ColoredBox(
      color: dark ? _paperDark : _paper,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final lineHeight = constraints.maxHeight / lines.length;
            final byHeight = lineHeight / 1.85;
            final byWidth = constraints.maxWidth / 17;
            final size = byHeight < byWidth ? byHeight : byWidth;
            return Directionality(
              textDirection: TextDirection.rtl,
              child: Column(
                children: <Widget>[
                  for (final line in lines)
                    SizedBox(
                      height: lineHeight,
                      child: _line(context, line, family, size, dark),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _line(
    BuildContext context,
    QcfLine line,
    String family,
    double size,
    bool dark,
  ) {
    final ink = dark ? _inkDark : _ink;
    switch (line.type) {
      case QcfLineType.header:
        return _HeaderBand(surah: line.surah ?? 1, size: size, dark: dark);
      case QcfLineType.basmala:
        return Center(
          child: Text(
            'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'IBM Plex Sans Arabic',
              fontSize: size * 0.8,
              color: ink,
            ),
          ),
        );
      case QcfLineType.text:
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final word in line.words)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: size * 0.06),
                  child: Text(
                    word.glyphs,
                    maxLines: 1,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: family,
                      fontSize: size,
                      height: 1,
                      color: ink,
                    ),
                  ),
                ),
            ],
          ),
        );
    }
  }
}

/// The slim ornamental band that carries the surah name.
class _HeaderBand extends StatelessWidget {
  const _HeaderBand({
    required this.surah,
    required this.size,
    required this.dark,
  });

  final int surah;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final names = mushafSurahNames(l10n);
    final name = surah >= 1 && surah <= names.length ? names[surah - 1] : '';
    final gold = dark ? const Color(0xFFC08A2E) : const Color(0xFF8A6A2F);
    final ground = dark ? const Color(0xFF16261F) : const Color(0xFFF3E9D2);
    final cartouche = dark ? const Color(0xFF0F1D18) : const Color(0xFFFBF3DF);
    return Center(
      child: Container(
        height: size * 1.55,
        margin: EdgeInsets.symmetric(horizontal: size * 0.5),
        padding: EdgeInsets.symmetric(horizontal: size * 0.4),
        decoration: BoxDecoration(
          color: ground,
          border: Border.all(color: gold, width: 1.1),
          borderRadius: BorderRadius.circular(size * 0.18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _knot(gold, size),
            SizedBox(width: size * 0.35),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: size * 0.55,
                vertical: size * 0.12,
              ),
              decoration: BoxDecoration(
                color: cartouche,
                border: Border.all(color: gold, width: 0.9),
                borderRadius: BorderRadius.circular(size * 0.12),
              ),
              child: Text(
                name,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'IBM Plex Sans Arabic',
                  fontSize: size * 0.72,
                  fontWeight: FontWeight.w600,
                  color: dark ? _inkDark : _ink,
                ),
              ),
            ),
            SizedBox(width: size * 0.35),
            _knot(gold, size),
          ],
        ),
      ),
    );
  }

  /// A small interlaced knot at each end of the band — never a diamond.
  Widget _knot(Color gold, double size) => SizedBox(
    width: size * 0.9,
    height: size * 0.9,
    child: CustomPaint(painter: _KnotPainter(gold)),
  );
}

class _KnotPainter extends CustomPainter {
  const _KnotPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round;
    final r = size.shortestSide;
    canvas
      ..drawCircle(Offset(r * 0.5, r * 0.5), r * 0.42, paint)
      ..drawArc(
        Rect.fromCircle(center: Offset(r * 0.5, r * 0.5), radius: r * 0.24),
        0.4,
        4.7,
        false,
        paint,
      );
  }

  @override
  bool shouldRepaint(_KnotPainter old) => old.color != color;
}
