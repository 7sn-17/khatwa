import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/surah_header_band.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The fixed page-images the painter needs: basmala and the two surah bands.
class QcfPageImages {
  const QcfPageImages({
    required this.basmala,
    required this.headerLight,
    required this.headerDark,
  });

  /// No images yet (used by tests and the synchronous fallback painter).
  const QcfPageImages.empty()
    : basmala = null,
      headerLight = null,
      headerDark = null;

  /// The tinted basmala artwork.
  final ui.Image? basmala;

  /// The light-mode surah band artwork.
  final ui.Image? headerLight;

  /// The dark-mode surah band artwork.
  final ui.Image? headerDark;

  static Future<QcfPageImages>? _loading;

  /// Loads the three page images once per process.
  static Future<QcfPageImages> load() {
    final existing = _loading;
    if (existing != null) return existing;
    final loading = _load();
    _loading = loading;
    return loading;
  }

  static Future<ui.Image?> _image(String asset) async {
    try {
      final data = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } on Object {
      return null;
    }
  }

  static Future<QcfPageImages> _load() async {
    final results = await Future.wait<ui.Image?>(<Future<ui.Image?>>[
      _image('assets/images/basmala.png'),
      _image(SurahHeaderBand.assetFor(dark: false)),
      _image(SurahHeaderBand.assetFor(dark: true)),
    ]);
    return QcfPageImages(
      basmala: results[0],
      headerLight: results[1],
      headerDark: results[2],
    );
  }
}

/// Identity of one prepared page drawing.
@immutable
class QcfPageRenderKey {
  const QcfPageRenderKey({
    required this.page,
    required this.themeId,
    required this.width,
    required this.height,
    required this.safeTop,
    required this.safeBottom,
    required this.localeName,
  });

  /// 1-based page number.
  final int page;

  /// Reader theme id.
  final String themeId;

  /// Logical page width.
  final double width;

  /// Logical page height.
  final double height;

  /// Top system inset.
  final double safeTop;

  /// Bottom system inset.
  final double safeBottom;

  /// Locale used for the strip labels.
  final String localeName;

  @override
  bool operator ==(Object other) =>
      other is QcfPageRenderKey &&
      other.page == page &&
      other.themeId == themeId &&
      other.width == width &&
      other.height == height &&
      other.safeTop == safeTop &&
      other.safeBottom == safeBottom &&
      other.localeName == localeName;

  @override
  int get hashCode => Object.hash(
    page,
    themeId,
    width,
    height,
    safeTop,
    safeBottom,
    localeName,
  );
}

/// One page prepared once: a single recorded drawing and the measured
/// rectangles of its words.
class QcfPageRender {
  QcfPageRender({
    required this.key,
    required this.page,
    required this.size,
    required this.picture,
    required this.wordRects,
    required this.ayahOf,
    required this.lineOf,
    required this.wordIndexOf,
    required this.ayahs,
    required this.surahName,
    required this.juzLabel,
    required this.pageLabel,
    required this.fontFamily,
    required this.headerAsset,
    required this.basmalaAsset,
    required this.headerBandRects,
    required this.basmalaRects,
    required this.surahLabelRect,
    required this.juzLabelRect,
    required this.pageNumberRect,
  }) : _references = 1;

  /// Cache identity.
  final QcfPageRenderKey key;

  /// Source page data.
  final QcfPage page;

  /// Page size the drawing was prepared for.
  final Size size;

  /// The one recorded drawing replayed by the page painter.
  final ui.Picture picture;

  /// Word rectangles in page coordinates, in the same order as the words of
  /// [page] (line by line, word by word).
  final List<Rect> wordRects;

  /// Ayah location per word, parallel to [wordRects].
  final List<String> ayahOf;

  /// Printed line per word, parallel to [wordRects].
  final List<int> lineOf;

  /// Word index within its ayah, -1 for a verse-end medallion.
  final List<int> wordIndexOf;

  /// Distinct ayahs drawn on the page, in reading order.
  final List<String> ayahs;

  /// Visible strings/identities, exposed for tests and accessibility checks.
  final String surahName;
  final String juzLabel;
  final String pageLabel;
  final String fontFamily;
  final String headerAsset;
  final String basmalaAsset;

