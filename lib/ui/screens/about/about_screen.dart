import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/mushaf/application/tafsir_providers.dart';
import 'package:khatwa/features/mushaf/data/tafsir_source.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

// NOTE: url_launcher and font_awesome_flutter are declared in this
// package's pubspec.yaml; the real repo's pubspec needs them too when
// merging. Brand icons come only from font_awesome_flutter — they are
// never drawn by hand.

// Strings live in lib/l10n/app_ar.arb.

/// One feature tile on the About screen (HTML `.about-feat`).
class _AboutFeature {
  const _AboutFeature({
    required this.icon,
    required this.title,
    required this.detail,
    this.gold = false,
  });

  final IconData icon;
  final String title;
  final String detail;

  /// HTML marks the 2nd and 3rd tiles `.gold` (gold-soft tile).
  final bool gold;
}

List<_AboutFeature> _features(AppLocalizations l10n) => <_AboutFeature>[
  _AboutFeature(
    icon: LucideIcons.bookOpen,
    title: l10n.aboutFeatureDailyTitle,
    detail: l10n.aboutFeatureDailyDetail,
  ),
  _AboutFeature(
    icon: LucideIcons.usersRound,
    title: l10n.aboutFeatureFriendsTitle,
    detail: l10n.aboutFeatureFriendsDetail,
    gold: true,
  ),
  _AboutFeature(
    icon: LucideIcons.flame,
    title: l10n.aboutFeatureStreakTitle,
    detail: l10n.aboutFeatureStreakDetail,
    gold: true,
  ),
  _AboutFeature(
    icon: LucideIcons.trophy,
    title: l10n.aboutFeaturePointsTitle,
    detail: l10n.aboutFeaturePointsDetail,
  ),
];

