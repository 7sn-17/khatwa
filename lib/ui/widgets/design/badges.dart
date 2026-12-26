// SVG path and markup fragments are split across lines for readability; the
// SVG itself is the approved artwork and must not gain spaces between pieces.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// The three medal silhouettes of the approved badge artwork.
enum MedalShape { wreath, star, wing }

/// The badge grouping on the statistics screen.
enum BadgeKind { season, allTime, achievement }

/// The metal palettes, verbatim from the approved design.
abstract final class MedalMetal {
  /// Royal purple metal (all-time leader and top tier).
  static const royal = [
    Color(0xFFF6EAFF),
    Color(0xFFB48BE0),
    Color(0xFF4E2A7A),
    Color(0xFFDCC2FF),
  ];

  /// Gold.
  static const gold = [
    Color(0xFFFFF6C8),
    Color(0xFFF2C14E),
    Color(0xFF9A6412),
    Color(0xFFFFE08A),
  ];

  /// Silver.
  static const silver = [
    Color(0xFFFFFFFF),
    Color(0xFFC3D0DA),
    Color(0xFF5D7183),
    Color(0xFFE8F0F6),
  ];

  /// Bronze.
  static const bronze = [
    Color(0xFFFFE3CC),
    Color(0xFFD98A55),
    Color(0xFF7C3F1D),
    Color(0xFFF6B98C),
  ];

  /// Emerald.
  static const emerald = [
    Color(0xFFE6FFF4),
    Color(0xFF58C9A5),
    Color(0xFF0B5545),
    Color(0xFFA8F0D8),
  ];
}

/// One of the 16 badges.
class BadgeDef {
  /// Creates a badge definition.
  const BadgeDef({
    required this.id,
    required this.name,
    required this.description,
    required this.howTo,
    required this.symbol,
    required this.metal,
    required this.ribbon,
    required this.kind,
    this.shape = MedalShape.wreath,
  });

  /// Stable server id.
  final String id;

  /// Arabic name from the approved design.
  final String name;

  /// One-line meaning from the approved design.
  final String description;

  /// How the member earns this badge (shown when the badge is tapped).
  final String howTo;

  /// Symbol glyph id.
  final String symbol;

  /// Metal gradient stops.
  final List<Color> metal;

  /// Ribbon colour.
  final Color ribbon;

  /// Grouping.
  final BadgeKind kind;

  /// Medal silhouette.
  final MedalShape shape;

  /// Season badges repeat with a ×N counter; achievements never repeat.
  bool get repeatable => kind == BadgeKind.season;
}

