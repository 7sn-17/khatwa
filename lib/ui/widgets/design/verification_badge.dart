import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/verification_badge_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The exact owner-approved SVG artwork for a verification tier.
///
/// The files live under `assets/verification_badges/` verbatim; the gold file
/// has only the `#D18800` shadow path under the check removed so the check is
/// a clean cut-out showing the background through it in light and dark.
String verificationBadgeAsset(VerificationBadgeTier tier) => switch (tier) {
  VerificationBadgeTier.gold =>
    'assets/verification_badges/Twitter_Verified_Badge_Gold.svg',
  VerificationBadgeTier.gray =>
    'assets/verification_badges/Twitter_Verified_Badge_Gray.svg',
  VerificationBadgeTier.blue =>
    'assets/verification_badges/Twitter_Verified_Badge.svg',
};

/// The verification badge beside a member's name everywhere.
///
/// The tier comes from the server (`verified_badges()`); this widget is
/// fail-soft: no provider scope or a failed read simply hides the badge.
class VerificationBadge extends StatelessWidget {
  /// Creates a badge for [userId].
  const VerificationBadge({
    required this.userId,
    this.size = 22,
    this.tier,
    super.key,
  });

  /// The member whose name this badge follows; null renders nothing.
  final String? userId;

  /// Visual square size of the badge glyph.
  final double size;

  /// An explicit server tier, when the row already carries it (admin lists).
  /// Otherwise the shared server map is read by [userId].
  final VerificationBadgeTier? tier;

  @override
  Widget build(BuildContext context) {
    final explicit = tier;
    if (explicit != null) {
      return VerificationBadgeButton(tier: explicit, size: size);
    }
    final id = userId;
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    try {
      ProviderScope.containerOf(context, listen: false);
    } on Object {
      return const SizedBox.shrink();
    }
    return _LiveVerificationBadge(userId: id, size: size);
  }
}

class _LiveVerificationBadge extends ConsumerWidget {
  const _LiveVerificationBadge({required this.userId, required this.size});

  final String userId;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = ref.watch(verificationBadgesProvider).value?[userId];
    if (tier == null) return const SizedBox.shrink();
    return VerificationBadgeButton(tier: tier, size: size);
  }
}

/// A tappable badge glyph for a known [tier].
class VerificationBadgeButton extends StatelessWidget {
  /// Creates a button for [tier].
  const VerificationBadgeButton({
    required this.tier,
    this.size = 22,
    super.key,
  });

  /// The verification tier.
  final VerificationBadgeTier tier;

  /// Visual square size of the glyph.
  final double size;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      label: _label(l10n, tier),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showVerificationBadgeNote(context, tier),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 1.h),
          child: VerificationBadgeGlyph(tier: tier, size: size),
        ),
      ),
    );
  }
}

/// The visual SVG glyph alone, with no tap handler.
class VerificationBadgeGlyph extends StatelessWidget {
  /// Creates the glyph for [tier].
  const VerificationBadgeGlyph({required this.tier, this.size = 22, super.key});

  /// The verification tier.
  final VerificationBadgeTier tier;

  /// Visual square size of the glyph.
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: SvgPicture.asset(
        verificationBadgeAsset(tier),
        width: size,
        height: size,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      ),
    );
  }
}

String _label(AppLocalizations l10n, VerificationBadgeTier tier) =>
    switch (tier) {
      VerificationBadgeTier.gold => l10n.verifiedOwnerBadgeLabel,
      VerificationBadgeTier.gray => l10n.verifiedGrayBadgeLabel,
      VerificationBadgeTier.blue => l10n.verifiedBlueBadgeLabel,
    };

String _title(AppLocalizations l10n, VerificationBadgeTier tier) =>
    switch (tier) {
      VerificationBadgeTier.gold => l10n.verifiedOwnerTitle,
      VerificationBadgeTier.gray => l10n.verifiedGrayTitle,
      VerificationBadgeTier.blue => l10n.verifiedBlueTitle,
    };

String _detail(AppLocalizations l10n, VerificationBadgeTier tier) =>
    switch (tier) {
      VerificationBadgeTier.gold => l10n.verifiedGoldDetail,
      VerificationBadgeTier.gray => l10n.verifiedGrayDetail,
      VerificationBadgeTier.blue => l10n.verifiedBlueDetail,
    };

/// Opens the short bottom note explaining what a verification badge means.
Future<void> showVerificationBadgeNote(
  BuildContext context,
  VerificationBadgeTier tier,
) => showKhatwaModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _VerificationBadgeNote(tier: tier),
);

class _VerificationBadgeNote extends StatelessWidget {
  const _VerificationBadgeNote({required this.tier});

  final VerificationBadgeTier tier;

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
                  Center(child: VerificationBadgeGlyph(tier: tier, size: 74)),
                  const SizedBox(height: 12),
                  Text(
                    _title(l10n, tier),
                    textAlign: TextAlign.center,
                    style: KhatwaText.dialogTitle(t.ink),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _detail(l10n, tier),
                    textAlign: TextAlign.center,
                    style: KhatwaText.body(t.muted),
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
