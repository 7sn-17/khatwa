import 'dart:math' as math;

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Direct image links for the friends screen. Index 0 is the centre
/// avatar, 1-4 are the friends around it. The images are loaded from the
/// internet (never bundled); until one loads, its letter shows instead.
const List<String> kOnboardingAvatarUrls = <String>[
  'https://iili.io/oIkCLMb.jpg',
  'https://iili.io/oIkxonn.jpg',
  'https://iili.io/oIkxtKG.md.jpg',
  'https://iili.io/oIkzWfs.jpg',
  'https://iili.io/oIkzseV.md.jpg',
];

/// Letters shown while an avatar image is loading or if it fails.
const List<String> _kAvatarFallbackLetters = <String>['', 'م', 'س', 'ل', 'ي'];

/// Three animated onboarding screens: the daily wird, friends who
/// encourage you, and the streak. UI only — [onDone] is called by the last
/// button **and** by «تخطي», which skips the rest of the slides and goes
/// straight to login (the caller marks onboarding as seen either way).
/// Light/dark follows the phone's theme.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  static const int _pageCount = 3;

  final PageController _pages = PageController();

  /// Entrance timeline of the visible page (restarted on every page).
  late final AnimationController _play;

  /// Endless ambient loop (24 s); every loop effect uses a whole number of
  /// cycles inside it so the seam is invisible.
  late final AnimationController _loop;

  int _page = 0;

  @override
  void initState() {
    super.initState();
    _play = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    _loop = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _play.value = 1;
      _loop.stop();
    } else {
      if (!_play.isAnimating && _play.value == 0) _play.forward();
      if (!_loop.isAnimating) _loop.repeat();
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _play.dispose();
    _loop.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() => _page = index);
    if (!MediaQuery.disableAnimationsOf(context)) _play.forward(from: 0);
  }

  void _next() {
    if (_page == _pageCount - 1) {
      widget.onDone();
    } else {
      _pages.nextPage(
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _skip() {
    // Skip goes straight to login: the slides are an introduction, and a member
    // who does not want it should not be pushed through the remaining two. The
    // caller marks onboarding as seen, so the router never returns here.
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final last = _page == _pageCount - 1;
    final titles = <String>[
      l10n.onboarding1Title,
      l10n.onboarding2Title,
      l10n.onboarding3Title,
    ];
    final bodies = <String>[
      l10n.onboarding1Body,
      l10n.onboarding2Body,
      l10n.onboarding3Body,
    ];

    return Scaffold(
      backgroundColor: KhatwaColors.hero,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-0.6, -1),
            end: Alignment(0.6, 1),
            colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
          ),
        ),
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _loop,
                  builder: (context, _) =>
                      CustomPaint(painter: _GlowPainter(_loop.value)),
                ),
              ),
            ),
            Column(
              children: <Widget>[
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(22.w, 18.h, 22.w, 0),
                    child: Row(
                      children: <Widget>[
                        Text.rich(
                          const TextSpan(
                            text: 'خطوة',
                            children: <InlineSpan>[
                              TextSpan(
                                text: '.',
                                style: TextStyle(color: KhatwaColors.gold),
                              ),
                            ],
                          ),
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 19.sp,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const Spacer(),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 300),
                          opacity: last ? 0 : 1,
                          child: IgnorePointer(
                            ignoring: last,
                            child: GestureDetector(
                              onTap: _skip,
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16.w,
                                  vertical: 9.h,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(99.w),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.2),
                                  ),
                                ),
                                child: Text(
                                  l10n.onboardingSkip,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontFamily,
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: _onPageChanged,
                    children: <Widget>[
                      for (int i = 0; i < _pageCount; i++)
                        AnimatedBuilder(
                          animation: Listenable.merge(<Listenable>[
                            _play,
                            _loop,
                          ]),
                          builder: (context, _) {
                            final t = i == _page ? _play.value : 0.0;
                            return Center(
                              child: switch (i) {
                                0 => _WirdSlide(
                                  l10n: l10n,
                                  t: t,
                                  loop: _loop.value,
                                  dark: dark,
                                ),
                                1 => _FriendsSlide(
                                  l10n: l10n,
                                  t: t,
                                  loop: _loop.value,
                                ),
                                _ => _StreakSlide(
                                  l10n: l10n,
                                  t: t,
                                  loop: _loop.value,
                                ),
                              },
                            );
                          },
                        ),
                    ],
                  ),
                ),
                _buildSheet(
                  context,
                  l10n,
                  dark,
                  titles[_page],
                  bodies[_page],
                  last,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSheet(
    BuildContext context,
    AppLocalizations l10n,
    bool dark,
    String title,
    String body,
    bool last,
  ) {
    final ink = dark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = dark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: dark ? KhatwaColors.darkCard : Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(34.w)),
      ),
      padding: EdgeInsets.fromLTRB(24.w, 22.h, 24.w, 24.h + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (int i = 0; i < _pageCount; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOutBack,
                  margin: EdgeInsets.symmetric(horizontal: 3.w),
                  width: i == _page ? 26.w : 7.w,
                  height: 7.w,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99.w),
                    color: i == _page
                        ? KhatwaColors.gold
                        : (dark
                              ? KhatwaColors.darkLine
                              : const Color(0xFFD3DFDA)),
                  ),
                ),
            ],
          ),
          SizedBox(height: 18.h),
          SizedBox(
            height: 122.h,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.12),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Column(
                key: ValueKey<int>(_page),
                children: <Widget>[
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 25.sp,
                      fontWeight: FontWeight.w700,
                      color: ink,
                      height: 1.4,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 14.5.sp,
                      color: muted,
                      height: 1.9,
                    ),
                  ),
                ],
              ),
            ),
          ),
          KhatwaPressScale(
            child: SizedBox(
              height: 56.h,
              child: Material(
                color: dark ? KhatwaColors.gold : KhatwaColors.emerald,
                borderRadius: BorderRadius.circular(18.w),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _next,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        last ? l10n.onboardingStart : l10n.onboardingNext,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 16.5.sp,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Icon(
                        LucideIcons.chevronLeft,
                        size: 20.w,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Maps [t] (0..1 timeline) to eased progress between [a] and [b] seconds
/// of the 3-second intro.
double _p(double t, double a, double b, [Curve curve = Curves.easeOutCubic]) {
  final x = ((t * 3 - a) / (b - a)).clamp(0.0, 1.0);
  return curve.transform(x);
}

// ---------------------------------------------------------------------------
// Slide 1 — the daily wird card
// ---------------------------------------------------------------------------

class _WirdSlide extends StatelessWidget {
  const _WirdSlide({
    required this.l10n,
    required this.t,
    required this.loop,
    required this.dark,
  });

  final AppLocalizations l10n;
  final double t;
  final double loop;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final card = dark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final ink = dark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = dark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = dark ? KhatwaColors.darkLine : KhatwaColors.lightSoft;
    final pri = dark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;

    final pop = _p(t, 0.2, 1.1, Curves.easeOutBack);
    final count = _p(t, 0.3, 1.7);
    final bar = _p(t, 0.9, 2.5, Curves.easeInOutCubic);
    final from = (1 + 40 * count).round();
    final to = (5 + 40 * count).round();
    final float = math.sin(loop * 2 * math.pi * 4) * 7;

    // Finish button: pressed -> check -> back, every 4 s (6 cycles / 24 s).
    final c = (loop * 6) % 1.0;
    final armed = t > 0.85;
    final pressed = armed && c > 0.08 && c < 0.14;
    final done = armed && c > 0.15 && c < 0.8;

    return Opacity(
      opacity: pop.clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, (1 - pop) * 30 + float),
        child: Transform.scale(
          scale: 0.6 + 0.4 * pop,
          child: Container(
            width: math.min(MediaQuery.sizeOf(context).width * 0.82, 330.w),
            padding: EdgeInsets.all(20.w),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(26.w),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 50,
                  offset: Offset(0, 26),
                  spreadRadius: -18,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 5.h,
                  ),
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: BorderRadius.circular(99.w),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 6.w,
                        height: 6.w,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: KhatwaColors.gold,
                        ),
                      ),
                      SizedBox(width: 6.w),
                      Text(
                        l10n.onboardingWirdLabel,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                          color: pri,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 14.h),
                // The range reads right-to-left like the rest of the app: in
                // RTL the first child sits rightmost, so `from` (41) leads, the
                // arrow points left toward `to` (45), and the day reads
                // «41 ← 45» — start, then end — never backwards.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    Text(
                      '$from',
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 50.sp,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        height: 1,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Text(
                      '←',
                      style: TextStyle(
                        fontSize: 26.sp,
                        color: KhatwaColors.gold,
                        height: 1,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Text(
                      '$to',
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 50.sp,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        height: 1,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      l10n.onboardingPagesCount,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13.sp,
                        color: muted,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16.h),
                ClipRRect(
                  borderRadius: BorderRadius.circular(9.w),
                  child: Container(
                    height: 8.h,
                    color: soft,
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: bar,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: <Color>[pri, KhatwaColors.gold],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 16.h),
                Transform.scale(
                  scale: pressed ? 0.95 : 1,
                  child: Container(
                    height: 48.h,
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: KhatwaColors.gold,
                      borderRadius: BorderRadius.circular(15.w),
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (child, a) =>
                          ScaleTransition(scale: a, child: child),
                      child: done
                          ? Icon(
                              LucideIcons.check,
                              key: const ValueKey<String>('check'),
                              size: 28.w,
                              color: Colors.white,
                            )
                          : Text(
                              l10n.onboardingFinish,
                              key: const ValueKey<String>('label'),
                              style: TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Slide 2 — friends orbiting you
// ---------------------------------------------------------------------------

class _FriendsSlide extends StatelessWidget {
  const _FriendsSlide({
    required this.l10n,
    required this.t,
    required this.loop,
  });

  final AppLocalizations l10n;
  final double t;
  final double loop;

  static const List<Color> _colors = <Color>[
    Color(0xFF2E7CC0),
    Color(0xFF8B5CF6),
    Color(0xFF1E8E5A),
    Color(0xFFD2544C),
  ];

  @override
  Widget build(BuildContext context) {
    final size = math.min(MediaQuery.sizeOf(context).width * 0.78, 300.w);
    final radius = size * 0.38;
    final centerPop = _p(t, 0.2, 1, Curves.easeOutBack);
    final spin = loop * 2 * math.pi; // one turn per 24 s

    // Heart rising from the centre avatar every 3 s (8 cycles / 24 s).
    final h = (loop * 8) % 1.0;
    final heartOpacity = t < 0.5
        ? 0.0
        : h < 0.2
        ? h / 0.2
        : h < 0.7
        ? 1.0
        : 1 - (h - 0.7) / 0.3;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          CustomPaint(
            size: Size(size, size),
            painter: _OrbitPainter(radius: radius, outer: size * 0.49),
          ),
          Transform.scale(
            scale: centerPop,
            child: _Avatar(
              index: 0,
              diameter: 96.w,
              borderWidth: 4.w,
              label: l10n.onboardingYou,
            ),
          ),
          for (int k = 0; k < 4; k++)
            Builder(
              builder: (context) {
                final angle = -math.pi / 2 + k * math.pi / 2 + spin;
                final pop = _p(
                  t,
                  0.4 + 0.2 * k,
                  1.1 + 0.2 * k,
                  Curves.easeOutBack,
                );
                return Transform.translate(
                  offset: Offset(
                    math.cos(angle) * radius,
                    math.sin(angle) * radius,
                  ),
                  child: Transform.scale(
                    scale: pop,
                    child: _Avatar(
                      index: k + 1,
                      diameter: 56.w,
                      borderWidth: 3.w,
                      color: _colors[k],
                      badge: k < 3,
                    ),
                  ),
                );
              },
            ),
          Opacity(
            opacity: heartOpacity.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, -20 + 40 - h * 120),
              child: Transform.scale(
                scale: 0.4 + h * 1.0,
                child: Icon(
                  Icons.favorite,
                  size: 30.w,
                  color: KhatwaColors.heartDark,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Round avatar: the linked image, with a letter while it loads or if it
/// fails. A clear green check badge sits on the corner when [badge] is set.
class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.index,
    required this.diameter,
    required this.borderWidth,
    this.color = KhatwaColors.gold,
    this.badge = false,
    this.label,
  });

  final int index;
  final double diameter;
  final double borderWidth;
  final Color color;
  final bool badge;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final letter = label ?? _kAvatarFallbackLetters[index];
    final placeholder = Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontSize: diameter * 0.4,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
    return SizedBox(
      width: diameter,
      height: diameter,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.92),
                width: borderWidth,
              ),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x4D000000),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: ClipOval(
              child: KhatwaImage(
                url: kOnboardingAvatarUrls[index],
                width: diameter,
                height: diameter,
                fit: BoxFit.cover,
                placeholder: placeholder,
                errorWidget: placeholder,
              ),
            ),
          ),
          if (badge)
            Positioned(
              bottom: -9.w,
              left: -9.w,
              child: Container(
                width: 28.w,
                height: 28.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF16A34A),
                  border: Border.all(color: Colors.white, width: 3.w),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x59000000),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(
                  LucideIcons.check,
                  size: 15.w,
                  color: Colors.white,
                  weight: 700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({required this.radius, required this.outer});

  final double radius;
  final double outer;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(
      c,
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5.w
        ..color = Colors.white.withValues(alpha: 0.08),
    );
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5.w
      ..color = const Color(0x66F0CF86);
    final dashLen = 7.w;
    final gap = 6.w;
    final circumference = 2 * math.pi * radius;
    double drawn = 0;
    while (drawn < circumference) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: radius),
        drawn / radius,
        dashLen / radius,
        false,
        dash,
      );
      drawn += dashLen + gap;
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      old.radius != radius || old.outer != outer;
}

// ---------------------------------------------------------------------------
// Slide 3 — the streak
// ---------------------------------------------------------------------------

class _StreakSlide extends StatelessWidget {
  const _StreakSlide({required this.l10n, required this.t, required this.loop});

  final AppLocalizations l10n;
  final double t;
  final double loop;

  @override
  Widget build(BuildContext context) {
    final pop = _p(t, 0.2, 1.1, Curves.easeOutBack);
    final count = _p(t, 0.1, 1.9);
    final days = (30 * count).round();
    final glow = 1 + math.sin(loop * 2 * math.pi * 12) * 0.12; // 2 s
    final flick = 1 + math.sin(loop * 2 * math.pi * 13) * 0.05;
    final letters = l10n.onboardingWeekDays.split('');

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 150.w,
          height: 150.w,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: <Widget>[
              Transform.scale(
                scale: glow,
                child: Container(
                  width: 210.w,
                  height: 210.w,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[Color(0x73F0CF86), Color(0x00F0CF86)],
                      stops: <double>[0, 0.65],
                    ),
                  ),
                ),
              ),
              Opacity(
                opacity: pop.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: (0.4 + 0.6 * pop) * flick,
                  child: Icon(
                    Icons.local_fire_department,
                    size: 130.w,
                    color: const Color(0xFFF0CF86),
                    shadows: const <Shadow>[
                      Shadow(color: Color(0xB3F0CF86), blurRadius: 18),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 6.h),
        Text(
          '$days',
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 62.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            height: 1,
          ),
        ),
        SizedBox(height: 2.h),
        Text(
          l10n.onboardingStreakDays,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 15.sp,
            color: Colors.white.withValues(alpha: 0.75),
          ),
        ),
        SizedBox(height: 22.h),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int k = 0; k < letters.length; k++)
              Builder(
                builder: (context) {
                  final p = _p(
                    t,
                    0.9 + 0.22 * k,
                    1.4 + 0.22 * k,
                    Curves.easeOutBack,
                  );
                  return Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.5.w),
                    child: Transform.scale(
                      scale: 1 + 0.1 * p.clamp(0.0, 1.0),
                      child: Container(
                        width: 34.w,
                        height: 34.w,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.lerp(
                            Colors.white.withValues(alpha: 0.12),
                            const Color(0xFFF0CF86),
                            p.clamp(0.0, 1.0),
                          ),
                        ),
                        child: p > 0.4
                            ? Icon(
                                LucideIcons.check,
                                size: 17.w,
                                color: const Color(0xFF0A3A33),
                                weight: 700,
                              )
                            : Text(
                                letters[k],
                                style: TextStyle(
                                  fontFamily: AppTheme.fontFamily,
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.5),
                                ),
                              ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// Soft gold glow drifting in the top corner.
class _GlowPainter extends CustomPainter {
  _GlowPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final a = math.sin(progress * 2 * math.pi * 2);
    final c = Offset(90.w + 20.w * a, 115.h + 25.h * a);
    canvas.drawCircle(
      c,
      210.w,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0x38F0CF86), Color(0x00F0CF86)],
          stops: <double>[0, 0.65],
        ).createShader(Rect.fromCircle(center: c, radius: 210.w)),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.progress != progress;
}