/// All 16 badges, designs exactly as approved.
abstract final class KhatwaBadges {
  /// The full catalog in display order.
  static const all = <BadgeDef>[
    BadgeDef(
      id: 'champion_week',
      name: 'بطل الأسبوع',
      description: 'الأول أسبوعياً',
      howTo: 'تصدّر ترتيب النقاط في الأسبوع (من السبت إلى الجمعة).',
      symbol: 'crown',
      metal: MedalMetal.gold,
      ribbon: Color(0xFF9C2438),
      kind: BadgeKind.season,
    ),
    BadgeDef(
      id: 'champion_month',
      name: 'بطل الشهر',
      description: 'الأول شهرياً',
      howTo: 'تصدّر ترتيب النقاط في الشهر الميلادي.',
      symbol: 'trophy',
      metal: MedalMetal.gold,
      ribbon: Color(0xFF0E5A4F),
      kind: BadgeKind.season,
    ),
    BadgeDef(
      id: 'top_three',
      name: 'الثلاثة الأوائل',
      description: 'أنهى أسبوعاً أو شهراً ضمنهم',
      howTo: 'أنهِ ضمن أفضل ثلاثة في ترتيب الأسبوع أو الشهر.',
      symbol: 'star',
      metal: MedalMetal.silver,
      ribbon: Color(0xFF0F6A55),
      kind: BadgeKind.season,
    ),
    BadgeDef(
      id: 'top_ten',
      name: 'العشرة الأوائل',
      description: 'أنهى أسبوعاً أو شهراً ضمنهم',
      howTo: 'أنهِ ضمن أفضل عشرة في ترتيب الأسبوع أو الشهر.',
      symbol: 'star',
      metal: MedalMetal.bronze,
      ribbon: Color(0xFF27508F),
      kind: BadgeKind.season,
    ),
    BadgeDef(
      id: 'perfect_week',
      name: 'أسبوع تام',
      description: 'الورد 7 أيام من 7',
      howTo: 'أكمل وردك في الأيام السبعة كلها خلال الأسبوع.',
      symbol: 'moon',
      metal: MedalMetal.silver,
      ribbon: Color(0xFF1C2F5E),
      kind: BadgeKind.season,
      shape: MedalShape.star,
    ),
    BadgeDef(
      id: 'khatwa_leader',
      name: 'متصدّر خطوة',
      description: 'الأول في كل الأوقات حالياً',
      howTo: 'كن الأول في ترتيب النقاط لكل الأوقات.',
      symbol: 'gem',
      metal: MedalMetal.royal,
      ribbon: Color(0xFF43206E),
      kind: BadgeKind.allTime,
      shape: MedalShape.star,
    ),
    BadgeDef(
      id: 'first_khatmah',
      name: 'الختمة الأولى',
      description: 'أتمّ أول ختمة له',
      howTo: 'أتمّ ختمة كاملة من المصحف (604 صفحات).',
      symbol: 'book',
      metal: MedalMetal.gold,
      ribbon: Color(0xFF1D6D72),
      kind: BadgeKind.achievement,
    ),
    BadgeDef(
      id: 'five_khatmahs',
      name: 'صاحب الخمس',
      description: 'خمس ختمات',
      howTo: 'أتمّ خمس ختمات كاملة من المصحف.',
      symbol: 'book',
      metal: MedalMetal.royal,
      ribbon: Color(0xFF43206E),
      kind: BadgeKind.achievement,
      shape: MedalShape.wing,
    ),
    BadgeDef(
      id: 'thousand_pages',
      name: 'قارئ الألف',
      description: '1000 صفحة',
      howTo: 'اقرأ 1000 صفحة محتسبة.',
      symbol: 'pages',
      metal: MedalMetal.silver,
      ribbon: Color(0xFF27508F),
      kind: BadgeKind.achievement,
      shape: MedalShape.wing,
    ),
    BadgeDef(
      id: 'bidder',
      name: 'المزايد',
      description: '100 صفحة قراءة زائدة',
      howTo: 'اقرأ 100 صفحة قراءة زائدة (مزايدة).',
      symbol: 'pages',
      metal: MedalMetal.emerald,
      ribbon: Color(0xFF0F6A55),
      kind: BadgeKind.achievement,
      shape: MedalShape.wing,
    ),
    BadgeDef(
      id: 'dhakir',
      name: 'الذاكر',
      description: 'أذكار 30 يوماً',
      howTo: 'أكمل الأذكار في 30 يوماً.',
      symbol: 'sun',
      metal: MedalMetal.emerald,
      ribbon: Color(0xFF8A6A14),
      kind: BadgeKind.achievement,
    ),
    BadgeDef(
      id: 'inviter',
      name: 'داعي الخير',
      description: '10 دعوات مكتملة',
      howTo: 'ادعُ 10 أصدقاء وأتموا أول ورد لهم.',
      symbol: 'hands',
      metal: MedalMetal.emerald,
      ribbon: Color(0xFF0F6A55),
      kind: BadgeKind.achievement,
      shape: MedalShape.wing,
    ),
    BadgeDef(
      id: 'streak_30',
      name: 'ثبات 30',
      description: 'سلسلة 30 يوماً',
      howTo: 'حافظ على سلسلة ورد متصلة 30 يوماً.',
      symbol: 'flame',
      metal: MedalMetal.emerald,
      ribbon: Color(0xFFA4421F),
      kind: BadgeKind.achievement,
      shape: MedalShape.wing,
    ),
    BadgeDef(
      id: 'streak_60',
      name: 'ثبات 60',
      description: 'سلسلة 60 يوماً',
      howTo: 'حافظ على سلسلة ورد متصلة 60 يوماً.',
      symbol: 'flame',
      metal: MedalMetal.silver,
      ribbon: Color(0xFFA4421F),
      kind: BadgeKind.achievement,
      shape: MedalShape.wing,
    ),
    BadgeDef(
      id: 'streak_90',
      name: 'ثبات 90',
      description: 'سلسلة 90 يوماً',
      howTo: 'حافظ على سلسلة ورد متصلة 90 يوماً.',
      symbol: 'flame',
      metal: MedalMetal.gold,
      ribbon: Color(0xFF9C2438),
      kind: BadgeKind.achievement,
      shape: MedalShape.star,
    ),
    BadgeDef(
      id: 'streak_100',
      name: 'ثبات 100',
      description: 'سلسلة 100 يوم',
      howTo: 'حافظ على سلسلة ورد متصلة 100 يوم.',
      symbol: 'flame',
      metal: MedalMetal.royal,
      ribbon: Color(0xFF43206E),
      kind: BadgeKind.achievement,
      shape: MedalShape.star,
    ),
  ];