  /// Geometry of the page furniture, exposed for layout tests.
  final List<Rect> headerBandRects;
  final List<Rect> basmalaRects;
  final Rect surahLabelRect;
  final Rect juzLabelRect;
  final Rect pageNumberRect;

  int _references;

  /// Adds a user of this render. The cached picture is disposed only after
  /// every widget and the cache itself have released it.
  void retain() => _references++;

  /// Drops one user; disposes the picture at zero.
  void release() {
    _references--;
    if (_references <= 0) picture.dispose();
  }
}

/// Small LRU of prepared pages. It holds only pages around the one on screen;
/// evicted pictures are disposed as soon as no widget references them.
class QcfPageRenderCache {
  /// Creates a cache holding at most [capacity] prepared pages.
  QcfPageRenderCache({this.capacity = 5});

  /// Maximum number of rendered pages kept in memory.
  final int capacity;
  final LinkedHashMap<QcfPageRenderKey, QcfPageRender> _entries =
      LinkedHashMap<QcfPageRenderKey, QcfPageRender>();
  final Map<QcfPageRenderKey, Future<QcfPageRender?>> _inflight =
      <QcfPageRenderKey, Future<QcfPageRender?>>{};
  bool _closed = false;

  /// Number of currently cached pages.
  int get length => _entries.length;

  /// Returns the prepared page for [key], or null.
  QcfPageRender? get(QcfPageRenderKey key) {
    final hit = _entries.remove(key);
    if (hit == null) return null;
    _entries[key] = hit;
    return hit;
  }

  /// Stores a prepared page and evicts the oldest when over capacity.
  void put(QcfPageRender render) {
    if (_closed) {
      render.release();
      return;
    }
    final old = _entries.remove(render.key);
    if (old != null) old.release();
    _entries[render.key] = render;
    while (_entries.length > capacity) {
      final first = _entries.keys.first;
      _entries.remove(first)?.release();
    }
  }

  /// Returns the cached page or prepares it once, sharing an in-flight build
  /// between the reader warm-up and the page widget.
  Future<QcfPageRender?> prepare(
    QcfPageRenderKey key,
    Future<QcfPageRender?> Function() build,
  ) {
    if (_closed) return Future<QcfPageRender?>.syncValue(null);
    final hit = get(key);
    if (hit != null) return Future<QcfPageRender?>.syncValue(hit);
    final flying = _inflight[key];
    if (flying != null) return flying;
    final future = () async {
      try {
        final render = await build();
        if (render != null) put(render);
        return render;
      } finally {
        _inflight.remove(key)?.ignore();
      }
    }();
    _inflight[key] = future;
    return future;
  }

  /// Drops pages farther than [radius] from [page] and returns how many
  /// pictures were released.
  int trimAround(int page, {int radius = 2}) {
    final remove = <QcfPageRenderKey>[
      for (final key in _entries.keys)
        if ((key.page - page).abs() > radius) key,
    ];
    for (final key in remove) {
      _entries.remove(key)?.release();
    }
    return remove.length;
  }

  /// Releases every cached page without closing the cache.
  void clear() {
    for (final render in _entries.values) {
      render.release();
    }
    _entries.clear();
  }

  /// Releases every cached picture and stops future preparations.
  void close() {
    _closed = true;
    _inflight.clear();
    clear();
  }
}

/// Layout measurements of one printed page.
class _PageFrame {
  const _PageFrame({
    required this.header,
    required this.footer,
    required this.line,
    required this.size,
    required this.nameStyle,
    required this.metaStyle,
    required this.safeTop,
    required this.safeBottom,
    required this.bandSide,
  });

