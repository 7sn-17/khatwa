import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/data/models/suggestion_stats.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/suggestions_provider.dart';
import 'package:khatwa/ui/screens/suggestions/admin_mode_panel.dart';
import 'package:khatwa/ui/screens/suggestions/admin_suggestion_controls.dart';
import 'package:khatwa/ui/screens/suggestions/done_suggestions_section.dart';
import 'package:khatwa/ui/screens/suggestions/reply_sheet.dart';
import 'package:khatwa/ui/screens/suggestions/send_suggestion_sheet.dart';
import 'package:khatwa/ui/screens/suggestions/suggestion_card.dart';
import 'package:khatwa/ui/screens/suggestions/suggestion_copy.dart';
import 'package:khatwa/ui/screens/suggestions/suggestions_hero.dart';
import 'package:khatwa/ui/widgets/design/khatwa_celebration.dart';
import 'package:khatwa/ui/widgets/design/khatwa_megaphone.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// «رأيك مسموع» — the public suggestions board.
///
/// One screen, three layers of truth: the top card's numbers and both lists
/// come from the server (never from a page of cards), a like is optimistic and
/// re-sorts half a second later, and every admin tool is **built only** for an
/// app admin with admin mode on — a regular member's tree has no trace of it.
///
/// Nothing on a card names a sender or a time: the feature has no author, and
/// the model has no field for one.
class SuggestionsScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const SuggestionsScreen({super.key, this.focusId});

  /// The suggestion to bring forward when the board was opened from a notice
  /// about it, so a tap lands on the idea it was about.
  final String? focusId;

  @override
  ConsumerState<SuggestionsScreen> createState() => _SuggestionsScreenState();
}