/// About screen — faithful rebuild of the HTML prototype's
/// `#view-about`.
///
/// Emerald gradient hero (footprints mark, "خطوة", gold tagline,
/// description) with the partial-arc decoration drawn arc-only;
/// the story card (two paragraphs); a 2×2 features grid (gold tiles
/// on the 2nd and 3rd); then WhatsApp / Telegram rows ONLY, with the
/// contact note beneath them.
///
/// Deliberately absent, per the approved design: no share button
/// (it lives in Settings), no "معلومات التطبيق" section, no
/// developer name row, no bottom blessing phrase.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  Future<void> _openLink(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    // The bundled tafsir books, read from their own registry so their
    // publishers and editions are stated once, where they are built.
    final tafsirSources =
        ref.watch(tafsirManifestProvider).value?.sources ??
        const <TafsirSource>[];
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return KhatwaBackScope(
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
            children: <Widget>[
              _Subhead(
                title: l10n.aboutApp,
                onBack: () => Navigator.of(context).maybePop(),
              ),
              // Hero — HTML `.about-hero`: gradient, 76px mark,
              // 30px name, gold tagline, pale description.
              Container(
                margin: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    begin: Alignment(0.34, -1),
                    end: Alignment(-0.34, 1),
                    colors: <Color>[KhatwaColors.hero, Color(0xFF0A3A33)],
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(26),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.topCenter,
                    children: <Widget>[
                      // HTML `.about-hero::after`: 158px circle at
                      // top:-46px, inset-inline-end:-46px (LEFT in
                      // RTL), border 26px rgba(255,255,255,.06) —
                      // drawn as ARC ONLY, never a full clipped circle.
                      const HeroArc(
                        diameter: 158,
                        top: -46,
                        left: -46,
                        strokeWidth: 26,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                        child: Column(
                          children: <Widget>[
                            Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: const Color(0xFFE7C26E),
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(23),
                              ),
                              clipBehavior: Clip.antiAlias,
                              // The app's own icon, so the About card shows the
                              // same mark the launcher does.
                              child: Image.asset(
                                'assets/icon/app_icon.png',
                                width: 76,
                                height: 76,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              l10n.appName,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                height: 1.3,
                                color: Colors.white,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              l10n.appTagline,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFE7C26E),
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                            const SizedBox(height: 13),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 300),
                              child: Text(
                                l10n.aboutDesc,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  height: 2,
                                  color: Color(0xFFCFE6DA),
                                  fontFamily: AppTheme.fontFamily,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _SectionLabel(label: l10n.aboutStoryTitle),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: card,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.aboutStoryP1,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 2,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.aboutStoryP2,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 2,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              _SectionLabel(label: l10n.aboutFeaturesTitle),
              // HTML `.about-feats`: a 2-column grid whose rows size
              // to their content. A GridView with a fixed aspect
              // ratio overflows when the detail wraps to 3 lines, so
              // the tiles are laid out as two intrinsically-sized rows.
              Column(
                children: <Widget>[
                  for (int r = 0; r < 2; r++)
                    Padding(
                      padding: EdgeInsets.only(bottom: r == 0 ? 10 : 0),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Expanded(
                              child: _FeatureTile(
                                feature: _features(l10n)[r * 2],
                                isDark: isDark,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _FeatureTile(
                                feature: _features(l10n)[r * 2 + 1],
                                isDark: isDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              _SectionLabel(label: l10n.aboutContactTitle),
              Container(
                decoration: BoxDecoration(
                  color: card,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: <Widget>[
                    _ContactRow(
                      icon: FontAwesomeIcons.whatsapp,
                      tileColor: const Color(0xFF1DA851),
                      title: l10n.aboutWhatsapp,
                      sub: AppConstants.whatsappNumber,
                      onTap: () => _openLink(AppConstants.whatsappUrl),
                    ),
                    Divider(height: 1, color: line),
                    _ContactRow(
                      icon: FontAwesomeIcons.telegram,
                      tileColor: const Color(0xFF229ED9),
                      title: l10n.aboutTelegram,
                      sub: '@${AppConstants.telegramHandle}',
                      onTap: () => _openLink(AppConstants.telegramUrl),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                child: Text(
                  l10n.aboutContactNote,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.9,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              _SectionLabel(label: l10n.aboutSourcesTitle),
              Container(
                decoration: BoxDecoration(
                  color: card,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(18),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: <Widget>[
                    _SourceRow(
                      icon: Lu.bookOpen,
                      title: l10n.aboutSourceScriptTitle,
                      detail: l10n.aboutSourceScriptDetail,
                      isDark: isDark,
                    ),
                    Divider(height: 1, color: line),
                    _SourceRow(
                      icon: Lu.list,
                      title: l10n.aboutSourceLayoutTitle,
                      detail: l10n.aboutSourceLayoutDetail,
                      isDark: isDark,
                    ),
                    for (final source in tafsirSources) ...<Widget>[
                      Divider(height: 1, color: line),
                      _SourceRow(
                        icon: Lu.feather,
                        title: source.nameFor(arabic: arabic),
                        detail: l10n.tafsirEdition(
                          source.publisherFor(arabic: arabic),
                          source.editionFor(arabic: arabic),
                        ),
                        isDark: isDark,
                      ),
                    ],
                    Divider(height: 1, color: line),
                    _SourceRow(
                      icon: Lu.volume2,
                      title: l10n.aboutSourceRecitationTitle,
                      detail: l10n.aboutSourceRecitationDetail,
                      isDark: isDark,
                    ),
                    Divider(height: 1, color: line),
                    _SourceRow(
                      icon: Lu.image,
                      title: l10n.aboutSourceUddaIconsTitle,
                      detail: l10n.aboutSourceUddaIconsDetail,
                      isDark: isDark,
                    ),
                    Divider(height: 1, color: line),
                    _SourceRow(
                      icon: Lu.image,
                      title: l10n.aboutSourceHeroTitle,
                      detail: l10n.aboutSourceHeroDetail,
                      isDark: isDark,
                    ),
                    Divider(height: 1, color: line),
                    _SourceRow(
                      icon: Lu.type,
                      title: l10n.aboutSourceAdhkarFontsTitle,
                      detail: l10n.aboutSourceAdhkarFontsDetail,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One feature tile (HTML `.about-feat`): card, 38px icon tile,
/// title, detail. Gold tiles use the gold-soft tile (dark: gold-2
/// icon on gold-soft-dark).
class _FeatureTile extends StatelessWidget {
  const _FeatureTile({required this.feature, required this.isDark});

  final _AboutFeature feature;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final tileBg = feature.gold
        ? (isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft)
        : (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft);
    final tileFg = feature.gold
        ? (isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText)
        : (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tileBg,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(feature.icon, size: 19, color: tileFg),
          ),
          const SizedBox(height: 9),
          Text(
            feature.title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            feature.detail,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.75,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// Sub-screen header: back button + title only (HTML About has no
/// subtitle under its title).
class _Subhead extends StatelessWidget {
  const _Subhead({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: card,
              shape: CircleBorder(side: BorderSide(color: line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onBack,
                child: Icon(LucideIcons.chevronRight, size: 22, color: ink),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small muted section label — the HTML `.set-label`.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 7),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// One source-and-licence row (the mushaf's script, its layout). It reports,
/// it never opens: attribution is a statement, not a link.
class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.isDark,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final tileBg = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final tileFg = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tileBg,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 19, color: tileFg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.8,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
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

/// One contact row (HTML `.about-row`): circular brand tile,
/// title, and the contact value in emerald bold LTR
/// (HTML `.contact-sub`).
class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.tileColor,
    required this.title,
    required this.sub,
    required this.onTap,
  });

  final FaIconData icon;
  final Color tileColor;
  final String title;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tileColor,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: FaIcon(icon, size: 21, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      sub,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: pri,
                        fontFamily: AppTheme.fontFamily,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronLeft, size: 16, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
