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
            Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                width: double.infinity,
                child: RichText(
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.rtl,
                  locale: const Locale('ar'),
                  // RichText does not apply the system text scale (unlike
                  // Text), which keeps the fixed printed page layout intact.
                  text: TextSpan(
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontFamily: _family,
                      fontSize: _fontSize,
                      height: _lineHeight,
                    ),
                    children: _spans(context, repo),
                  ),
                ),
              ),
            ),
          ],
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

  List<InlineSpan> _spans(BuildContext context, MushafRepository repo) {
    final spans = <InlineSpan>[];
    final width = MediaQuery.sizeOf(context).width;

    for (final range in repo.pageRanges(widget.pageNumber)) {
      for (var verse = range.start; verse <= range.end; verse++) {
        if (verse == 1) {
          // A surah begins here: its header, then the Basmala unless this is
          // Al-Fatiha (the Basmala is ayah 1) or At-Tawbah (page 187, none).
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _SurahHeader(
                surah: range.surah,
                name: repo.surahName(range.surah),
                verseCount: repo.verseCount(range.surah),
              ),
            ),
          );
          if (widget.pageNumber != 1 && widget.pageNumber != 187) {
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: SizedBox(
                  width: double.infinity,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: width * 0.2,
                      vertical: 2.h,
                    ),
                    child: Image.asset(
                      'assets/images/mushaf/basmala.png',
                      width: width * 0.4,
                      color: Theme.of(context).colorScheme.onSurface,
                      colorBlendMode: BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            );
          }
        }

        var text = repo.verseQcf(range.surah, verse).replaceAll(' ', '');
        // The first glyph sticks to the next word in the QCF font; a hair space
        // after it is the documented fix (PRD A.5.2).
        if (verse == range.start && text.isNotEmpty) {
          text = '${text.substring(0, 1)}\u200A${text.substring(1)}';
        }
        spans.add(TextSpan(text: text));
      }
    }
    return spans;
  }
}

/// The surah header: its name, ayah count and position, on the theme surface.
class _SurahHeader extends StatelessWidget {
  const _SurahHeader({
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
    final small = TextStyle(
      fontSize: 7.sp,
      height: 1.2,
      color: scheme.onSurface,
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Container(
        width: double.infinity,
        height: 44.h,
        padding: EdgeInsets.symmetric(horizontal: 12.w),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10.r),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              l10n.mushafAyahCount(verseCount),
              textAlign: TextAlign.center,
              style: small,
            ),
            Text(
              name,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            Text(
              l10n.mushafSurahOrder(surah),
              textAlign: TextAlign.center,
              style: small,
            ),
          ],
        ),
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
