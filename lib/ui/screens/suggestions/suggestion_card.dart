import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/suggestions/suggestion_copy.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/verified_owner_badge.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One suggestion on the board.
///
/// What it draws is fixed by the approved design: a rank circle and a category
/// (plus «الأكثر طلباً» for first place) at the top, the title and the body,
/// and the like button alone at the bottom between two hairlines. There is
/// **no** author row, no avatar, no «مجهول», no «اقتراحك» and no date of any
/// kind — the model has none to show.
class SuggestionCard extends StatelessWidget {
  /// Builds one card.
  const SuggestionCard({
    required this.suggestion,
    required this.onLike,
    this.rank,
    this.adminControls,
    this.showAuthor = false,
    super.key,
  });

  /// The suggestion to draw.
  final Suggestion suggestion;

  /// Adds or removes the caller's like.
  final VoidCallback onLike;

  /// The 1-based position in like order, or null when the position is not
  /// shown (newest order, and the implemented section).
  final int? rank;

  /// The admin's tools, built only for the app admin and only while admin mode
  /// is on. A regular member never receives this widget at all.
  final Widget? adminControls;

  /// Draw the author's row. True only for the app admin with admin mode on —
  /// the board's read carries the author for an admin either way, but a
  /// suggestion stays anonymous everywhere the mode is off.
  final bool showAuthor;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = t.isDark;
    final inProgress = suggestion.status == SuggestionStatus.inProgress;
    final done = suggestion.status == SuggestionStatus.done;
    final rank = this.rank;
    final first = rank == 1;

    final border = inProgress ? t.gold2 : t.line;

    // «قيد التنفيذ»: a soft gold wash that melts into the card at just under
    // half its height (46%). In dark mode the gold is quieter (16%).
    final wash = Color.alphaBlend(
      KhatwaColors.gold.withValues(alpha: isDark ? 0.16 : 0.10),
      t.card,
    );

    const double radius = 20;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
        // The fill rides the **same** decoration as the outline. It used to
        // live in a child `DecoratedBox`, so two anti-aliased rounded edges
        // met at the corners and left a visible gap between the hairline and
        // the card — the "lines not joined" the owner reported. The child is
        // clipped to the inner radius instead, one pixel inside the outline.
        gradient: inProgress
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[wash, t.card],
                stops: const <double>[0, 0.46],
              )
            : null,
        color: inProgress ? null : t.card,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      if (rank != null) ...<Widget>[
                        _RankCircle(rank: rank, first: first),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Row(
                          children: <Widget>[
                            Flexible(
                              child: _CategoryBadge(
                                label: suggestionCategoryLabel(
                                  l10n,
                                  suggestion.category,
                                ),
                              ),
                            ),
                            if (first) ...<Widget>[
                              const SizedBox(width: 6),
                              Flexible(
                                child: _MostRequestedBadge(
                                  label: l10n.suggestionsMostRequested,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (inProgress)
                        _InProgressBadge(
                          label: l10n.suggestionsStatusInProgress,
                        )
                      else if (done)
                        _DoneBadge(label: l10n.suggestionsStatusDone),
                    ],
                  ),
                  const SizedBox(height: 13),
                  Text(
                    suggestion.title,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      height: 1.65,
                      color: t.ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  if (suggestion.body.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      suggestion.body,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.95,
                        color: t.muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                  if (showAuthor && suggestion.author != null) ...<Widget>[
                    const SizedBox(height: 10),
                    // Who wrote it: the app admin alone reads this shape, and
                    // only while admin mode is on. Everyone else's card has no
                    // sender at all, by design.
                    _AuthorRow(author: suggestion.author!, l10n: l10n, t: t),
                  ],
                  // The admin's reply belongs to the card for **everyone**: it
                  // is the only way the board talks back.
                  if (suggestion.adminReply != null) ...<Widget>[
                    const SizedBox(height: 12),
                    _AdminReply(
                      reply: suggestion.adminReply!,
                      l10n: l10n,
                      t: t,
                    ),
                  ],
                  const SizedBox(height: 13),
                  // The like is alone, centred, between two hairlines.
                  Row(
                    children: <Widget>[
                      Expanded(child: Container(height: 1, color: t.line)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: _LikeButton(
                          suggestion: suggestion,
                          onTap: onLike,
                        ),
                      ),
                      Expanded(child: Container(height: 1, color: t.line)),
                    ],
                  ),
                  if (adminControls != null) ...<Widget>[
                    const SizedBox(height: 12),
                    adminControls!,
                  ],
                ],
              ),
            ),
            // The calm bar rides the card's top edge, clipped by its radius.
            if (inProgress)
              const Positioned(top: 0, left: 0, right: 0, child: _MotionBar()),
          ],
        ),
      ),
    );
  }
}

