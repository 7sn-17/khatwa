import 'dart:math' as math;

import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/features/updates/application/whats_new.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the "what's new" (ما الجديد) celebration after a patch starts running.
///
/// Presented with a soft scale-and-fade so it feels like a small reward rather
/// than a system alert. It matches the warm mushaf theme: deep green, gold
/// accents, generous rounding.
Future<void> showWhatsNewDialog(
  BuildContext context, {
  required WhatsNew announcement,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (context, animation, secondaryAnimation) =>
        _WhatsNewDialog(announcement: announcement),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeIn,
      );
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.9, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _WhatsNewDialog extends StatelessWidget {
  const _WhatsNewDialog({required this.announcement});

  final WhatsNew announcement;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final gold = scheme.tertiary;
    final lines = whatsNewLines(announcement.notes);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 32.h),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420.r),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(28.r),
            border: Border.all(color: gold.withValues(alpha: 0.5)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(27.r),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Header(
                  label: announcement.versionName ?? '${announcement.seq}',
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(24.w, 20.h, 24.w, 4.h),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final line in lines) _NoteLine(text: line),
                        if (lines.isEmpty) _NoteLine(text: l10n.updateNoNotes),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 20.h),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        minimumSize: Size(48, 50.h),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        l10n.whatsNewOk,
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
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

class _Header extends StatelessWidget {
  const _Header({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final gold = scheme.tertiary;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(24.w, 24.h, 24.w, 22.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            scheme.primary.withValues(alpha: 0.14),
            gold.withValues(alpha: 0.12),
          ],
        ),
        border: Border(bottom: BorderSide(color: gold.withValues(alpha: 0.35))),
      ),
      child: Column(
        children: [
          _SparkleBadge(color: gold, ring: scheme.primary),
          SizedBox(height: 14.h),
          Text(
            l10n.whatsNewTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22.sp,
              fontWeight: FontWeight.w700,
              color: scheme.primary,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            l10n.whatsNewIntro,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.sp,
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          SizedBox(height: 10.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 3.h),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999.r),
              border: Border.all(color: gold.withValues(alpha: 0.4)),
            ),
            child: Text(
              l10n.whatsNewPatchLabel(label),
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: FontWeight.w600,
                color: gold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A gold badge holding a soft four-point sparkle, drawn so it needs no asset.
class _SparkleBadge extends StatelessWidget {
  const _SparkleBadge({required this.color, required this.ring});

  final Color color;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 66.r,
      height: 66.r,
      child: Stack(
        alignment: Alignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.16),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: SizedBox(width: 66.r, height: 66.r),
          ),
          CustomPaint(
            size: Size.square(34.r),
            painter: _SparklePainter(color: ring),
          ),
        ],
      ),
    );
  }
}

class _SparklePainter extends CustomPainter {
  const _SparklePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final longRadius = size.shortestSide / 2;
    final shortRadius = longRadius * 0.28;

    // A four-point sparkle: two crossed diamonds with concave sides.
    final path = Path()
      ..moveTo(center.dx, center.dy - longRadius)
      ..cubicTo(
        center.dx + shortRadius,
        center.dy - shortRadius,
        center.dx + shortRadius,
        center.dy - shortRadius,
        center.dx + longRadius,
        center.dy,
      )
      ..cubicTo(
        center.dx + shortRadius,
        center.dy + shortRadius,
        center.dx + shortRadius,
        center.dy + shortRadius,
        center.dx,
        center.dy + longRadius,
      )
      ..cubicTo(
        center.dx - shortRadius,
        center.dy + shortRadius,
        center.dx - shortRadius,
        center.dy + shortRadius,
        center.dx - longRadius,
        center.dy,
      )
      ..cubicTo(
        center.dx - shortRadius,
        center.dy - shortRadius,
        center.dx - shortRadius,
        center.dy - shortRadius,
        center.dx,
        center.dy - longRadius,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SparklePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 6.h, left: 2.w, right: 10.w),
            child: Transform.rotate(
              angle: math.pi / 4,
              child: Container(
                width: 7.r,
                height: 7.r,
                decoration: BoxDecoration(
                  color: scheme.tertiary,
                  borderRadius: BorderRadius.circular(1.5.r),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5.sp,
                height: 1.5,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
