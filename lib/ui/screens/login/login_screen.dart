import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Login screen: Google sign-in only.
///
/// BOLD editorial concept (from 2025 premium login patterns:
/// a giant masthead wordmark, one clear action, generous
/// spacing — e.g. the editorial sign-in with a 112px wordmark
/// and a single bold button):
///
/// The WHOLE screen is deep emerald — no white top half any
/// more. A masthead eyebrow in gold, then the giant wordmark
/// "خطوة" at 88px with a gold full stop and a gold rule under
/// it, the tagline, and one bold statement line. A white sheet
/// rises from the bottom with the welcome heading, the single
/// white Google sign-in button with the official Google "G"
/// SVG — never a drawn icon — the warm note, and three short
/// value rows. A giant faint dashed ring bleeds off the top
/// corner as the only decoration.
///
/// No "only Google" wording anywhere: there is no line saying
/// sign-in is available only with Google; the warm note is the
/// only line under the button. Flat: no shadow anywhere except
/// the button's 1px border.
///
/// The [onGoogleSignIn] callback is wired by the caller to the
/// repo's google_sign_in logic. [errorMessage], when given, is
/// shown in a flat error box under the button (no toast — the
/// button itself is the feedback).
///
/// The sign-in itself belongs to the route (`app_router.dart`), which calls
/// `authRepositoryProvider.signInWithGoogle()` and hands this widget the error
/// to show; the screen stays pure presentation.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.onGoogleSignIn,
    required this.isLoading,
    this.errorMessage,
  });

  final VoidCallback onGoogleSignIn;
  final bool isLoading;

  /// Sign-in failure text from the caller, shown under the button.
  final String? errorMessage;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Staggered entrance: fade + a short rise, one step per section.
  Widget _enter({required int step, required Widget child}) {
    final Animation<double> animation = CurvedAnimation(
      parent: _controller,
      curve: Interval(0.1 * step, 0.3 + 0.1 * step, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: KhatwaColors.hero,
      body: SafeArea(
        bottom: false,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-0.5, -1),
              end: Alignment(0.5, 1),
              colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
            ),
          ),
          child: Stack(
            children: <Widget>[
              // ONE decoration only, and it must be WHOLE: a
              // complete dashed ring fully inside the screen
              // (top-left corner). The previous 260px ring bled
              // off the top/left edges and read as "cut off";
              // the second faint circle bled off the right edge
              // too, so both are gone — this ring is complete.
              Positioned(
                top: 10,
                left: 10,
                child: CustomPaint(
                  size: const Size(110, 110),
                  painter: _LoginDashedCirclePainter(
                    color: const Color(0x59E7C26E),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Masthead eyebrow: gold caps, hairline rules.
                  _enter(
                    step: 0,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: KhatwaColors.gold,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            l10n.loginHeroChip,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: KhatwaColors.goldTextDark,
                              height: 1.4,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.12),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
                            child: const Icon(
                              LucideIcons.bookOpen,
                              size: 19,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  // GIANT wordmark: "خطوة" 88px + gold full stop.
                  _enter(
                    step: 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          RichText(
                            text: TextSpan(
                              style: const TextStyle(
                                fontFamily: AppTheme.fontFamily,
                                fontSize: 88,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.05,
                              ),
                              children: <TextSpan>[
                                TextSpan(text: l10n.appName),
                                const TextSpan(
                                  text: '.',
                                  style: TextStyle(color: KhatwaColors.gold),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            width: 56,
                            height: 5,
                            decoration: BoxDecoration(
                              color: KhatwaColors.gold,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            l10n.appTagline,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Colors.white.withValues(alpha: 0.94),
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.loginBoldStatement,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.72),
                              height: 1.7,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  // White sheet rising from the bottom.
                  _enter(
                    step: 2,
                    child: Container(
                      decoration: BoxDecoration(
                        color: dark ? KhatwaColors.darkCard : Colors.white,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(32),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(24, 26, 24, 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            l10n.loginWelcomeTitle,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            l10n.loginIntro,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.color,
                                  height: 1.8,
                                ),
                          ),
                          const SizedBox(height: 22),
                          KhatwaPressScale(
                            pressedScale: 0.98,
                            child: SizedBox(
                              height: 60,
                              child: Material(
                                color: dark
                                    ? const Color(0xFFFFFFFF)
                                    : Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  side: BorderSide(
                                    color: dark
                                        ? const Color(0xFFDADCE0)
                                        : KhatwaColors.lightLine,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: widget.isLoading
                                      ? null
                                      : widget.onGoogleSignIn,
                                  child: Center(
                                    child: widget.isLoading
                                        ? const SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.5,
                                              color: KhatwaColors.emerald,
                                            ),
                                          )
                                        : Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              SvgPicture.asset(
                                                'assets/images/google_g.svg',
                                                height: 24,
                                                width: 24,
                                              ),
                                              const SizedBox(width: 12),
                                              Text(
                                                l10n.signInWithGoogle,
                                                style: const TextStyle(
                                                  fontFamily:
                                                      AppTheme.fontFamily,
                                                  fontSize: 16.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF1F1F1F),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (widget.errorMessage != null) ...<Widget>[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                // HTML dark danger text/icon: #E08A82.
                                // Plain danger (#C4443B) at 13px on the
                                // dark card is ~3.3:1; the tint is
                                // stronger in dark so the box reads.
                                color:
                                    (dark
                                            ? const Color(0xFFE08A82)
                                            : KhatwaColors.danger)
                                        .withValues(alpha: dark ? 0.14 : 0.08),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    LucideIcons.circleAlert,
                                    size: 18,
                                    color: dark
                                        ? const Color(0xFFE08A82)
                                        : KhatwaColors.danger,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      widget.errorMessage!,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontFamily,
                                        fontSize: 13,
                                        color: dark
                                            ? const Color(0xFFE08A82)
                                            : KhatwaColors.danger,
                                        height: 1.6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Text(
                            l10n.loginWarmNote,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: dark
                                  ? KhatwaColors.emeraldDark
                                  : KhatwaColors.emerald,
                              height: 1.7,
                            ),
                          ),
                          const SizedBox(height: 20),
                          // Value reminder: what the app gives you.
                          Container(
                            decoration: BoxDecoration(
                              color: dark
                                  ? KhatwaColors.darkSoft
                                  : KhatwaColors.lightSoft,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Column(
                              children: <Widget>[
                                _LoginFeatureRow(
                                  icon: LucideIcons.bookOpen,
                                  title: l10n.loginFeature1Title,
                                  detail: l10n.loginFeature1Detail,
                                ),
                                Divider(
                                  height: 1,
                                  color: Theme.of(context).dividerColor,
                                ),
                                _LoginFeatureRow(
                                  icon: LucideIcons.users,
                                  title: l10n.loginFeature2Title,
                                  detail: l10n.loginFeature2Detail,
                                ),
                                Divider(
                                  height: 1,
                                  color: Theme.of(context).dividerColor,
                                ),
                                _LoginFeatureRow(
                                  icon: LucideIcons.flame,
                                  title: l10n.loginFeature3Title,
                                  detail: l10n.loginFeature3Detail,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One value row on the login screen: soft icon tile + title/detail.
class _LoginFeatureRow extends StatelessWidget {
  const _LoginFeatureRow({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: dark ? KhatwaColors.darkCard : Colors.white,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              icon,
              size: 20,
              color: dark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12.5,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dashed ring used for the giant decorative ring on the login
/// hero — flat (no shadow).
class _LoginDashedCirclePainter extends CustomPainter {
  _LoginDashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    const double dash = 7;
    const double gap = 5;
    final radius = size.width / 2 - 2;
    final circumference = 2 * math.pi * radius;
    double drawn = 0;
    while (drawn < circumference) {
      final start = drawn / radius;
      final double end = math.min(
        (drawn + dash) / radius,
        circumference / radius,
      );
      canvas.drawArc(
        Rect.fromCircle(
          center: Offset(size.width / 2, size.height / 2),
          radius: radius,
        ),
        start - math.pi / 2,
        end - start,
        false,
        paint,
      );
      drawn += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_LoginDashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}