/// The numbered position of a suggestion in like order.
class _RankCircle extends StatelessWidget {
  const _RankCircle({required this.rank, required this.first});

  final int rank;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    // First place is gold; the rest are calm in the theme's own soft tone.
    final background = first ? KhatwaColors.gold : t.soft;
    final ink = first
        ? Colors.white
        : (t.isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald);
    return Semantics(
      label: l10n.suggestionsRank(rank),
      excludeSemantics: true,
      child: Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: background, shape: BoxShape.circle),
        child: Text(
          '$rank',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: ink,
            fontFamily: AppTheme.fontFamily,
            fontFeatures: const <ui.FontFeature>[
              ui.FontFeature.tabularFigures(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The kind of suggestion: small, soft green, emerald text.
class _CategoryBadge extends StatelessWidget {
  const _CategoryBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: t.pri,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// «الأكثر طلباً» — first place only, in like order only.
class _MostRequestedBadge extends StatelessWidget {
  const _MostRequestedBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(7, 4, 9, 4),
      decoration: BoxDecoration(
        color: t.goldSoft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(LucideIcons.crown, size: 12, color: t.goldText),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: t.goldText,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «قيد التنفيذ» — gold, with the tool icon.
class _InProgressBadge extends StatelessWidget {
  const _InProgressBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 9, 4),
    decoration: BoxDecoration(
      color: KhatwaColors.gold,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(LucideIcons.wrench, size: 14, color: Color(0xFF1B1405)),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1B1405),
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    ),
  );
}

/// «تم تنفيذها» — soft green, with the check.
class _DoneBadge extends StatelessWidget {
  const _DoneBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 9, 4),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(LucideIcons.check, size: 14, color: t.pri),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: t.pri,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

/// The like: one pill, alone and centred, with the server's own count.
///
/// A like pulses the heart once (0.6 → 1.35 → 1 over 400 ms); an unlike just
/// returns to the outline, calmly. The system's reduce-motion setting skips the
/// pulse, and the button never moves its own size.
class _LikeButton extends StatefulWidget {
  const _LikeButton({required this.suggestion, required this.onTap});

  final Suggestion suggestion;
  final VoidCallback onTap;

  @override
  State<_LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<_LikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  late final Animation<double> _scale = TweenSequence<double>(
    <TweenSequenceItem<double>>[
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 1, end: 0.6),
        weight: 18,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 0.6, end: 1.35),
        weight: 42,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 1.35, end: 1),
        weight: 40,
      ),
    ],
  ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeOut));

  @override
  void didUpdateWidget(_LikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only a like celebrates; taking one back is quiet.
    final becameLiked =
        widget.suggestion.likedByMe && !oldWidget.suggestion.likedByMe;
    if (becameLiked && !MediaQuery.disableAnimationsOf(context)) {
      _pulse.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final liked = widget.suggestion.likedByMe;
    final background = liked
        ? (t.isDark ? const Color(0xFF331A16) : const Color(0xFFFDECEA))
        : t.bg;
    final ink = liked ? KhatwaColors.danger : t.muted;
    final border = liked ? KhatwaColors.danger.withValues(alpha: 0.45) : t.line;
    return Semantics(
      button: true,
      toggled: liked,
      label: liked ? l10n.suggestionsUnlikeAction : l10n.suggestionsLikeAction,
      value: l10n.suggestionsLikesCount(widget.suggestion.likesCount),
      child: KhatwaPressScale(
        pressedScale: 0.93,
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: border, width: 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ScaleTransition(
                  scale: _scale,
                  // A genuinely filled heart is what the design asks for; the
                  // icon families in the app ship outlines only, so the pair is
                  // Material's — the same filled-heart case the onboarding
                  // slides already keep.
                  child: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 19,
                    color: ink,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  '${widget.suggestion.likesCount}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                    fontFeatures: const <ui.FontFeature>[
                      ui.FontFeature.tabularFigures(),
                    ],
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

/// The slow gold bar of «قيد التنفيذ»: 6.5 s, calm, fading in and out.
class _MotionBar extends StatefulWidget {
  const _MotionBar();

  @override
  State<_MotionBar> createState() => _MotionBarState();
}

class _MotionBarState extends State<_MotionBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6500),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Reduce motion: the bar is there, still, instead of gliding.
    if (!MediaQuery.disableAnimationsOf(context)) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final gold = t.isDark ? t.gold2 : t.gold;
    final animated = _controller.isAnimating;
    return SizedBox(
      height: 3,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final raw = _controller.value;
          final travel = const Cubic(0.45, 0, 0.55, 1).transform(raw);
          // Fades in over the first half and out at the far edge.
          final wave = math.sin(raw * math.pi) * 1.6;
          final opacity = !animated
              ? 1.0
              : wave < 0
              ? 0.0
              : wave > 1
              ? 1.0
              : wave;
          return LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth * 0.32;
              final left = (constraints.maxWidth - width) * travel;
              return Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: ColoredBox(color: gold.withValues(alpha: 0.15)),
                  ),
                  Positioned(
                    left: left,
                    width: width,
                    top: 0,
                    bottom: 0,
                    child: Opacity(
                      opacity: opacity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: const LinearGradient(
                            colors: <Color>[
                              Color(0xFFE7C26E),
                              Color(0xFFC08A2E),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// Who wrote this suggestion — for the app admin's eyes, and only while admin
/// mode is on.
///
/// The public board has no sender by design, so this row exists solely because
/// `admin_list_suggestions` returned one. It shows the member's own photo and
/// name (with their account address, which the admin may need to answer a
/// support question), and it is the door into their profile.
class _AuthorRow extends StatelessWidget {
  const _AuthorRow({required this.author, required this.l10n, required this.t});

  final SuggestionAuthor author;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: t.soft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: <Widget>[
        _AuthorAvatar(author: author, t: t),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.suggestionsAuthorLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      author.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                  VerifiedOwnerBadge(userId: author.id, size: 15),
                ],
              ),
            ],
          ),
        ),
        if (author.email != null && author.email!.isNotEmpty)
          Flexible(
            child: Text(
              author.email!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 11,
                color: t.muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
      ],
    ),
  );
}

/// The author's photo, through the app's one avatar widget (a circle, cached).
class _AuthorAvatar extends StatelessWidget {
  const _AuthorAvatar({required this.author, required this.t});

  final SuggestionAuthor author;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) => KhatwaAvatar(
    name: author.displayName,
    backgroundColor: t.soft,
    foregroundColor: t.pri,
    imageUrl: author.avatarUrl,
    size: 34,
  );
}

/// The administrator's reply, drawn on **every** member's card.
///
/// It is the board's own voice, so it does not look like the suggestion: an
/// emerald-tinted ground, the reply mark, and the words in a slightly larger
/// line so it reads as an answer rather than as more of the request.
class _AdminReply extends StatelessWidget {
  const _AdminReply({required this.reply, required this.l10n, required this.t});

  /// The administrator's words, exactly as the server stores them.
  final String reply;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: t.soft,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: t.pri.withValues(alpha: 0.35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Who is speaking. A reply from nobody reads as another member's
        // comment (owner, 2026-12-16), so the board's own voice is named and
        // ticked.
        Row(
          children: <Widget>[
            Icon(LucideIcons.badgeCheck, size: 15, color: t.pri),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                l10n.appDeveloperLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: t.pri,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(LucideIcons.messageCircle, size: 16, color: t.pri),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                reply,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.85,
                  color: t.ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