class _SuggestionsScreenState extends ConsumerState<SuggestionsScreen>
    with TickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _freshCardKey = GlobalKey();

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  )..forward();
  late final AnimationController _fab = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  )..forward();

  Timer? _resortTimer;
  String? _freshId;
  bool _adminMode = false;
  bool _doneOpen = false;
  SuggestionsAdminFilter _filter = SuggestionsAdminFilter.all;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // A notice about a suggestion opens the board on that one: the same
    // highlight a just-posted idea gets, so the member sees which idea the
    // answer belongs to without hunting for it.
    _freshId = widget.focusId;
    // Opening the board is what answers the megaphone's badge: the list is in
    // front of the member now, so the count is settled and re-read (in a
    // post-frame callback, because initState is not the place to write state
    // another provider is watching).
    WidgetsBinding.instance.addPostFrameCallback((_) => _markSeen());
  }

  /// Tells the server the member has looked, then re-reads the badge.
  ///
  /// Fail-soft on purpose: a board that opened is a board that opened, and the
  /// badge is a hint — a failed mark must not say anything to the member, who
  /// is looking straight at the suggestions.
  Future<void> _markSeen() async {
    try {
      await ref.read(suggestionsRepositoryProvider).markSeen();
    } on Object {
      return;
    }
    ref.invalidate(suggestionsUnseenProvider);
  }

  @override
  void dispose() {
    _resortTimer?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _enter.dispose();
    _fab.dispose();
    super.dispose();
  }

  /// The active list pages itself in when the member nears its end (30 a
  /// batch), so the board stays small and cheap on the free plan.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels < position.maxScrollExtent - 320) {
      return;
    }
    final state = ref.read(suggestionsBoardProvider).value;
    if (state == null || !state.hasMoreActive || state.loadingMoreActive) {
      return;
    }
    unawaited(_loadMoreActive());
  }

  Future<void> _loadMoreActive() async {
    try {
      await ref.read(suggestionsBoardProvider.notifier).loadMoreActive();
    } on Object {
      // The footer stays as it was; the list is not lost over a failed page.
    }
  }

  Future<void> _loadMoreDone() async {
    try {
      await ref.read(suggestionsBoardProvider.notifier).loadMoreDone();
    } on Object {
      // Same: the implemented section keeps what it already shows.
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(suggestionStatsProvider);
    try {
      await Future.wait<Object?>(<Future<Object?>>[
        ref.read(suggestionsBoardProvider.notifier).refresh(),
        ref.read(suggestionStatsProvider.future),
      ]);
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: AppLocalizations.of(context).refreshFailed,
        type: ToastType.error,
      );
    }
  }

  Future<void> _like(Suggestion suggestion) async {
    final notifier = ref.read(suggestionsBoardProvider.notifier);
    try {
      await notifier.like(suggestion);
      // The design asks for a beat before the cards re-order, so the tap is
      // seen where it landed and nothing jumps out from under the finger.
      _resortTimer?.cancel();
      _resortTimer = Timer(
        const Duration(milliseconds: 520),
        notifier.resortLikes,
      );
    } on Object catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      KhatwaToast.show(
        context,
        title: suggestionErrorText(l10n, error),
        type: ToastType.error,
        icon: LucideIcons.heart,
      );
    }
  }

  /// Moves a card to [status] and announces it with an undo.
  ///
  /// [announce] is false for an undo, which must not offer to undo itself.
  Future<void> _applyStatus(
    String id,
    SuggestionStatus status, {
    bool announce = true,
  }) async {
    final current = ref.read(suggestionsBoardProvider).value;
    if (current == null) return;
    Suggestion? target;
    for (final list in <List<Suggestion>>[current.active, current.done]) {
      for (final item in list) {
        if (item.id == id) target = item;
      }
    }
    if (target == null || target.status == status) return;
    final previous = target.status;
    try {
      await ref
          .read(suggestionsBoardProvider.notifier)
          .setStatus(target, status);
      if (!announce || !mounted) return;
      final l10n = AppLocalizations.of(context);
      KhatwaToast.show(
        context,
        title: switch (status) {
          SuggestionStatus.inProgress => l10n.suggestionsToastInProgress(
            target.title,
          ),
          SuggestionStatus.done => l10n.suggestionsToastDone(target.title),
          SuggestionStatus.open => l10n.suggestionsToastReturned(target.title),
        },
        icon: LucideIcons.shield,
        actionLabel: l10n.undo,
        onAction: () => unawaited(_applyStatus(id, previous, announce: false)),
      );
    } on Object catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      KhatwaToast.show(
        context,
        title: suggestionErrorText(l10n, error),
        type: ToastType.error,
        icon: LucideIcons.shield,
      );
    }
  }

  /// Answers a suggestion, in the app admin's own words.
  ///
  /// The reply is public: it lands on every member's card, so it is written
  /// through one sheet that keeps the text when the server refuses.
  Future<void> _reply(Suggestion suggestion) async {
    final l10n = AppLocalizations.of(context);
    final text = await showSuggestionReplySheet(
      context,
      title: suggestion.title,
      previous: suggestion.adminReply,
    );
    if (text == null || !mounted) return;
    try {
      await ref.read(suggestionsBoardProvider.notifier).reply(suggestion, text);
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.suggestionsReplySaved,
        type: ToastType.success,
      );
    } on Object catch (error) {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: suggestionErrorText(l10n, error),
        type: ToastType.error,
        icon: LucideIcons.shield,
      );
    }
  }

  Future<void> _delete(Suggestion suggestion) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaConfirm(
      context,
      icon: LucideIcons.trash2,
      title: l10n.suggestionsDeleteTitle,
      // No author to name: the title is all there is.
      message: l10n.suggestionsDeleteBody(suggestion.title),
      confirmLabel: l10n.suggestionsDeleteConfirm,
      cancelLabel: l10n.cancel,
      danger: true,
    );
    if (confirmed != true) return;
    if (!mounted) return;
    try {
      final where = await ref
          .read(suggestionsBoardProvider.notifier)
          .delete(suggestion);
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.suggestionsDeletedToast,
        detail: suggestion.title,
        icon: LucideIcons.trash2,
        actionLabel: l10n.undo,
        onAction: () => unawaited(_restore(suggestion, where)),
      );
    } on Object catch (error) {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: suggestionErrorText(l10n, error),
        type: ToastType.error,
        icon: LucideIcons.trash2,
      );
    }
  }

  Future<void> _restore(Suggestion suggestion, SuggestionLocation where) async {
    try {
      await ref
          .read(suggestionsBoardProvider.notifier)
          .restore(suggestion, where);
    } on Object catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      KhatwaToast.show(
        context,
        title: suggestionErrorText(l10n, error),
        type: ToastType.error,
        icon: LucideIcons.trash2,
      );
    }
  }

  /// Opens the send sheet; a confirmed post is shown, celebrated and scrolled
  /// to — with no reload between the sheet closing and the card appearing.
  Future<void> _compose() async {
    final created = await SendSuggestionSheet.show(context);
    if (created == null) return;
    if (!mounted) return;
    ref.read(suggestionsBoardProvider.notifier).insert(created);
    setState(() => _freshId = created.id);
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    KhatwaCelebration.show(
      context,
      title: l10n.suggestionsSuccessTitle,
      detail: l10n.suggestionsSuccessBody,
      iconWidget: KhatwaMegaphone(
        color: isDark ? KhatwaColors.successBright : KhatwaColors.success,
        size: 44,
        strokeWidth: 1.6,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final cardContext = _freshCardKey.currentContext;
    // The card's own context, so the guard is the one the analyzer (and the
    // framework) recognise for a context that is not this State's.
    if (cardContext != null && cardContext.mounted) {
      await Scrollable.ensureVisible(
        cardContext,
        duration: const Duration(milliseconds: 350),
        alignment: 0.5,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final board = ref.watch(suggestionsBoardProvider);
    final stats =
        ref.watch(suggestionStatsProvider).value ?? SuggestionStats.empty;
    final isAdmin = ref.watch(myAppAdminProvider).value ?? false;
    final state = board.value;
    final active = state?.active ?? const <Suggestion>[];
    final done = state?.done ?? const <Suggestion>[];
    final sort = state?.sort ?? SuggestionSort.likes;

    final filter = _adminMode && isAdmin ? _filter : SuggestionsAdminFilter.all;
    final visible = switch (filter) {
      SuggestionsAdminFilter.all => active,
      SuggestionsAdminFilter.fresh => <Suggestion>[
        for (final item in active)
          if (item.status == SuggestionStatus.open) item,
      ],
      SuggestionsAdminFilter.inProgress => <Suggestion>[
        for (final item in active)
          if (item.status == SuggestionStatus.inProgress) item,
      ],
    };

    return KhatwaBackScope(
      child: Scaffold(
        backgroundColor: t.bg,
        body: Stack(
          children: <Widget>[
            AnimatedBuilder(
              animation: _enter,
              builder: (context, child) => Opacity(
                opacity: _enter.value,
                child: Transform.translate(
                  // A 6dp rise as the screen fades in, over 250ms.
                  offset: Offset(0, 6 * (1 - _enter.value)),
                  child: child,
                ),
              ),
              child: RefreshIndicator(
                color: t.pri,
                onRefresh: _refresh,
                child: ListView(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  // 124dp at the bottom so the floating button never covers the
                  // last card or the implemented bar.
                  padding: EdgeInsets.fromLTRB(
                    20,
                    14 + MediaQuery.paddingOf(context).top,
                    20,
                    124,
                  ),
                  children: <Widget>[
                    _Subhead(
                      title: l10n.suggestionsTitle,
                      subtitle: l10n.suggestionsSubtitle,
                      onBack: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(height: 14),
                    SuggestionsHero(stats: stats),
                    if (isAdmin) ...<Widget>[
                      const SizedBox(height: 10),
                      AdminModePanel(
                        enabled: _adminMode,
                        onEnabledChanged: (value) {
                          // The mode decides which **read** the board makes:
                          // the admin list is the one that carries the author.
                          ref
                              .read(suggestionsAdminModeProvider.notifier)
                              .set(value);
                          setState(() {
                            _adminMode = value;
                            // Leaving admin mode must never leave a hidden
                            // filter behind.
                            if (!value) _filter = SuggestionsAdminFilter.all;
                          });
                        },
                        filter: _filter,
                        onFilterChanged: (value) =>
                            setState(() => _filter = value),
                        allCount: stats.active,
                        newCount: stats.active > stats.inProgress
                            ? stats.active - stats.inProgress
                            : 0,
                        inProgressCount: stats.inProgress,
                      ),
                    ],
                    const SizedBox(height: 14),
                    _SortRow(
                      sort: sort,
                      onSort: (value) => unawaited(
                        ref
                            .read(suggestionsBoardProvider.notifier)
                            .setSort(value),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!board.hasValue)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: board.hasError
                              ? KhatwaEmptyState(
                                  icon: LucideIcons.cloudDownload,
                                  title: l10n.suggestionsErrorLoadTitle,
                                  detail: l10n.suggestionsErrorLoadBody,
                                  actionLabel: l10n.retry,
                                  onAction: () =>
                                      ref.invalidate(suggestionsBoardProvider),
                                  compact: true,
                                )
                              : KhatwaSpinner(color: t.pri, size: 22),
                        ),
                      )
                    else ...<Widget>[
                      if (visible.isEmpty)
                        _emptyState(l10n, filter: filter)
                      else
                        for (final item in visible)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _item(
                              item,
                              // The rank is the suggestion's place in the whole
                              // like-ordered board, not in a filtered view.
                              rank: sort == SuggestionSort.likes
                                  ? active.indexWhere((s) => s.id == item.id) +
                                        1
                                  : null,
                              isAdmin: isAdmin,
                              highlight: item.id == _freshId,
                            ),
                          ),
                      if (filter == SuggestionsAdminFilter.all &&
                          (state?.hasMoreActive ?? false))
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Center(
                            child: KhatwaOutlineButton(
                              label: l10n.suggestionsLoadMore,
                              onPressed: (state?.loadingMoreActive ?? false)
                                  ? null
                                  : () => unawaited(_loadMoreActive()),
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                      DoneSuggestionsSection(
                        open: _doneOpen,
                        onToggle: () => setState(() => _doneOpen = !_doneOpen),
                        items: done,
                        count: stats.done,
                        hasMore: state?.hasMoreDone ?? false,
                        loadingMore: state?.loadingMoreDone ?? false,
                        onLoadMore: () => unawaited(_loadMoreDone()),
                        cardBuilder: (context, item) => _item(
                          item,
                          isAdmin: isAdmin,
                          highlight: item.id == _freshId,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 18 + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: AnimatedBuilder(
                  animation: _fab,
                  builder: (context, child) {
                    final curved = const Cubic(
                      0.34,
                      1.3,
                      0.64,
                      1,
                    ).transform(_fab.value);
                    return Opacity(
                      opacity: _fab.value,
                      child: Transform.translate(
                        // Rises 90dp into place as it fades in.
                        offset: Offset(0, 90 * (1 - curved)),
                        child: child,
                      ),
                    );
                  },
                  child: _SendButton(
                    label: l10n.suggestionsSendCta,
                    onTap: () => unawaited(_compose()),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(
    AppLocalizations l10n, {
    required SuggestionsAdminFilter filter,
  }) => switch (filter) {
    SuggestionsAdminFilter.fresh => KhatwaEmptyState(
      icon: LucideIcons.clock,
      title: l10n.suggestionsAdminEmptyNewTitle,
      detail: l10n.suggestionsAdminEmptyNewBody,
      compact: true,
    ),
    SuggestionsAdminFilter.inProgress => KhatwaEmptyState(
      icon: LucideIcons.wrench,
      title: l10n.suggestionsAdminEmptyWorkingTitle,
      detail: l10n.suggestionsAdminEmptyWorkingBody,
      compact: true,
    ),
    SuggestionsAdminFilter.all => KhatwaEmptyState(
      glyph: KhatwaMegaphone(color: KhatwaTokens.of(context).pri, size: 34),
      title: l10n.suggestionsEmptyTitle,
      detail: l10n.suggestionsEmptyBody,
    ),
  };

  /// One card, framed (the frame also carries the gold highlight of a fresh
  /// post) and keyed so a re-sort moves the card it already has.
  Widget _item(
    Suggestion suggestion, {
    required bool isAdmin,
    int? rank,
    bool highlight = false,
  }) {
    final saving =
        ref
            .watch(suggestionsBoardProvider)
            .value
            ?.saving
            .contains(suggestion.id) ??
        false;
    final card = SuggestionCard(
      suggestion: suggestion,
      rank: rank,
      onLike: () => unawaited(_like(suggestion)),
      // The author is drawn only for the app admin **with admin mode on**: the
      // read carries it, the mode decides whether it is shown.
      showAuthor: isAdmin && _adminMode,
      // Built only for an app admin with admin mode on: nothing is drawn for
      // anyone else, not even disabled.
      adminControls: isAdmin && _adminMode
          ? AdminSuggestionControls(
              suggestion: suggestion,
              busy: saving,
              onStatus: (status) =>
                  unawaited(_applyStatus(suggestion.id, status)),
              onReply: () => unawaited(_reply(suggestion)),
              onDelete: () => unawaited(_delete(suggestion)),
            )
          : null,
    );
    final framed = highlight
        ? TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 1, end: 0),
            duration: const Duration(milliseconds: 1600),
            builder: (context, alpha, child) => _frame(alpha, child!),
            child: card,
          )
        : _frame(0, card);
    return Padding(
      key: highlight ? _freshCardKey : ValueKey<String>('sug-${suggestion.id}'),
      padding: const EdgeInsets.only(bottom: 12),
      child: framed,
    );
  }

  /// The 3dp gold ring that the fresh post wears while it settles.
  ///
  /// It is always present (alpha 0 otherwise), so the ring fading out cannot
  /// shift the card by four pixels.
  Widget _frame(double alpha, Widget child) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: KhatwaColors.gold.withValues(alpha: alpha),
        width: 3,
      ),
    ),
    child: child,
  );
}

/// The screen's head: a circular back button, the title and its line.
class _Subhead extends StatelessWidget {
  const _Subhead({
    required this.title,
    required this.subtitle,
    required this.onBack,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Row(
      children: <Widget>[
        SizedBox(
          width: 44,
          height: 44,
          child: Material(
            color: t.card,
            shape: CircleBorder(side: BorderSide(color: t.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onBack,
              child: Icon(LucideIcons.chevronRight, size: 22, color: t.ink),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// «الترتيب» and its two options. It orders the one list; it is not a set of
/// content tabs, and there is no «الكل / اقتراحاتي» here.
class _SortRow extends StatelessWidget {
  const _SortRow({required this.sort, required this.onSort});

  final SuggestionSort sort;
  final ValueChanged<SuggestionSort> onSort;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: <Widget>[
        Text(
          l10n.suggestionsSortLabel,
          style: TextStyle(
            fontSize: 12,
            color: t.muted,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: t.soft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _SortOption(
                label: l10n.suggestionsSortLikes,
                selected: sort == SuggestionSort.likes,
                onTap: () => onSort(SuggestionSort.likes),
              ),
              _SortOption(
                label: l10n.suggestionsSortNewest,
                selected: sort == SuggestionSort.newest,
                onTap: () => onSort(SuggestionSort.newest),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SortOption extends StatelessWidget {
  const _SortOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: selected ? null : onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? t.card : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? t.ink : t.muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ),
      ),
    );
  }
}

/// «أرسل اقتراحك»: the one floating button, centred, never in a corner.
class _SendButton extends StatelessWidget {
  const _SendButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final onGreen = t.isDark ? const Color(0xFF07332B) : Colors.white;
    return KhatwaPressScale(
      pressedScale: 0.96,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 26),
          decoration: BoxDecoration(
            color: t.pri,
            borderRadius: BorderRadius.circular(99),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFF074233).withValues(alpha: 0.38),
                blurRadius: 34,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(LucideIcons.squarePen, size: 21, color: onGreen),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: onGreen,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