  factory _PageFrame.of(
    Size size, {
    required ReaderTheme theme,
    double safeTop = 0,
    double safeBottom = 0,
  }) {
    final w = size.width;
    final h = size.height;
    final header = math.max<double>(18, math.min<double>(30, h * 0.032));
    final footer = math.max<double>(16, math.min<double>(26, h * 0.028));
    final textH = math.max<double>(
      1,
      h - header - footer - safeTop - safeBottom,
    );
    final scriptSize = qcfScriptSize(
      size,
      safeTop: safeTop,
      safeBottom: safeBottom,
    );
    final labelInk = theme.ink.withValues(alpha: 0.9);
    return _PageFrame(
      header: header,
      footer: footer,
      line: textH / kQcfDefaultLines,
      size: scriptSize,
      safeTop: math.max<double>(0, safeTop),
      safeBottom: math.max<double>(0, safeBottom),
      bandSide: math.max<double>(16, w * 0.05),
      nameStyle: TextStyle(
        fontFamily: kQuranicFace,
        fontSize: math.max<double>(11, header * 0.76),
        fontWeight: FontWeight.w700,
        height: 1,
        color: labelInk,
      ),
      metaStyle: TextStyle(
        fontFamily: kQuranicFace,
        fontSize: math.max<double>(10, footer * 0.8),
        fontWeight: FontWeight.w700,
        height: 1,
        color: labelInk,
      ),
    );
  }

  final double safeTop;
  final double safeBottom;
  final double bandSide;
  final double header;
  final double footer;
  final double line;
  final double size;
  final TextStyle nameStyle;
  final TextStyle metaStyle;
}

/// The one script size the whole mushaf is drawn at, for a page of [size].
double qcfScriptSize(Size size, {double safeTop = 0, double safeBottom = 0}) {
  final h = size.height;
  final header = math.max<double>(18, math.min<double>(30, h * 0.032));
  final footer = math.max<double>(16, math.min<double>(26, h * 0.028));
  final textH = math.max<double>(1, h - header - footer - safeTop - safeBottom);
  final byWidth = math.max<double>(1, size.width - 8) / 17;
  final byHeight = textH / (kQcfDefaultLines * 1.85);
  return math.max<double>(1, math.min<double>(byWidth, byHeight));
}

/// Builds the single drawing and word rectangles for one page.
///
/// Pure layout/painting: no widgets are created and nothing is measured from
/// the render tree. The caller caches the result keyed by [key].
Future<QcfPageRender?> prepareQcfPageRender({
  required QcfPageRenderKey key,
  required QcfPage page,
  required ReaderTheme theme,
  required EdgeInsets viewPadding,
  required AppLocalizations l10n,
  bool Function()? isCancelled,
}) async {
  final images = await QcfPageImages.load();
  if (isCancelled?.call() ?? false) return null;
  return renderQcfPage(
    key: key,
    page: page,
    theme: theme,
    viewPadding: viewPadding,
    l10n: l10n,
    images: images,
  );
}

/// Builds the page synchronously with already-loaded page images.
QcfPageRender renderQcfPage({
  required QcfPageRenderKey key,
  required QcfPage page,
  required ReaderTheme theme,
  required EdgeInsets viewPadding,
  required AppLocalizations l10n,
  QcfPageImages images = const QcfPageImages.empty(),
}) {
  return _buildQcfPageRender(
    key: key,
    page: page,
    theme: theme,
    viewPadding: viewPadding,
    l10n: l10n,
    images: images,
  );
}

