import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/ui/widgets/badge_info_dialog.dart';
import 'package:khatwa/ui/widgets/design/badges.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen celebration for one earned badge.
///
/// The backdrop is a plain dark dim plus a soft golden radial glow — the app
/// draws no `BackdropFilter` anywhere. The badge springs in slowly over ~1.4s
/// using transform and fade only, then comes to a complete stop. Reduced motion
/// shows it at rest immediately.
class BadgeCelebration extends StatefulWidget {
  /// Creates the celebration.
  const BadgeCelebration({
    super.key,
    required this.badge,
    required this.reason,
    required this.onDismiss,
  });

  /// The earned badge's artwork.
  final BadgeDef badge;

  /// One-line reason, e.g. «ثلاثون يوماً من الورد المتواصل».
  final String reason;

  /// Dismiss action («الحمد لله»).
  final VoidCallback onDismiss;

  /// Shows the celebration as a modal route.
  static Future<void> show(
    BuildContext context, {
    required BadgeDef badge,
    required String reason,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierLabel: '',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, _) => Material(
        type: MaterialType.transparency,
        child: BadgeCelebration(
          badge: badge,
          reason: reason,
          onDismiss: () => Navigator.of(dialogContext).maybePop(),
        ),
      ),
    );
  }

  @override
  State<BadgeCelebration> createState() => _BadgeCelebrationState();
}

class _BadgeCelebrationState extends State<BadgeCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  late final Animation<double> _spring;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _spring = CurvedAnimation(
      parent: _entrance,
      curve: const Cubic(0.22, 1, 0.36, 1),
    );
    _entrance.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xD904120E)),
        Center(
          child: Container(
            width: 380,
            height: 380,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0x55F3D07A), Color(0x00F3D07A)],
                stops: [0, 1],
              ),
            ),
          ),
        ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: FadeTransition(
                opacity: _spring,
                child: AnimatedBuilder(
                  animation: _entrance,
                  builder: (context, child) {
                    final t = _spring.value;
                    return Transform.translate(
                      key: const ValueKey('badge-celebration-motion'),
                      offset: Offset(0, 40 * (1 - t)),
                      child: Transform.scale(
                        scale: 0.6 + 0.4 * t,
                        child: child,
                      ),
                    );
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showBadgeInfoDialog(
                          context,
                          badge: widget.badge,
                          earned: EarnedBadgeData(
                            badgeId: widget.badge.id,
                            count: 1,
                          ),
                        ),
                        child: BadgeMedal(widget.badge, size: 164),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'شارة جديدة',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF3D07A),
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.badge.name,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.reason}\nتقبل الله منك وثبّتك',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 16,
                          height: 1.6,
                          color: Color(0xFFCFE6DA),
                        ),
                      ),
                      const SizedBox(height: 14),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: FilledButton(
                          onPressed: widget.onDismiss,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 44,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            backgroundColor: const Color(0xFF135F50),
                          ),
                          child: const Text(
                            'الحمد لله',
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
