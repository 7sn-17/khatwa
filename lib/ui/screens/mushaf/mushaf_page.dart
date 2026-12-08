import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/data/repositories/mushaf_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_provider.dart';
import 'package:material_ui/material_ui.dart';

/// One Madani mushaf page, drawn with its own QCF font.
///
/// The QCF glyph stream is only meaningful with the matching `QCF_P{page}`
/// font, so a system font is never used here. The 604 TTFs are bundled as raw
/// assets (a directory, not 604 font families) and loaded on demand.
///
/// The page is a Column of blocks rather than a single paragraph: one block per
/// surah (its verses flow together), with a custom banner between surahs, so
/// the header is a real widget and always visible.
class MushafPage extends ConsumerStatefulWidget {
  /// Creates a page for [pageNumber] (1..604).
  const MushafPage({required this.pageNumber, super.key});

  /// The 1-based page number.
  final int pageNumber;

  @override
  ConsumerState<MushafPage> createState() => _MushafPageState();
}

class _MushafPageState extends ConsumerState<MushafPage> {
  /// Fonts already in the engine. `FontLoader` has no unload, so a long
  /// session keeps what it read; that is bounded by the bundled fonts.
  static final Set<String> _loaded = <String>{};

  /// In-flight loads, so two page widgets never load the same font twice.
  static final Map<String, Future<void>> _loading = <String, Future<void>>{};

  /// The page font is not in this build (a dev build bundles only the first
  /// few pages). Shown as a placeholder, never as tofu.
  bool _failed = false;

  String get _family => 'QCF_P${widget.pageNumber.toString().padLeft(3, '0')}';

  String get _asset =>
      'assets/fonts/qcf/QCF2${widget.pageNumber.toString().padLeft(3, '0')}.ttf';

  @override
  void initState() {
    super.initState();
    unawaited(_ensureFont());
  }

  Future<void> _ensureFont() {
    if (_loaded.contains(_family)) return Future<void>.value();
    return _loading
        .putIfAbsent(_family, () async {
          final loader = FontLoader(_family)..addFont(rootBundle.load(_asset));
          await loader.load();
          _loaded.add(_family);
        })
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((Object _) {
          // The font is not in this build (dev bundles only the first pages).
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_failed) {
      return _MissingFontPage(pageNumber: widget.pageNumber);
    }
    if (!_loaded.contains(_family)) {
      return ColoredBox(
        color: scheme.surface,
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    final repo = ref.watch(mushafRepositoryProvider);
    return ColoredBox(
      color: scheme.surface,
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.only(
          start: 12.w,
          end: 12.w,
          top: 56.h,
          bottom: 16.h,
        ),
        child: Column(
          children: [
            if (widget.pageNumber <= 2)
              SizedBox(height: MediaQuery.sizeOf(context).height * 0.12),
            for (final block in _blocks(context, repo)) block,
          ],
        ),
      ),
    );
  }

  /// The page split into blocks: a banner for each surah that starts here, the
  /// Basmala (except Al-Fatiha and At-Tawbah), then that surah's verses.
  List<Widget> _blocks(BuildContext context, MushafRepository repo) {
    final blocks = <Widget>[];
    for (final range in repo.pageRanges(widget.pageNumber)) {
      if (range.start == 1) {
        blocks.add(
          _SurahBanner(
            surah: range.surah,
            name: repo.surahName(range.surah),
            verseCount: repo.verseCount(range.surah),
          ),
        );
        if (widget.pageNumber != 1 && widget.pageNumber != 187) {
          blocks.add(const _Basmala());
        }
      }
      blocks.add(_versesBlock(context, repo, range));
    }
    return blocks;
  }

  /// One surah's verses on this page, wrapped as a centred RTL paragraph.
  Widget _versesBlock(
    BuildContext context,
    MushafRepository repo,
    MushafRange range,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    for (var verse = range.start; verse <= range.end; verse++) {
      var text = repo.verseQcf(range.surah, verse).replaceAll(' ', '');
      // The first glyph sticks to the next word in the QCF font; a hair space
      // after it is the documented fix (PRD A.5.2).
      if (verse == range.start && text.isNotEmpty) {
        text = '${text.substring(0, 1)}\u200A${text.substring(1)}';
      }
      spans.add(TextSpan(text: text));
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        width: double.infinity,
        child: RichText(
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
          locale: const Locale('ar'),
          text: TextSpan(
            style: TextStyle(
              color: scheme.onSurface,
              fontFamily: _family,
              fontSize: _fontSize,
              height: _lineHeight,
            ),
            children: spans,
          ),
        ),
      ),
    );
  }

  /// The reference-tuned size for special pages; elsewhere 23.1 (PRD A.5.1).
  double get _fontSize {
    if (widget.pageNumber <= 2) return 28.sp;
    if (widget.pageNumber == 145 || widget.pageNumber == 201) return 22.4.sp;
    if (widget.pageNumber == 532 || widget.pageNumber == 533) return 22.5.sp;
    return 23.1.sp;
  }

  /// The reference-tuned line height (multiplier of the font size).
  double get _lineHeight => widget.pageNumber <= 2 ? 2.0.h : 1.95.h;
}

/// The Basmala image, tinted to the page ink and centred at 40% width.
class _Basmala extends StatelessWidget {
  const _Basmala();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4.h),
      child: Image.asset(
        'assets/images/mushaf/basmala.png',
        width: MediaQuery.sizeOf(context).width * 0.4,
        color: Theme.of(context).colorScheme.onSurface,
        colorBlendMode: BlendMode.srcIn,
      ),
    );
  }
}