QcfPageRender _buildQcfPageRender({
  required QcfPageRenderKey key,
  required QcfPage page,
  required ReaderTheme theme,
  required EdgeInsets viewPadding,
  required AppLocalizations l10n,
  required QcfPageImages images,
}) {
  final size = Size(key.width, key.height);
  final frame = _PageFrame.of(
    size,
    theme: theme,
    safeTop: viewPadding.top,
    safeBottom: viewPadding.bottom,
  );
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  final names = mushafSurahNames(l10n);

  // Paper gradient.
  final paperPaint = Paint()
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: theme.bg,
    ).createShader(Offset.zero & size);
  canvas.drawRect(Offset.zero & size, paperPaint);

  // Top strip: surah on the right, juz on the left.
  final surahs = page.surahs;
  final firstSurah = surahs.isEmpty ? 1 : surahs.first;
  final rawSurahName = firstSurah >= 1 && firstSurah <= names.length
      ? names[firstSurah - 1]
      : '';
  final surahText = l10n.mushafSurahName(rawSurahName);
  final juzText = '${l10n.juz} ${arabicDigits(mushafJuzOfPage(page.page))}';
  final surahLabelRect = _paintStripLabel(
    canvas,
    size: size,
    frame: frame,
    name: surahText,
    accent: theme.accent,
    rightSide: true,
  );
  final juzLabelRect = _paintStripLabel(
    canvas,
    size: size,
    frame: frame,
    name: juzText,
    accent: theme.accent,
    rightSide: false,
  );

  // Footer page number between two accent marks.
  final pageNumberRect = _paintFooter(
    canvas,
    size: size,
    frame: frame,
    theme: theme,
    page: page,
  );

  // The script block, centred between the two strips.
  final top = frame.header + frame.safeTop;
  final bottom = size.height - frame.footer - frame.safeBottom;
  final middle = math.max<double>(0, bottom - top);
  final totalLines = page.lines.length * frame.line;
  final blockTop = top + math.max<double>(0, (middle - totalLines) / 2);
  final family = QcfFontLoader.familyOf(page.page);

  final wordRects = <Rect>[];
  final ayahOf = <String>[];
  final lineOf = <int>[];
  final wordIndexOf = <int>[];
  final ayahs = <String>[];
  final headerAsset = SurahHeaderBand.assetFor(dark: theme.isDark);
  const basmalaAsset = 'assets/images/basmala.png';
  final headerBandRects = <Rect>[];
  final basmalaRects = <Rect>[];

  var lineNumber = 0;
  var currentAyah = '';
  var nextWord = 0;
  for (var i = 0; i < page.lines.length; i++) {
    final line = page.lines[i];
    final lineTop = blockTop + i * frame.line;
    final centerY = lineTop + frame.line / 2;
    if (line.isText) {
      final indices = <int>[];
      for (final word in line.words) {
        if (word.location != currentAyah) {
          currentAyah = word.location;
          nextWord = 0;
        }
        indices.add(word.isVerseEnd ? -1 : nextWord++);
      }
      _paintTextLine(
        canvas,
        size: size,
        frame: frame,
        line: line,
        wordIndices: indices,
        centerY: centerY,
        family: family,
        theme: theme,
        onWord: (word, rect, wordIndex) {
          wordRects.add(rect);
          ayahOf.add(word.location);
          lineOf.add(lineNumber);
          wordIndexOf.add(wordIndex);
          if (!ayahs.contains(word.location)) ayahs.add(word.location);
        },
      );
      lineNumber++;
      continue;
    }
    if (line.type == QcfLineType.header) {
      headerBandRects.add(
        _paintSurahHeader(
          canvas,
          width: size.width,
          lineTop: lineTop,
          lineHeight: frame.line,
          bandSide: frame.bandSide,
          name:
              line.surah != null &&
                  line.surah! >= 1 &&
                  line.surah! <= names.length
              ? names[line.surah! - 1]
              : '',
          dark: theme.isDark,
          image: theme.isDark ? images.headerDark : images.headerLight,
        ),
      );
      continue;
    }
    if (line.type == QcfLineType.basmala) {
      basmalaRects.add(
        _paintBasmala(
          canvas,
          width: size.width,
          lineTop: lineTop,
          lineHeight: frame.line,
          ink: theme.ink,
          image: images.basmala,
        ),
      );
    }
  }

  final picture = recorder.endRecording();
  return QcfPageRender(
    key: key,
    page: page,
    size: size,
    picture: picture,
    wordRects: List<Rect>.unmodifiable(wordRects),
    ayahOf: List<String>.unmodifiable(ayahOf),
    lineOf: List<int>.unmodifiable(lineOf),
    wordIndexOf: List<int>.unmodifiable(wordIndexOf),
    ayahs: List<String>.unmodifiable(ayahs),
    surahName: rawSurahName,
    juzLabel: juzText,
    pageLabel: arabicDigits(page.page),
    fontFamily: family,
    headerAsset: headerAsset,
    basmalaAsset: basmalaAsset,
    headerBandRects: List<Rect>.unmodifiable(headerBandRects),
    basmalaRects: List<Rect>.unmodifiable(basmalaRects),
    surahLabelRect: surahLabelRect,
    juzLabelRect: juzLabelRect,
    pageNumberRect: pageNumberRect,
  );
}

