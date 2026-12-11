import 'dart:ui' show Offset, Path;

/// One dot (nuqta) of the wordmark: its outline and its centre, both in the
/// wordmark's own coordinate space ([KhatwaWordmark.width] x
/// [KhatwaWordmark.height]).
class WordmarkDot {
  /// Creates a dot from SVG path [data] and its [center].
  const WordmarkDot(this.data, this.center);

  /// SVG path data of the dot.
  final String data;

  /// The dot's centre, used to scale it in place.
  final Offset center;

  /// The dot's outline as a [Path].
  Path get path => KhatwaWordmark.parse(data);
}

/// The name «خطوة» as vector outlines.
///
/// The outlines come straight from the app's own font (IBM Plex Sans Arabic
/// Bold), shaped as one connected Arabic word, so the letters join exactly
/// as the font draws them and the wordmark never depends on text layout.
/// The dots are kept apart from the body so they can appear on their own.
/// The path data is split across adjacent literals to stay inside the
/// 80-character rule; the space each piece ends with is an SVG separator the
/// parser ignores, so the geometry is exactly the font's.
abstract final class KhatwaWordmark {
  /// Width of the wordmark's coordinate space.
  static const double width = 2373;

  /// Height of the wordmark's coordinate space.
  static const double height = 1040;

  /// The word without its dots.
  static Path body() => parse(_bodyData);

  /// The three dots: one over the first letter, two over the last.
  static List<WordmarkDot> dots() => const <WordmarkDot>[
    WordmarkDot(
      'M313 236Q287 236 270.5 220Q254 204 254 169Q254 134 270.5 118 '
      'Q287 102 313 102H333Q359 102 375.5 118Q392 134 392 169 '
      'Q392 204 375.5 220Q359 236 333 236Z',
      Offset(323, 169),
    ),
    WordmarkDot(
      'M155 236Q129 236 112.5 220Q96 204 96 169Q96 134 112.5 118 '
      'Q129 102 155 102H175Q201 102 217.5 118Q234 134 234 169 '
      'Q234 204 217.5 220Q201 236 175 236Z',
      Offset(165, 169),
    ),
    WordmarkDot(
      'M1965 247Q1939 247 1922.5 231Q1906 215 1906 180 '
      'Q1906 145 1922.5 129Q1939 113 1965 113H1985Q2011 113 2027.5 129 '
      'Q2044 145 2044 180Q2044 215 2027.5 231Q2011 247 1985 247Z',
      Offset(1975, 180),
    ),
  ];

  /// Parses the small SVG subset used here: M, L, H, V, Q and Z, absolute.
  static Path parse(String data) {
    final path = Path();
    final tokens = RegExp(r'[MLHVQZ]|-?\d+(?:\.\d+)?')
        .allMatches(data)
        .map((m) => m[0]!)
        .toList();
    final isCommand = RegExp(r'^[MLHVQZ]$');
    var i = 0;
    var x = 0.0;
    var y = 0.0;
    var startX = 0.0;
    var startY = 0.0;
    var cmd = 'M';
    double next() => double.parse(tokens[i++]);
    while (i < tokens.length) {
      if (isCommand.hasMatch(tokens[i])) {
        cmd = tokens[i++];
        if (cmd == 'Z') {
          path.close();
          x = startX;
          y = startY;
          continue;
        }
      }
      switch (cmd) {
        case 'M':
          x = next();
          y = next();
          startX = x;
          startY = y;
          path.moveTo(x, y);
          cmd = 'L';
        case 'L':
          x = next();
          y = next();
          path.lineTo(x, y);
        case 'H':
          x = next();
          path.lineTo(x, y);
        case 'V':
          y = next();
          path.lineTo(x, y);
        case 'Q':
          final cx = next();
          final cy = next();
          x = next();
          y = next();
          path.quadraticBezierTo(cx, cy, x, y);
        default:
          i++;
      }
    }
    return path;
  }
}

const String _bodyData =
    'M241 782Q141 782 85.5 729Q30 676 30 579Q30 519 60 456Q90 393 151 335 '
    'L171 316H317L338 334Q398 385 425 438Q452 491 452 557 '
    'Q452 663 396.5 722.5Q341 782 241 782ZM251 632Q299 632 325.5 615 '
    'Q352 598 352 569Q352 560 348.5 550Q345 540 335 528Q325 516 308 500 '
    'Q291 484 264 463L229 436H221L192 464Q175 481 163 494 '
    'Q151 507 143.5 518.5Q136 530 133 541Q130 552 130 564 '
    'Q130 594 156.5 613Q183 632 231 632ZM502 860H566Q661 860 718.5 836 '
    'Q776 812 800 770H684Q603 770 557.5 722.5Q512 675 512 590 '
    'Q512 538 527.5 493.5Q543 449 570.5 416.5Q598 384 635.5 365.5 '
    'Q673 347 717 347Q808 347 861 419Q914 491 919 620H970V740L940 770H906 '
    'Q878 885 795.5 947.5Q713 1010 576 1010H502ZM612 570 '
    'Q612 597 634 608.5Q656 620 694 620H819V617Q819 563 786.5 530 '
    'Q754 497 704 497Q665 497 638.5 517.5Q612 538 612 570ZM1671 770 '
    'Q1636 770 1604.5 761.5Q1573 753 1545 730Q1481 770 1363 770H940V650 '
    'L970 620H1015L1040 577V30H1160V286L1148 403L1156 407 '
    'Q1207 354 1265 330.5Q1323 307 1393 307Q1511 307 1570 371.5 '
    'Q1629 436 1629 551Q1629 589 1622 617Q1647 620 1671 620H1701V740Z '
    'M1363 620Q1411 620 1442.5 616.5Q1474 613 1493.5 604.5 '
    'Q1513 596 1521 581Q1529 566 1529 542Q1529 499 1501 478 '
    'Q1473 457 1408 457H1378Q1333 457 1299 460.5Q1265 464 1239 474 '
    'Q1213 484 1192 502Q1171 520 1152 549L1109 614L1112 620Z '
    'M1671 650 1701 620H1770Q1826 620 1870.5 618.5Q1915 617 1955 611 '
    'Q1995 605 2033 593Q2071 581 2114 560L2151 542V537L1991 503L1840 466 '
    'V541H1725V464Q1725 393 1755.5 360Q1786 327 1849 327 '
    'Q1857 327 1865.5 328Q1874 329 1885.5 331Q1897 333 1913 337 '
    'Q1929 341 1953 347L2146 397Q2186 408 2232 414Q2278 420 2323 420H2343 '
    'V570H2265L2171 634Q2105 679 2052.5 705.5Q2000 732 1953 746.5 '
    'Q1906 761 1862 765.5Q1818 770 1770 770H1671Z';
