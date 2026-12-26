import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/verified_owner_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The silver seal shown beside the app owner's name everywhere.
///
/// The member id comes from the server (`verified_owner()`); this widget is
/// silent for everyone else. Tapping opens the short owner note at the bottom.
class VerifiedOwnerBadge extends StatelessWidget {
  /// Creates a badge for [userId].
  const VerifiedOwnerBadge({required this.userId, this.size = 20, super.key});

  /// The member whose name this badge follows; null renders nothing.
  final String? userId;

  /// Visual size of the silver check mark (slightly larger than the old
  /// circular seal, with no enclosing circle).
  final double size;

  @override
  Widget build(BuildContext context) {
    final id = userId;
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    // A standalone widget test can render a row without a ProviderScope; the
    // badge then simply stays absent instead of breaking the row.
    try {
      ProviderScope.containerOf(context, listen: false);
    } on Object {
      return const SizedBox.shrink();
    }
    return _LiveVerifiedOwnerBadge(userId: id, size: size);
  }
}

class _LiveVerifiedOwnerBadge extends ConsumerWidget {
  const _LiveVerifiedOwnerBadge({required this.userId, required this.size});

  final String userId;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerId = ref.watch(verifiedOwnerIdProvider).value;
    if (ownerId == null || ownerId != userId) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      label: l10n.verifiedOwnerBadgeLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showVerifiedOwnerNote(context),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 1.h),
          child: SilverSeal(size: size),
        ),
      ),
    );
  }
}

/// The silver verification mark itself: a bevelled, metallic check drawn
/// directly with no circle, ribbon or logo inside.
class SilverSeal extends StatelessWidget {
  /// Creates a silver check mark of [size].
  const SilverSeal({this.size = 20, super.key});

  /// Visual height of the mark; the width follows the check's own shape.
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = size * 1.15;
    return SizedBox(
      width: s,
      height: s * 0.86,
      child: const CustomPaint(painter: _SilverCheckPainter()),
    );
  }
}

class _SilverCheckPainter extends CustomPainter {
  const _SilverCheckPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.12, h * 0.53)
      ..lineTo(w * 0.39, h * 0.80)
      ..quadraticBezierTo(w * 0.44, h * 0.86, w * 0.49, h * 0.78)
      ..lineTo(w * 0.89, h * 0.15);

    final shadow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0x40000000);
    canvas
      ..save()
      ..translate(0, h * 0.055)
      ..drawPath(path, shadow)
      ..restore();

    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.30
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF7B8795);
    canvas.drawPath(path, outline);

    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.23
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFFFFFFFF),
          Color(0xFFEFF3F7),
          Color(0xFFC4CED9),
          Color(0xFF8C99A8),
        ],
        stops: <double>[0, 0.32, 0.70, 1],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(path, fill);

    final shine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.065
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xB3FFFFFF);
    canvas
      ..save()
      ..translate(-w * 0.012, -h * 0.04)
      ..drawPath(path, shine)
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _SilverCheckPainter oldDelegate) => false;
}

/// Opens the Twitter-style bottom note explaining the owner badge.
Future<void> showVerifiedOwnerNote(BuildContext context) =>
    showKhatwaModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _VerifiedOwnerNote(),
    );

class _VerifiedOwnerNote extends StatelessWidget {
  const _VerifiedOwnerNote();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: t.line),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: t.muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Center(child: SilverSeal(size: 66)),
                  const SizedBox(height: 12),
                  Text(
                    l10n.verifiedOwnerTitle,
                    textAlign: TextAlign.center,
                    style: KhatwaText.dialogTitle(t.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.verifiedOwnerSubtitle,
                    textAlign: TextAlign.center,
                    style: KhatwaText.rowTitle(t.pri),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.verifiedOwnerNote,
                    textAlign: TextAlign.center,
                    style: KhatwaText.rowSub(t.muted),
                  ),
                  const SizedBox(height: 18),
                  KhatwaButton(
                    label: l10n.close,
                    expand: true,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