Rect _paintStripLabel(
  Canvas canvas, {
  required Size size,
  required _PageFrame frame,
  required String name,
  required Color accent,
  required bool rightSide,
}) {
  final expandedWidth = math.max<double>(1, (size.width - 20 - 8) / 2);
  final textPainter = TextPainter(
    text: TextSpan(text: name, style: frame.nameStyle),
    textDirection: TextDirection.rtl,
    textScaler: TextScaler.noScaling,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: expandedWidth);
  final labelWidth = math.max<double>(textPainter.width, 44);
  final labelHeight = textPainter.height + 2 + 1.4;
  final centerY = frame.safeTop + frame.header / 2;
  final centerX = rightSide
      ? size.width - 10 - labelWidth / 2
      : 10 + labelWidth / 2;
  final textTop = centerY - labelHeight / 2;
  textPainter.paint(canvas, Offset(centerX - textPainter.width / 2, textTop));
  final underline = RRect.fromRectAndRadius(
    Rect.fromLTWH(centerX - 22, textTop + textPainter.height + 2, 44, 1.4),
    const Radius.circular(1),
  );
  final underlinePaint = Paint()
    ..shader = LinearGradient(
      colors: <Color>[
        accent.withValues(alpha: 0),
        accent,
        accent.withValues(alpha: 0),
      ],
    ).createShader(underline.outerRect);
  canvas.drawRRect(underline, underlinePaint);
  final textRect = Rect.fromLTWH(
    centerX - textPainter.width / 2,
    textTop,
    textPainter.width,
    textPainter.height,
  );
  textPainter.dispose();
  return textRect;
}

Rect _paintFooter(
  Canvas canvas, {
  required Size size,
  required _PageFrame frame,
  required ReaderTheme theme,
  required QcfPage page,
}) {
  final textPainter = TextPainter(
    text: TextSpan(text: arabicDigits(page.page), style: frame.metaStyle),
    textDirection: TextDirection.rtl,
    textScaler: TextScaler.noScaling,
    maxLines: 1,
  )..layout();
  const markWidth = 52.0;
  const gap = 12.0;
  final contentWidth = markWidth * 2 + gap * 2 + textPainter.width;
  final left = (size.width - contentWidth) / 2;
  final centerY = size.height - frame.safeBottom - frame.footer / 2;
  final markPaint = Paint()..color = theme.accent.withValues(alpha: 0.75);
  final top = centerY - 1.4 / 2;
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, markWidth, 1.4),
      const Radius.circular(1),
    ),
    markPaint,
  );
  textPainter.paint(
    canvas,
    Offset(left + markWidth + gap, centerY - textPainter.height / 2),
  );
  final rightMark = left + markWidth + gap + textPainter.width + gap;
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(rightMark, top, markWidth, 1.4),
      const Radius.circular(1),
    ),
    markPaint,
  );
  final textRect = Rect.fromLTWH(
    left + markWidth + gap,
    centerY - textPainter.height / 2,
    textPainter.width,
    textPainter.height,
  );
  textPainter.dispose();
  return textRect;
}