/// A calm banner that announces a surah: its name in the deep green, its ayah
/// count and position in gold, framed by two thin gold rules with a diamond.
class _SurahBanner extends StatelessWidget {
  const _SurahBanner({
    required this.surah,
    required this.name,
    required this.verseCount,
  });

  final int surah;
  final String name;
  final int verseCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final gold = scheme.tertiary;
    final green = scheme.primary;

    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(vertical: 8.h),
      padding: EdgeInsets.symmetric(vertical: 8.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [green.withValues(alpha: 0.10), gold.withValues(alpha: 0.08)],
        ),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: gold.withValues(alpha: 0.55)),
      ),
      child: Column(
        children: [
          _BannerRule(color: gold),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 7.h),
            child: Row(
              children: [
                _BannerMeta(
                  text: l10n.mushafAyahCount(verseCount),
                  color: gold,
                ),
                Expanded(
                  child: Text(
                    l10n.mushafSurahName(name),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w700,
                      color: green,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                _BannerMeta(text: l10n.mushafSurahOrder(surah), color: gold),
              ],
            ),
          ),
          _BannerRule(color: gold),
        ],
      ),
    );
  }
}

/// A thin gold rule with a small diamond in the middle.
class _BannerRule extends StatelessWidget {
  const _BannerRule({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      child: Row(
        children: [
          Expanded(
            child: Container(height: 1, color: color.withValues(alpha: 0.4)),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 6.w),
            child: Icon(Icons.diamond, size: 8.r, color: color),
          ),
          Expanded(
            child: Container(height: 1, color: color.withValues(alpha: 0.4)),
          ),
        ],
      ),
    );
  }
}

/// A small two-line label inside the banner (ayah count / position).
class _BannerMeta extends StatelessWidget {
  const _BannerMeta({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 8.sp,
        height: 1.3,
        color: color,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

/// Shown when this build does not bundle the page's QCF font (dev builds).
///
/// The reader still shows the page number and lets the user swipe back; it
/// never falls back to a system font, which would render wrong glyphs.
class _MissingFontPage extends StatelessWidget {
  const _MissingFontPage({required this.pageNumber});

  final int pageNumber;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(24.r),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.info_outline,
                size: 40.r,
                color: scheme.onSurfaceVariant,
              ),
              SizedBox(height: 12.h),
              Text(
                l10n.mushafPage(pageNumber),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: scheme.onSurface),
              ),
              SizedBox(height: 8.h),
              Text(
                l10n.mushafFontMissing,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.sp,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
