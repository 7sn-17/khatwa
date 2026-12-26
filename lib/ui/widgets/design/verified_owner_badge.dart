import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/verified_owner_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The silver seal shown beside the app owner's name everywhere.
///
/// The member id comes from the server (`verified_owner()`); this widget is
/// silent for everyone else. Tapping opens the short owner note at the bottom.
class VerifiedOwnerBadge extends StatelessWidget {
  /// Creates a badge for [userId].
  const VerifiedOwnerBadge({required this.userId, this.size = 17, super.key});

  /// The member whose name this badge follows; null renders nothing.
  final String? userId;

  /// Visual diameter of the silver seal.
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
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 2.h),
          child: SilverSeal(size: size),
        ),
      ),
    );
  }
}

/// The silver verification seal itself.
class SilverSeal extends StatelessWidget {
  /// Creates a seal of [size].
  const SilverSeal({this.size = 17, super.key});

  /// Visual diameter.
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFFF9FBFD),
          Color(0xFFD8DEE6),
          Color(0xFF98A5B4),
        ],
        stops: <double>[0, 0.52, 1],
      ),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.9),
        width: 0.7,
      ),
      boxShadow: const <BoxShadow>[
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 2.5,
          offset: Offset(0, 1),
        ),
      ],
    ),
    child: Center(
      child: Icon(
        Lu.badgeCheck,
        size: size * 0.66,
        color: const Color(0xFF3E4D5A),
      ),
    ),
  );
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
                  const Center(child: SilverSeal(size: 50)),
                  const SizedBox(height: 12),
                  Text(
                    l10n.verifiedOwnerTitle,
                    textAlign: TextAlign.center,
                    style: KhatwaText.dialogTitle(t.ink),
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