void _paintTextLine(
  Canvas canvas, {
  required Size size,
  required _PageFrame frame,
  required QcfLine line,
  required List<int> wordIndices,
  required double centerY,
  required String family,
  required ReaderTheme theme,
  required void Function(QcfWord word, Rect rect, int wordIndex) onWord,
}) {
  final painters = <TextPainter>[];
  final widths = <double>[];
  final style = TextStyle(
    fontFamily: family,
    fontSize: frame.size,
    height: 1,
    color: theme.ink,
  );
  var rowWidth = 0.0;
  for (final word in line.words) {
    if (word.glyphs.isEmpty) {
      painters.add(
        TextPainter(
          text: const TextSpan(text: ''),
          textDirection: TextDirection.rtl,
        )..layout(),
      );
      widths.add(0);
      continue;
    }
    final painter = TextPainter(
      text: TextSpan(text: word.glyphs, style: style),
      textDirection: TextDirection.rtl,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    painters.add(painter);
    widths.add(painter.width);
    rowWidth += painter.width + frame.size * 0.12;
  }
  final scale = rowWidth <= 0
      ? 1.0
      : math.min<double>(1, math.max(0, size.width) / rowWidth);
  var cursor = (size.width + rowWidth * scale) / 2;
  for (var i = 0; i < painters.length; i++) {
    final painter = painters[i];
    final pad = frame.size * 0.06 * scale;
    final width = widths[i] * scale;
    final height = painter.height * scale;
    final left = cursor - pad - width;
    final top = centerY - height / 2;
    if (width > 0 && height > 0) {
      canvas
        ..save()
        ..translate(left, top)
        ..scale(scale);
      painter.paint(canvas, Offset.zero);
      canvas.restore();
    }
    onWord(
      line.words[i],
      Rect.fromLTWH(left, top, width, height),
      wordIndices[i],
    );
    cursor -= (widths[i] + frame.size * 0.12) * scale;
    painter.dispose();
  }
}

Rect _paintSurahHeader(
  Canvas canvas, {
  required double width,
  required double lineTop,
  required double lineHeight,
  required double bandSide,
  required String name,
  required bool dark,
  required ui.Image? image,
}) {
  final available = math.max<double>(1, width - bandSide * 2);
  final bandHeight = math.min(
    lineHeight,
    available / SurahHeaderBand.artworkAspect,
  );
  final bandWidth = bandHeight * SurahHeaderBand.artworkAspect;
  final left = (width - bandWidth) / 2;
  final top = lineTop + (lineHeight - bandHeight) / 2;
  if (image != null) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(left, top, bandWidth, bandHeight),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }
  final ink = dark ? const Color(0xFFF6EDD6) : const Color(0xFF3B2F1A);
  final painter = TextPainter(
    text: TextSpan(
      text: name,
      style: TextStyle(
        fontFamily: kQuranicFace,
        fontSize: bandHeight * 0.56,
        fontWeight: FontWeight.w700,
        height: 1,
        color: ink,
      ),
    ),
    textDirection: TextDirection.rtl,
    textScaler: TextScaler.noScaling,
    maxLines: 1,
  )..layout();
  final boxWidth =
      bandWidth *
      (SurahHeaderBand.cartoucheRight - SurahHeaderBand.cartoucheLeft);
  final boxHeight = bandHeight * 0.62;
  final scale = math.min<double>(
    1,
    math.min(
      boxWidth / math.max(1, painter.width),
      boxHeight / math.max(1, painter.height),
    ),
  );
  final drawWidth = painter.width * scale;
  final drawHeight = painter.height * scale;
  canvas
    ..save()
    ..translate(
      left + (bandWidth - drawWidth) / 2,
      top + (bandHeight - drawHeight) / 2,
    )
    ..scale(scale);
  painter.paint(canvas, Offset.zero);
  canvas.restore();
  painter.dispose();
  return Rect.fromLTWH(left, top, bandWidth, bandHeight);
}

Rect _paintBasmala(
  Canvas canvas, {
  required double width,
  required double lineTop,
  required double lineHeight,
  required Color ink,
  required ui.Image? image,
}) {
  final height = lineHeight * 0.58;
  final ratio = image == null || image.height <= 0
      ? 1280 / 251
      : image.width / image.height;
  final drawWidth = height * ratio;
  final left = (width - drawWidth) / 2;
  final top = lineTop + (lineHeight - height) / 2;
  final dest = Rect.fromLTWH(left, top, drawWidth, height);
  if (image == null) return dest;
  final paint = Paint()
    ..filterQuality = FilterQuality.medium
    ..colorFilter = ColorFilter.mode(ink, BlendMode.srcIn);
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    dest,
    paint,
  );
  return dest;
}

/// Warms the rasteriser for an already-prepared page without rebuilding or
/// re-laying it out. The throw-away image is disposed immediately.
Future<void> warmQcfPagePicture(
  QcfPageRender render, {
  required double pixelRatio,
  bool Function()? isCancelled,
}) async {
  if (pixelRatio <= 0) return;
  final cancelled = isCancelled ?? () => false;
  if (cancelled()) return;
  final image = await render.picture.toImage(
    (render.size.width * pixelRatio).ceil(),
    (render.size.height * pixelRatio).ceil(),
  );
  image.dispose();
}