  /// Finds a badge by its server id.
  static BadgeDef byId(String id) =>
      all.firstWhere((b) => b.id == id, orElse: () => all.first);

  /// Finds a badge by id, or null when the server sent an unknown id.
  static BadgeDef? tryById(String id) {
    for (final badge in all) {
      if (badge.id == id) return badge;
    }
    return null;
  }

  /// The three season badges shown together on the statistics screen.
  static List<BadgeDef> ofKind(BadgeKind kind) =>
      all.where((b) => b.kind == kind).toList();
}

const _symPaths = {
  'gem': 'M32 28h36l14 17-32 35-32-35zM30 46h40L50 70z',
  'pages': 'M28 20h30l14 14v46H28zM36 40h28v5H36zm0 12h28v5H36zm0 12h20v5H36z',
  'moon': 'M60 20c-24 4-38 34-20 52 14 13 34 9 42-3-30 3-44-27-22-49z',
  'hands':
      'M38 44a12 12 0 1024 0 12 12 0 10-24 0z'
      'M22 82c2-16 12-24 28-24s26 8 28 24z'
      'M74 26h6v10h10v6H80v10h-6V42H64v-6h10z',
  'crown': 'M27 63L22 35l15 12 13-20 13 20 15-12-5 28zM28 68h44v6H28z',
  'trophy':
      'M34 27h32v13c0 12-7 19-13 20v7h10v8H37v-8h10v-7'
      'c-6-1-13-8-13-20zM22 31h10v6h-4c0 6 3 9 6 10l-2 6'
      'c-7-2-10-9-10-16zm56 0H68v6h4c0 6-3 9-6 10l2 6'
      'c7-2 10-9 10-16z',
  'star': 'M50 23l8 18 20 2-15 13 4 20-17-10-17 10 4-20-15-13 20-2z',
  'flame':
      'M52 22c4 16 21 22 21 39a23 23 0 01-46 0c0-10 6-16 10-21'
      ' 0 7 3 10 7 11-4-12 1-22 8-29z',
  'sun':
      'M50 35a15 15 0 110 30 15 15 0 110-30zM47 20h6v11h-6z'
      'm0 49h6v11h-6zM20 47h11v6H20zm49 0h11v6H69z'
      'M27 31l4-4 8 8-4 4zm34 34l4-4 8 8-4 4z'
      'M27 69l8-8 4 4-8 8zm34-34l8-8 4 4-8 8z',
  'book':
      'M20 33c11-5 21-4 28 3v38c-8-5-18-6-28-3z'
      'm60 0c-11-5-21-4-28 3v38c8-5 18-6 28-3z',
};

int _uid = 0;

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// One badge medal, rendered from the approved `medalArt` SVG.
class BadgeMedal extends StatelessWidget {
  /// Creates a medal.
  const BadgeMedal(
    this.badge, {
    super.key,
    this.size = 92,
    this.locked = false,
  });

  /// The badge.
  final BadgeDef badge;

  /// The medal's width; height is 136/120 of this.
  final double size;

  /// Locked state for the statistics screen only (never in the profile).
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final svg = _medalSvg(badge);
    final height = size * 136 / 120;
    Widget pic = SvgPicture.string(svg, width: size, height: height);
    if (locked) {
      pic = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0.33,
          0.33,
          0.33,
          0,
          0,
          0.33,
          0.33,
          0.33,
          0,
          0,
          0.33,
          0.33,
          0.33,
          0,
          0,
          0,
          0,
          0,
          0.45,
          0,
        ]),
        child: pic,
      );
    }
    return SizedBox(
      width: size,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 6 * size / 92,
            left: 0,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: 3 * size / 92,
                sigmaY: 3 * size / 92,
              ),
              child: SvgPicture.string(
                svg,
                width: size,
                height: height,
                colorFilter: ColorFilter.mode(
                  Colors.black.withValues(alpha: 0.33),
                  BlendMode.srcIn,
                ),
              ),
            ),
          ),
          pic,
        ],
      ),
    );
  }
}

