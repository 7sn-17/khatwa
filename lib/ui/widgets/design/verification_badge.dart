import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/logic/providers/verification_badge_provider.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The owner-approved SVG artwork for a verification tier.
///
/// Gray and blue are the supplied files verbatim; gold is the same outer
/// check-cut-out silhouette flattened to one opaque gold (`#D9A514`) like the
/// other two flat marks. The check stays transparent in light and dark.
String verificationBadgeAsset(VerificationBadgeTier tier) => switch (tier) {
  VerificationBadgeTier.gold =>
    'assets/verification_badges/Twitter_Verified_Badge_Gold.svg',
  VerificationBadgeTier.gray =>
    'assets/verification_badges/Twitter_Verified_Badge_Gray.svg',
  VerificationBadgeTier.blue =>
    'assets/verification_badges/Twitter_Verified_Badge.svg',
};

/// The verification badges beside a member's name everywhere.
///
/// The tiers come from the server (`verified_badges()`); a member can carry
/// more than one (for example gold plus automatic blue). This widget is
/// fail-soft: no provider scope or a failed read simply hides the badges.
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
    final tiers = ref.watch(verificationBadgesProvider).value?[userId];
    if (tiers == null || tiers.isEmpty) return const SizedBox.shrink();
    if (tiers.length == 1) {
      return VerificationBadgeButton(tier: tiers.first, size: size);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final tier in tiers)
          VerificationBadgeButton(tier: tier, size: size),
      ],
    );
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

/// The display name for [tier]: the admin-edited server copy when present,
/// otherwise the built-in localized fallback.
String verificationBadgeTitle(
  AppLocalizations l10n,
  VerificationBadgeTier tier, [
  VerificationBadgeConfig? config,
]) {
  final custom = config?.nameFor(tier).trim() ?? '';
  return custom.isEmpty ? _title(l10n, tier) : custom;
}

/// The explanation for [tier]: the admin-edited server copy when present,
/// otherwise the built-in localized fallback.
String verificationBadgeDetail(
  AppLocalizations l10n,
  VerificationBadgeTier tier, [
  VerificationBadgeConfig? config,
]) {
  if (config == null) return _detail(l10n, tier);
  return config.descriptionFor(tier).trim();
}

/// Opens the short explanation sheet for a verification badge from the
/// bottom: no bottom button, just a close (X) in the top corner and the badge
/// meaning. Same content as before; only the surface is a sheet.
Future<void> showVerificationBadgeNote(
  BuildContext context,
  VerificationBadgeTier tier,
) => showKhatwaSheet<void>(
  context,
  builder: (_) => _VerificationBadgeNote(tier: tier),
);

class _VerificationBadgeNote extends StatefulWidget {
  const _VerificationBadgeNote({required this.tier});

  final VerificationBadgeTier tier;

  @override
  State<_VerificationBadgeNote> createState() => _VerificationBadgeNoteState();
}

class _VerificationBadgeNoteState extends State<_VerificationBadgeNote> {
  VerificationBadgeConfig? _config;
  bool _requested = false;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_requested) return;
    _requested = true;
    unawaited(_load());
  }

  /// Reads the live server copy when the sheet opens, so an app-admin edit is
  /// reflected automatically for every member without an app update. Without a
  /// provider scope (plain widget test) the localized fallback stays.
  Future<void> _load() async {
    ProviderContainer? container;
    try {
      container = ProviderScope.containerOf(context, listen: false);
    } on Object {
      container = null;
    }
    if (container == null) return;
    final current = container.read(verificationBadgeConfigProvider);
    if (!current.isLoading) {
      _config = current.value;
      return;
    }
    _loading = true;
    try {
      final config = await container.read(
        verificationBadgeConfigProvider.future,
      );
      if (!mounted) return;
      setState(() {
        _config = config;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _config = null;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final title = verificationBadgeTitle(l10n, widget.tier, _config);
    final detail = verificationBadgeDetail(l10n, widget.tier, _config);
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Center(child: VerificationBadgeGlyph(tier: widget.tier, size: 88)),
            const SizedBox(height: 20),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: t.pri),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: <Widget>[
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: VerificationBadgeGlyph(tier: widget.tier, size: 88),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                    height: 1.35,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (detail.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: KhatwaText.body(t.muted),
                ),
              ],
            ],
          ),
          PositionedDirectional(
            top: 0,
            end: 0,
            child: SizedBox(
              width: 32,
              height: 32,
              child: Material(
                color: t.soft,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Semantics(
                    button: true,
                    label: l10n.close,
                    child: Icon(LucideIcons.x, size: 16, color: t.muted),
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