String _medalSvg(BadgeDef badge) {
  final c = badge.metal.map(_hex).toList();
  final rib = _hex(badge.ribbon);
  final g = 'g${++_uid}';
  final leaf = [
    for (var k = 0; k < 9; k++)
      () {
        final a = (112 + k * 15) * math.pi / 180;
        final x = 60 + 47 * math.cos(a);
        final y = 58 + 47 * math.sin(a);
        final r = 112 + k * 15 + 55;
        final l =
            '<ellipse cx="$x" cy="$y" rx="9" ry="3.6" '
            'transform="rotate(${r + 90} $x $y)" fill="url(#${g}m)" '
            'stroke="${c[2]}" stroke-width=".6"/>';
        return '$l<g transform="matrix(-1 0 0 1 120 0)">$l</g>';
      }(),
  ].join();
  String poly(int n, double rOut, double rIn) => [
    for (var k = 0; k < n * 2; k++)
      () {
        final a = k * math.pi / n - math.pi / 2;
        final q = k.isOdd ? rIn : rOut;
        return '${(60 + q * math.cos(a)).toStringAsFixed(1)},'
            '${(58 + q * math.sin(a)).toStringAsFixed(1)}';
      }(),
  ].join(' ');
  final back = switch (badge.shape) {
    MedalShape.star =>
      '<polygon points="${poly(16, 58, 44)}" fill="url(#${g}m)" '
          'stroke="${c[2]}"/><polygon points="${poly(8, 52, 40)}" '
          'fill="url(#${g}m)" stroke="${c[0]}" stroke-width=".8"/>',
    MedalShape.wing => [
      for (var k = 0; k < 4; k++)
        () {
          final l =
              '<path d="M34 ${40 + k * 11}C18 ${38 + k * 9} 6 '
              '${28 + k * 10} 1 ${16 + k * 14}C16 ${24 + k * 12} 28 '
              '${28 + k * 11} 42 ${34 + k * 11}z" fill="url(#${g}m)" '
              'stroke="${c[2]}" stroke-width=".8"/>';
          return '$l<g transform="matrix(-1 0 0 1 120 0)">$l</g>';
        }(),
    ].join(),
    MedalShape.wreath => leaf,
  };
  final symbol = _symPaths[badge.symbol] ?? _symPaths['star']!;
  return '<svg viewBox="0 0 120 136"><defs>'
      '<linearGradient id="${g}m" x1="0" y1="0" x2="1" y2="1">'
      '<stop offset="0" stop-color="${c[0]}"/>'
      '<stop offset=".35" stop-color="${c[1]}"/>'
      '<stop offset=".55" stop-color="${c[2]}"/>'
      '<stop offset=".75" stop-color="${c[3]}"/>'
      '<stop offset="1" stop-color="${c[2]}"/></linearGradient>'
      '<radialGradient id="${g}e" cx=".38" cy=".3" r=".8">'
      '<stop offset="0" stop-color="$rib"/>'
      '<stop offset="1" stop-color="#06120f"/></radialGradient></defs>'
      '<path d="M38 80L24 132l17-8 10 12 9-48z" fill="$rib"/>'
      '<path d="M82 80l14 52-17-8-10 12-9-48z" fill="$rib"/>'
      '<path d="M38 80L24 132l9-4 14-46zM82 80l14 52-9-4-14-46z" '
      'fill="#000000" fill-opacity="0.27"/>'
      '$back'
      '<circle cx="60" cy="58" r="40" fill="url(#${g}m)"/>'
      '<circle cx="60" cy="58" r="37" fill="none" stroke="${c[2]}" '
      'stroke-width="3" stroke-dasharray="1.5 2.4"/>'
      '<circle cx="60" cy="58" r="33" fill="url(#${g}m)" '
      'transform="rotate(180 60 58)"/>'
      '<circle cx="60" cy="58" r="28" fill="url(#${g}e)" '
      'stroke="${c[2]}" stroke-width="1.5"/>'
      '<g transform="translate(36 34) scale(.48)">'
      '<path d="$symbol" fill="#0009" transform="translate(2 4)"/>'
      '<path d="$symbol" fill="url(#${g}m)" stroke="${c[0]}" '
      'stroke-width="1"/></g>'
      '<path d="M36 49C41 32 66 25 82 42C66 39 49 41 36 49z" '
      'fill="#fff" opacity=".28"/>'
      '</svg>';
}
