import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/qcf_text_index.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_sheets.dart';
import 'package:khatwa/features/mushaf/presentation/open_mushaf_reader.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/logic/services/group_day_store.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/wird_message.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/khatwa_search_field.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Mushaf tab — rebuilt from the approved HTML prototype.
///
/// Structure kept from the HTML (same order, same identity):
/// hero "تابع من حيث وقفت" with progress ring, the three browsing
/// sections (السور / الأجزاء / الصفحات), three quick tools
/// (العلامات / آخر قراءة / صفحة محددة), and the surah section with
/// grid/list toggle, search and مكية/مدنية filter.
///
/// Everything here is **navigation**: tapping a surah, a juz, a page
/// thumbnail, a bookmark or a page number opens the app's one reader
/// (see `open_mushaf_reader.dart`) at that page. There is no second
/// reader, no WebView and no image viewer for mushaf pages.
///
/// Surah names come from `lib/l10n` and the numbers (start page, ayah
/// count) from the embedded table in `data/mushaf_metadata.dart` — no
/// Quran text lives in the app any more: the reader shows the printed
/// page images.

class MushafScreen extends ConsumerStatefulWidget {
  const MushafScreen({super.key, required this.scrollController});

  /// Drives the surah list's scroll position, shared with the shell.
  final ScrollController scrollController;

  @override
  ConsumerState<MushafScreen> createState() => _MushafScreenState();
}

enum _SurahFilter { all, makki, madani }

/// Which browsing list the tab is showing: the surahs, the 30 ajza', or all
/// 604 pages. All three are navigation — every one of them opens the app's one
/// reader at the page it names.
enum _BrowseSection { surahs, ajza, pages }

class _MushafScreenState extends ConsumerState<MushafScreen>
    with SingleTickerProviderStateMixin {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  bool _grid = true;
  String _query = '';
  _BrowseSection _section = _BrowseSection.surahs;
  _SurahFilter _filter = _SurahFilter.all;
  final TextEditingController _searchController = TextEditingController();
  late final AnimationController _entrance;

  _TodayWirdSummary? _todayWird;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..forward();
    // The first search must not be the one that pays for the index: the pass
    // over the 604 bundled pages starts now, quietly, behind the grid.
    ref.read(qcfSearchWarmupProvider);
    _readCachedTodayWird();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshTodayWird());
    });
  }

  /// Reads today's saved assignment synchronously so the Mushaf screen works
  /// offline with no spinner or empty state.
  void _readCachedTodayWird() {
    try {
      final store = ref.read(groupDayStoreProvider);
      final group = _cachedGroup(store);
      if (group == null) return;
      final assignment = store.readAssignment(group.id);
      if (assignment == null) return;
      if (DamascusTime.dayKey(assignment.assignmentDate) !=
          DamascusTime.dayKey(DateTime.now())) {
        return;
      }
      _todayWird = _TodayWirdSummary(
        groupId: group.id,
        groupName: group.name,
        assignmentId: assignment.id,
        fromPage: assignment.currentPage ?? assignment.startPage,
        toPage: assignment.endPage,
      );
    } on Object {
      // No shared preferences in a widget test / first launch: no card yet.
    }
  }

  Group? _cachedGroup(GroupDayStore store) {
    final groups = store.readMyGroups() ?? const <Group>[];
    if (groups.isEmpty) return null;
    final selected = ref.read(selectedGroupIdProvider);
    for (final group in groups) {
      if (group.id == selected) return group;
    }
    for (final group in groups) {
      if (!group.isEnded) return group;
    }
    return groups.first;
  }

  Future<void> _refreshTodayWird() async {
    try {
      final store = ref.read(groupDayStoreProvider);
      final group = _cachedGroup(store);
      if (group == null) return;
      final view = await ref.read(todayWirdProvider(group.id).future);
      if (!mounted) return;
      final assignment = view.assignment;
      if (assignment == null) {
        setState(() => _todayWird = null);
        return;
      }
      setState(() {
        _todayWird = _TodayWirdSummary(
          groupId: group.id,
          groupName: group.name,
          assignmentId: assignment.id,
          fromPage:
              assignment.currentPage ?? view.startPage ?? assignment.startPage,
          toPage: view.endPage ?? assignment.endPage,
        );
      });
    } on Object {
      unawaited(ref.read(connectivityProvider.notifier).probe());
      // Offline: keep the saved card rather than replacing it with an error.
    }
  }

  Future<void> _refreshForPull() async {
    await _refreshTodayWird();
    if (mounted) setState(() {});
  }

  Future<void> _finishWirdFromReader(String groupId) async {
    try {
      await ref.read(todayWirdProvider(groupId).notifier).complete();
      if (mounted) _readCachedTodayWird();
    } on WirdException catch (error) {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: wirdErrorMessage(AppLocalizations.of(context), error.error),
        type: ToastType.error,
      );
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: AppLocalizations.of(context).errorGeneric,
        type: ToastType.error,
      );
    }
  }

  Future<void> _openTodayWirdReader() async {
    final info = _todayWird;
    if (info == null) return;
    await openMushafReader(
      context,
      initialPage: info.fromPage,
      wirdPages: <int>[
        for (var page = info.fromPage; page <= info.toPage; page++) page,
      ],
      wirdStart: info.fromPage,
      onFinishWird: () => _finishWirdFromReader(info.groupId),
      assignmentId: info.assignmentId,
      groupId: info.groupId,
    );
    if (!mounted) return;
    _readCachedTodayWird();
    setState(() {});
    unawaited(_refreshTodayWird());
  }

  @override
  void dispose() {
    _entrance.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openPage(int page) async {
    // This tab always names the page it means — a surah, a juz, a search hit,
    // or the continue card (which passes the saved page itself) — so the
    // reader opens exactly there instead of resuming.
    await openMushafReader(context, initialPage: page, resumeFromSaved: false);
    // The reader persisted the last page through its notifier — refresh
    // the hero ("تابع من حيث وقفت") on return.
    if (mounted) setState(() {});
  }

  void _openWirdToday() => unawaited(_openTodaysWird());

  /// Opens the reader on today's assigned page for the shown group.
  ///
  /// Falls back to the «لا ورد بعد» note when the user is in no group,
  /// when today has no wird, or when it cannot be resolved offline: the
  /// button never invents a page.
  Future<void> _openTodaysWird() async {
    await _refreshTodayWird();
    if (!mounted) return;
    if (_todayWird == null) {
      final l10n = AppLocalizations.of(context);
      KhatwaToast.show(
        context,
        title: l10n.noWirdYet,
        detail: l10n.noWirdYetHint,
        // HTML: the no-wird toast carries the users icon.
        icon: LucideIcons.users,
      );
      return;
    }
    await _openTodayWirdReader();
  }

  void _openSurah(int surah) {
    unawaited(_openPage(kMushafSurahs[surah - 1].startPage));
  }

  void _openJuz(int juz) {
    unawaited(_openPage(kMushafAjza[juz - 1].startPage));
  }

  /// Opens the page a search hit lives on, with that ayah already selected.
  void _openAyah(QcfAyah ayah) {
    unawaited(
      openMushafReader(
        context,
        initialPage: ayah.page,
        resumeFromSaved: false,
        highlightLocation: ayah.location,
      ),
    );
  }

  /// Opens an explicit reference — «البقرة ٢٥٥» — on its own page, with the
  /// āyah marked the moment it arrives.
  ///
  /// The printed index is the only thing that knows which page an āyah falls
  /// on, so the lookup is awaited; it is in memory by the time a member has
  /// typed a reference, and a reference that resolves to nothing simply leaves
  /// the board as it is.
  Future<void> _openAyahLocation(String location) async {
    final ayah = await ref.read(qcfAyahAtProvider(location).future);
    if (!mounted || ayah == null) return;
    _openAyah(ayah);
  }

  /// What the one field was asked for: a reference, a surah, or text.
  ///
  /// The rule itself is [parseMushafQuery], a pure function, so the tab and the
  /// reader can never disagree about what was typed.
  MushafQuery get _parsed =>
      parseMushafQuery(_query, names: mushafSurahNames(l10n));

  /// The direct target a reference names, or null when the query is text or a
  /// surah.
  ///
  /// A surah is deliberately **not** a card: the surah list below is the surah
  /// navigator, a name already filters it, and a second door to the same place
  /// would only be noise. An āyah, a juz and a page have no such list, so they
  /// get the one card that goes straight there.
  Widget? _referenceCard(AppLocalizations l10n) => switch (_parsed) {
    MushafAyahQuery(:final surah, :final ayah, :final location) =>
      _ReferenceCard(
        icon: LucideIcons.bookOpen,
        label: l10n.searchAyahHit(
          arabicDigits(ayah),
          l10n.mushafSurahName(mushafSurahNames(l10n)[surah - 1]),
        ),
        onTap: () => unawaited(_openAyahLocation(location)),
      ),
    MushafJuzQuery(:final juz) => _ReferenceCard(
      icon: LucideIcons.layers,
      label: '${l10n.juz} ${arabicDigits(juz)}',
      onTap: () => _openJuz(juz),
    ),
    MushafPageQuery(:final page) => _ReferenceCard(
      icon: LucideIcons.book,
      label: l10n.mushafPage(page),
      onTap: () => unawaited(_openPage(page)),
    ),
    MushafTextQuery() || MushafSurahQuery() => null,
  };

  /// The tab's own folding for names and page numbers, on the same rules the
  /// ayah search uses (so `الله` finds `ٱللَّهِ` in both).
  String _normalize(String value) => normalizeArabicForSearch(value);

  /// Whether the query is long enough to mean an ayah: a lone letter matches
  /// thousands of them, so it is never searched.
  bool get _searchesAyahs => _normalize(_query).length >= 2;

  /// The surahs the tab is showing: the مكية/مدنية filter, then the search —
  /// by name (folded, so diacritics and hamza forms do not matter), by surah
  /// number, or by a page printed inside the surah. The rule itself lives in
  /// [mushafSurahMatches], where it can be tested without a screen.
  List<int> get _filteredSurahs {
    final names = mushafSurahNames(l10n);
    return <int>[
      for (var surah = 1; surah <= 114; surah++)
        if (_passesFilter(surah) && mushafSurahMatches(surah, _query, names))
          surah,
    ];
  }

  bool _passesFilter(int surah) => switch (_filter) {
    _SurahFilter.all => true,
    _SurahFilter.makki => !_madaniSurahs.contains(surah),
    _SurahFilter.madani => _madaniSurahs.contains(surah),
  };

  String _countText(AppLocalizations l10n, int count) {
    if (count == 0) return '';
    return l10n.surahCount(count);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surahs = _filteredSurahs;
    // What the one field was asked for, resolved once: a reference the tab can
    // go straight to, or text (the āyah list), or a surah (the list itself).
    final reference = _referenceCard(l10n);
    // The page the reader last stored, or page 1 (سورة الفاتحة) until the
    // user has read anything here — a real start, never an invented page.
    final currentPage = ref.watch(mushafReadingPositionProvider) ?? 1;
    ref.listen<bool?>(connectivityProvider, (previous, next) {
      if (next == true && mounted) unawaited(_refreshTodayWird());
    });
    final currentJuz = _juzOfPage(currentPage);
    final currentSurah = _surahForPage(currentPage);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      IconButton(
                        key: const ValueKey('mushaf_back'),
                        tooltip: l10n.back,
                        icon: const Icon(LucideIcons.arrowRight),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 2),
                      Text(
                        l10n.mushaf,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // The three browsing sections. All of them are navigation
                  // only; none of them is a second reader.
                  SegTabs(
                    labels: <String>[
                      l10n.surahs,
                      l10n.mushafAjza,
                      l10n.mushafPages,
                    ],
                    index: _section.index,
                    onChanged: (index) =>
                        setState(() => _section = _BrowseSection.values[index]),
                    minHeight: 42,
                    thumbRadius: 999,
                    thumbColor: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                    selectedColor: isDark
                        ? const Color(0xFF07332B)
                        : Colors.white,
                    unselectedColor: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                    labelStyle: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: KhatwaTokens.of(context).pri,
                onRefresh: _refreshForPull,
                child: _section == _BrowseSection.pages
                    ? _PagesGrid(
                        onTap: _openPage,
                        scrollController: widget.scrollController,
                      )
                    : ListView(
                        controller: widget.scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        children: <Widget>[
                          _Entrance(
                            animation: _entrance,
                            interval: const Interval(0, 0.5),
                            child: _HeroCard(
                              currentPage: currentPage,
                              currentJuz: currentJuz,
                              surahName:
                                  '${l10n.surahNamePrefix} '
                                  '${mushafSurahNames(l10n)[currentSurah - 1]}',
                              onContinue: () => _openPage(currentPage),
                              onWirdToday: _openWirdToday,
                            ),
                          ),
                          if (_todayWird case final todayWird?) ...<Widget>[
                            const SizedBox(height: 12),
                            _TodayWirdCard(
                              summary: todayWird,
                              onRead: () => unawaited(_openTodayWirdReader()),
                            ),
                          ],
                          const SizedBox(height: 12),
                          _Entrance(
                            animation: _entrance,
                            interval: const Interval(0.3, 0.8),
                            child: _QuickToolsBar(
                              onBookmark: () => unawaited(
                                showMushafBookmarksSheet(
                                  context,
                                  onOpenPage: _openPage,
                                  onOpenAyah: (location) =>
                                      unawaited(_openAyahLocation(location)),
                                ),
                              ),
                              onLastReading: () => _openPage(currentPage),
                              onSpecificPage: _showGoToSheet,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (_section == _BrowseSection.ajza)
                            _JuzSection(
                              currentJuz: currentJuz,
                              onTap: _openJuz,
                            ),
                          if (_section == _BrowseSection.surahs) ...<Widget>[
                            _Entrance(
                              animation: _entrance,
                              interval: const Interval(0.45, 1),
                              child: Column(
                                children: <Widget>[
                                  _SurahHead(
                                    countText: _countText(l10n, surahs.length),
                                    grid: _grid,
                                    onToggleGrid: (grid) =>
                                        setState(() => _grid = grid),
                                  ),
                                  const SizedBox(height: 12),
                                  // Shared KhatwaSearchField — the icon + hint
                                  // midline is built into that widget once
                                  // (see its doc); do not build another
                                  // TextField here. HTML `.searchbox` radius
                                  // for the mushaf view is 16px.
                                  KhatwaSearchField(
                                    controller: _searchController,
                                    hintText: l10n.searchMushafHint,
                                    onChanged: (value) =>
                                        setState(() => _query = value),
                                    borderRadius: 16,
                                    showClearButton: true,
                                  ),
                                  const SizedBox(height: 10),
                                  SegTabs(
                                    labels: <String>[
                                      l10n.all,
                                      l10n.makki,
                                      l10n.madani,
                                    ],
                                    index: _SurahFilter.values.indexOf(_filter),
                                    onChanged: (i) => setState(
                                      () => _filter = _SurahFilter.values[i],
                                    ),
                                    // Chips straight on the screen, 8px apart:
                                    // the selected one is a single sliding
                                    // emerald thumb behind the labels.
                                    trackColor: Colors.transparent,
                                    padding: 0,
                                    gap: 8,
                                    minHeight: 44,
                                    thumbColor: isDark
                                        ? KhatwaColors.emeraldDark
                                        : KhatwaColors.emerald,
                                    thumbRadius: 999,
                                    thumbShadow: const <BoxShadow>[],
                                    segmentColor: isDark
                                        ? KhatwaColors.darkSoft
                                        : KhatwaColors.lightSoft,
                                    selectedColor: isDark
                                        ? const Color(0xFF07332B)
                                        : Colors.white,
                                    unselectedColor: isDark
                                        ? KhatwaColors.emeraldDark
                                        : KhatwaColors.emerald,
                                    labelStyle: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (reference != null)
                              reference
                            else if (_searchesAyahs)
                              _AyahResults(query: _query, onOpen: _openAyah),
                            if (reference == null &&
                                surahs.isEmpty &&
                                !_searchesAyahs)
                              Padding(
                                padding: const EdgeInsets.only(top: 24),
                                child: KhatwaEmptyState(
                                  icon: LucideIcons.search,
                                  title: l10n.search,
                                  detail: l10n.noSearchResults,
                                ),
                              )
                            else if (reference == null)
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                // Fade + a slight scale/rise (~4-8px) so the
                                // grid <-> list swap is no longer instant; both
                                // transform-only, so it stays at 60fps.
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                      opacity: animation,
                                      child: AnimatedBuilder(
                                        animation: animation,
                                        builder: (context, inner) =>
                                            Transform.translate(
                                              offset: Offset(
                                                0,
                                                6 * (1 - animation.value),
                                              ),
                                              child: Transform.scale(
                                                scale:
                                                    0.985 +
                                                    0.015 * animation.value,
                                                child: inner,
                                              ),
                                            ),
                                        child: child,
                                      ),
                                    ),
                                child: _grid
                                    ? _SurahGrid(
                                        key: const ValueKey<String>('grid'),
                                        surahs: surahs,
                                        onTap: _openSurah,
                                      )
                                    : _SurahList(
                                        key: const ValueKey<String>('list'),
                                        surahs: surahs,
                                        onTap: _openSurah,
                                      ),
                              ),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showGoToSheet() => showMushafGoToPageSheet(
    context,
    currentPage: ref.read(mushafReadingPositionProvider) ?? 1,
    onGoTo: (page) => unawaited(_openPage(page)),
  );
}

/// Staggered entrance: fades + slides the top sections in once,
/// like the HTML card-in animation. Cheap: one controller, the
/// surah list itself never re-animates on search/filter changes.
class _Entrance extends StatelessWidget {
  const _Entrance({
    required this.animation,
    required this.interval,
    required this.child,
  });

  final Animation<double> animation;
  final Interval interval;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Animation<double> curved = CurvedAnimation(
      parent: animation,
      curve: interval,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.04),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Press feedback shared by every tappable mushaf element:
/// a quick scale-down on press (HTML :active scale, per element:
/// surah cards .97, Ajza .985, quick tools .96, Juz buttons .93)
/// plus the Material ink ripple painted at the touch point. 130 ms,
/// no lag. The ripple rides ABOVE the (opaque) card in a [Stack] so
/// the card's own colour can never cover it.
class _Pressable extends StatefulWidget {
  const _Pressable({
    required this.onTap,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.scale = 0.97,
  });

  final VoidCallback onTap;
  final Widget child;
  final BorderRadius borderRadius;

  /// Scale while pressed, exactly the HTML :active value.
  final double scale;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        child: Stack(
          // Passthrough gives the visible card the same tight cell constraints
          // the grid gives the press area. With the default loose stack the
          // card shrink-wrapped its text while Positioned.fill kept the full
          // cell tappable, leaving dead gaps around a squeezed card.
          fit: StackFit.passthrough,
          children: <Widget>[
            widget.child,
            // The ripple rides ABOVE the card: the coloured
            // Container below would otherwise paint over the
            // Material's ink splash (see the group ranking card's
            // note). The tap still fires through this InkWell.
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: widget.borderRadius,
                  splashColor: KhatwaColors.emerald.withValues(alpha: 0.08),
                  highlightColor: KhatwaColors.emerald.withValues(alpha: 0.05),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Today's saved assignment for the Mushaf tab's compact wird card.
class _TodayWirdSummary {
  const _TodayWirdSummary({
    required this.groupId,
    required this.groupName,
    required this.assignmentId,
    required this.fromPage,
    required this.toPage,
  });

  final String groupId;
  final String groupName;
  final String assignmentId;
  final int fromPage;
  final int toPage;
}

/// The compact «ورد اليوم» card under the hero: shows the saved range and the
/// one «اقرأ الآن» button, never opening a page directly.
class _TodayWirdCard extends StatelessWidget {
  const _TodayWirdCard({required this.summary, required this.onRead});

  final _TodayWirdSummary summary;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final count = (summary.toPage - summary.fromPage + 1).clamp(1, 604);
    return Container(
      key: const ValueKey('mushaf-today-wird-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(LucideIcons.flame, size: 18, color: t.goldText),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.wirdToday,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (summary.groupName.isNotEmpty)
                Flexible(
                  child: Text(
                    summary.groupName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.pri,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${summary.fromPage} ← ${summary.toPage}',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: t.ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$count ${l10n.pages}',
            style: TextStyle(
              fontSize: 12.5,
              color: t.muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: ElevatedButton.icon(
              key: const ValueKey('mushaf-today-wird-read'),
              onPressed: onRead,
              icon: const Icon(LucideIcons.bookOpen, size: 19),
              label: Text(
                l10n.readNow,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: dark ? KhatwaColors.emeraldDark : t.pri,
                foregroundColor: dark ? const Color(0xFF07332B) : Colors.white,
                elevation: 0,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hero card: "تابع من حيث وقفت" with an animated progress ring,
/// the current surah and page, and two actions. Matches the HTML
/// hero exactly (gradient, 24 radius, 18 padding, and the
/// decorative partial arc from the HTML ::after, drawn by the
/// shared HeroArc widget — arc only, never a full circle).
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.currentPage,
    required this.currentJuz,
    required this.surahName,
    required this.onContinue,
    required this.onWirdToday,
  });

  final int currentPage;
  final int currentJuz;
  final String surahName;
  final VoidCallback onContinue;
  final VoidCallback onWirdToday;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final progress = currentPage / AppConstants.totalMushafPages;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          // HTML .mushaf-hero: linear-gradient(160deg, var(--hero), #0a3a33)
          // — 160deg points down and slightly right, so begin/end are
          // (-0.342,-0.94) → (0.342,0.94), NOT the topRight→bottomLeft
          // diagonal (that made the top-left corner too dark).
          begin: Alignment(-0.342, -0.94),
          end: Alignment(0.342, 0.94),
          colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
        ),
      ),
      // Clips the decorative arc to the card's rounded rect (like
      // HTML overflow:hidden): the arc's band ends sit outside the
      // card and are cut here, so the arc reads as connected to the
      // top and left edges.
      clipBehavior: Clip.antiAlias,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          // Decorative arc — HTML `.mushaf-hero::after`, drawn as
          // an arc ONLY (see HeroArc): a 150px circle at top:-40px,
          // inset-inline-end:-40px (the LEFT edge in RTL), border
          // 26px rgba(255,255,255,.06). The arc enters through the
          // top edge and exits through the left edge; nothing is
          // drawn outside the card, in light or dark mode — no full
          // circle, no clipping.
          const HeroArc(
            diameter: 150,
            top: -40,
            left: -40,
            strokeWidth: 26,
            padTop: 18,
            padLeft: 18,
          ),
          Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 74,
                    height: 74,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: progress),
                          duration: const Duration(milliseconds: 800),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, _) {
                            return Stack(
                              alignment: Alignment.center,
                              children: <Widget>[
                                SizedBox(
                                  width: 74,
                                  height: 74,
                                  child: CircularProgressIndicator(
                                    value: value,
                                    strokeWidth: 8,
                                    backgroundColor: Colors.white.withValues(
                                      alpha: 0.22,
                                    ),
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                          // HTML .mh-ring .prog:
                                          // stroke var(--gold-2) #E7C26E.
                                          Color(0xFFE7C26E),
                                        ),
                                  ),
                                ),
                                Text(
                                  '${(value * 100).round()}%',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.continueFromWhereYouStopped,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFFCFE8DD),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          surahName,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '${l10n.page} $currentPage • ${l10n.juz} $currentJuz',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFFCFE8DD),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Row(
                children: <Widget>[
                  Expanded(
                    flex: 13,
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: onContinue,
                        icon: const Icon(LucideIcons.bookOpen, size: 20),
                        label: Text(
                          l10n.continueReading,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: KhatwaColors.gold,
                          // HTML .btn.gold (new palette): solid gold with DARK
                          // text #1b1405 (light) / #231a05 (dark) — not white.
                          foregroundColor:
                              Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF231A05)
                              : const Color(0xFF1B1405),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    flex: 10,
                    child: SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: onWirdToday,
                        icon: const Icon(LucideIcons.flame, size: 20),
                        label: Text(
                          l10n.wirdToday,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          // HTML .hero-soft: rgba(255,255,255,.14), white text.
                          backgroundColor: Colors.white.withValues(alpha: 0.14),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The three quick actions (العلامات / آخر قراءة / صفحة محددة), one card each.
///
/// They used to be drawn as ONE container split into three joined segments.
/// The owner asked for them apart: three separate rounded cards with the same
/// gap as the rest of the screen read as three actions instead of one
/// control, each ripple stays inside its own card, and no hairline
/// separators are needed.
class _QuickToolsBar extends StatelessWidget {
  const _QuickToolsBar({
    required this.onBookmark,
    required this.onLastReading,
    required this.onSpecificPage,
  });

  final VoidCallback onBookmark;
  final VoidCallback onLastReading;
  final VoidCallback onSpecificPage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _QuickToolSegment(
              icon: LucideIcons.bookmark,
              label: l10n.marks,
              onTap: onBookmark,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _QuickToolSegment(
              icon: LucideIcons.clock,
              label: l10n.lastReading,
              onTap: onLastReading,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _QuickToolSegment(
              icon: LucideIcons.search,
              label: l10n.specificPage,
              onTap: onSpecificPage,
            ),
          ),
        ],
      ),
    );
  }
}

/// One quick action: its own rounded card, icon over label.
class _QuickToolSegment extends StatelessWidget {
  const _QuickToolSegment({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    const radius = 18.0;
    return _Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      scale: 0.96, // HTML .mtool:active{transform:scale(.96)}
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 22, color: _emeraldFor(context)),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SurahHead extends StatelessWidget {
  const _SurahHead({
    required this.countText,
    required this.grid,
    required this.onToggleGrid,
  });

  final String countText;
  final bool grid;
  final ValueChanged<bool> onToggleGrid;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.surahs,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              countText,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).brightness == Brightness.dark
                    ? KhatwaColors.darkMuted
                    : KhatwaColors.lightMuted,
              ),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? KhatwaColors.darkSoft
                : KhatwaColors.lightSoft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: SizedBox(
            width: 92,
            height: 42,
            child: Stack(
              children: <Widget>[
                // ONE pill slides between the two buttons (200ms,
                // strong ease-out) instead of each pill fading in and
                // out independently. In RTL the grid button sits at
                // the start (right).
                AnimatedPositionedDirectional(
                  duration: const Duration(milliseconds: 200),
                  curve: const Cubic(0.23, 1, 0.32, 1),
                  start: grid ? 0 : 46,
                  top: 0,
                  width: 46,
                  height: 42,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(999),
                      // HTML .view-toggle button.on has a shadow, but
                      // it must stay contained: the pill has 4px
                      // padding and the search box below is 12px away,
                      // so the shadow may extend at most ~8px
                      // (offset 2 + blur 6) and fade inside the gap.
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          // HTML dark shadow is rgba(0,0,0,.25); 10%
                          // black is invisible against the dark card.
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.black.withValues(alpha: 0.25)
                              : Colors.black.withValues(alpha: 0.10),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: <Widget>[
                    _ToggleButton(
                      icon: LucideIcons.layoutGrid,
                      selected: grid,
                      onTap: () => onToggleGrid(true),
                    ),
                    _ToggleButton(
                      icon: LucideIcons.list,
                      selected: !grid,
                      onTap: () => onToggleGrid(false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ToggleButton extends StatelessWidget {
  const _ToggleButton({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 46,
      height: 42,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          // Emerald ripple in the segment, clipped to its stadium
          // shape. The ink paints under the icon on the Material,
          // so it never covers the icon or the selected-state
          // colour.
          splashColor: KhatwaColors.emerald.withValues(alpha: 0.18),
          highlightColor: KhatwaColors.emerald.withValues(alpha: 0.18),
          child: Center(
            child: Icon(
              icon,
              size: 20,
              color: selected
                  ? _emeraldFor(context)
                  : Theme.of(context).brightness == Brightness.dark
                  ? KhatwaColors.darkMuted
                  : KhatwaColors.lightMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Surah-number ornament — exactly the HTML's `surahOrnament`:
/// two overlapping squares (one rotated 45°, an eight-pointed
/// star) stroked in gold, with the surah number centred in it.
/// NOT a plain circle. Grid cards use 38px with an emerald number,
/// list rows use 42px with an ink number, per the HTML.
class _SurahOrnament extends StatelessWidget {
  const _SurahOrnament({
    required this.number,
    required this.size,
    required this.numberColor,
  });

  final int number;
  final double size;
  final Color numberColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(size: Size(size, size), painter: _OrnamentPainter()),
          Text(
            '$number',
            style: TextStyle(
              fontSize: size <= 38 ? 11 : 12,
              fontWeight: FontWeight.w800,
              color: numberColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _OrnamentPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // HTML: <rect x="11" y="11" width="18" height="18"/> in a
    // 40x40 viewBox — side is 18/40 of the box, centred.
    final paint = Paint()
      ..color = KhatwaColors.gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final side = size.width * 18 / 40;
    final center = Offset(size.width / 2, size.height / 2);
    canvas
      ..drawRect(
        Rect.fromCenter(center: center, width: side, height: side),
        paint,
      )
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(3.141592653589793 / 4)
      ..drawRect(
        Rect.fromCenter(center: Offset.zero, width: side, height: side),
        paint,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SurahGrid extends StatelessWidget {
  const _SurahGrid({super.key, required this.surahs, required this.onTap});

  final List<int> surahs;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        // The card fills its whole grid cell now; the cell grows with large
        // fonts so the ornament, name, count and page line never overflow.
        mainAxisExtent: 166 + (scale - 1) * 84,
      ),
      itemCount: surahs.length,
      itemBuilder: (context, index) {
        final surah = surahs[index];
        final madani = _madaniSurahs.contains(surah);
        final startPage = kMushafSurahs[surah - 1].startPage;
        final muted = Theme.of(context).brightness == Brightness.dark
            ? KhatwaColors.darkMuted
            : KhatwaColors.lightMuted;
        return _Pressable(
          onTap: () => onTap(surah),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            key: ValueKey('surah_card_$surah'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              border: Border.all(
                color: Theme.of(context).brightness == Brightness.dark
                    ? KhatwaColors.darkLine
                    : KhatwaColors.lightLine,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    _SurahOrnament(
                      number: surah,
                      size: 38,
                      numberColor: _emeraldFor(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? KhatwaColors.darkSoft
                                : KhatwaColors.lightSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            madani ? l10n.madani : l10n.makki,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _emeraldFor(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          '${l10n.surahNamePrefix} '
                          '${mushafSurahNames(l10n)[surah - 1]}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.ayahsCount(kMushafSurahs[surah - 1].ayahCount),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Expanded(
                      flex: 3,
                      child: Text(
                        '${l10n.juz} ${_juzOfPage(startPage)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 2,
                      child: Text(
                        '${l10n.page} $startPage',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? KhatwaColors.goldTextDark
                              : KhatwaColors.goldText,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SurahList extends StatelessWidget {
  const _SurahList({super.key, required this.surahs, required this.onTap});

  final List<int> surahs;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border.all(
          color: Theme.of(context).brightness == Brightness.dark
              ? KhatwaColors.darkLine
              : KhatwaColors.lightLine,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: surahs.length,
        separatorBuilder: (context, index) => Divider(
          height: 1,
          // HTML .surahrow border-bottom spans the full row width.
          indent: 0,
          endIndent: 0,
          color: Theme.of(context).brightness == Brightness.dark
              ? KhatwaColors.darkLine
              : KhatwaColors.lightLine,
        ),
        itemBuilder: (context, index) {
          final surah = surahs[index];
          final startPage = kMushafSurahs[surah - 1].startPage;
          final ayahs = kMushafSurahs[surah - 1].ayahCount;
          final origin = _madaniSurahs.contains(surah)
              ? l10n.madani
              : l10n.makki;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => onTap(surah),
              splashColor: KhatwaColors.emerald.withValues(alpha: 0.08),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 13,
                ),
                child: Row(
                  children: <Widget>[
                    _SurahOrnament(
                      number: surah,
                      size: 42,
                      numberColor:
                          Theme.of(context).textTheme.bodyLarge?.color ??
                          Colors.black87,
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${l10n.surahNamePrefix} '
                            '${mushafSurahNames(l10n)[surah - 1]}',
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$origin • '
                            '${l10n.ayahsCount(ayahs)}'
                            ' • ${l10n.juz} ${_juzOfPage(startPage)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? KhatwaColors.darkMuted
                                  : KhatwaColors.lightMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // HTML .spage (list view): plain gold text, no
                    // pill, followed by a muted chevron.
                    Text(
                      '${l10n.page} $startPage',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? KhatwaColors.goldTextDark
                            : KhatwaColors.goldText,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      LucideIcons.chevronLeft,
                      size: 18,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? KhatwaColors.darkMuted
                          : KhatwaColors.lightMuted,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The 30 ajza', each cell opening the reader at the juz's first page.
class _JuzSection extends StatelessWidget {
  const _JuzSection({required this.currentJuz, required this.onTap});

  final int currentJuz;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SetLabel(l10n.mushafAjza),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            // Two columns on purpose: thirty cells in three cramped columns
            // left no room for the surah a juz begins with, which is the one
            // thing that makes a juz recognisable. The cell grows with large
            // fonts and the card fills it completely.
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 78 + (scale - 1) * 32,
          ),
          itemCount: kMushafAjza.length,
          itemBuilder: (context, index) {
            final juz = kMushafAjza[index];
            final current = juz.number == currentJuz;
            final first = mushafSurahNames(
              l10n,
            )[mushafSurahOfPage(juz.startPage) - 1];
            return _Pressable(
              onTap: () => onTap(juz.number),
              child: DecoratedBox(
                key: ValueKey('juz_card_${juz.number}'),
                decoration: BoxDecoration(
                  color: tokens.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: current ? tokens.pri : tokens.line,
                    width: current ? 1.6 : 1,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '${juz.number}',
                        style: KhatwaText.statNumber(
                          current ? tokens.pri : tokens.muted,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${l10n.juz} ${juz.number}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KhatwaText.rowTitle(tokens.ink),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${l10n.mushafSurahName(first)} · ${l10n.page} '
                              '${juz.startPage}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KhatwaText.rowSub(tokens.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// All 604 pages as thumbnails.
///
/// A real, scrollable, virtualised grid — never a shrink-wrapped one inside
/// another list, which would build all 604 cells at once. Each cell decodes the
/// page at thumbnail size and warms the same permanent cache the reader reads,
/// so browsing fills the phone as a side effect.
class _PagesGrid extends StatefulWidget {
  const _PagesGrid({required this.onTap, required this.scrollController});

  final ValueChanged<int> onTap;
  final ScrollController scrollController;

  @override
  State<_PagesGrid> createState() => _PagesGridState();
}

class _PagesGridState extends State<_PagesGrid> {
  final TextEditingController _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  /// Jumps to the typed page. The field keeps its content, so a second number
  /// can be typed straight away; an entry outside 1..604 says so and changes
  /// nothing.
  void _jump([String? _]) {
    final l10n = AppLocalizations.of(context);
    final typed = int.tryParse(_field.text.trim());
    if (typed == null || typed < 1 || typed > kMushafPageCount) {
      KhatwaToast.show(
        context,
        title: l10n.invalidPageNumber,
        type: ToastType.error,
      );
      return;
    }
    widget.onTap(typed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    // Every tile gets the same two-line label slot and padding so pages with
    // one, two or three surah names read alike; the tile grows with the
    // member's text scale instead of clipping the names.
    final numberStyle = KhatwaText.rowTitle(tokens.ink);
    final labelStyle = KhatwaText.meta(tokens.muted);
    final textScaler = MediaQuery.textScalerOf(context);
    double lineHeight(TextStyle style, double fallback) =>
        textScaler.scale(style.fontSize ?? 12) * (style.height ?? fallback);
    final labelSlot = lineHeight(labelStyle, 1.4) * 2;
    final tileExtent = (20 + lineHeight(numberStyle, 1.25) + 6 + labelSlot + 4)
        .ceilToDouble();
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _field,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.go,
                  onSubmitted: _jump,
                  style: KhatwaText.rowTitle(tokens.ink),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: l10n.goToPage,
                    hintStyle: KhatwaText.rowSub(tokens.muted),
                    prefixIcon: Icon(Lu.search, size: 18, color: tokens.muted),
                    filled: true,
                    fillColor: tokens.card,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: tokens.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: tokens.line),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: l10n.goToPage,
                child: _Pressable(
                  onTap: _jump,
                  borderRadius: BorderRadius.circular(14),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.pri,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const SizedBox(
                      width: 46,
                      height: 46,
                      child: Icon(
                        LucideIcons.arrowLeft,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              // Three across, one height for every tile: uniform two-line
              // label slots with tighter gaps like a sheet of pages.
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: tileExtent,
            ),
            itemCount: kMushafPageCount,
            itemBuilder: (context, index) => _PageTile(
              page: index + 1,
              labelSlot: labelSlot,
              onTap: () => widget.onTap(index + 1),
            ),
          ),
        ),
      ],
    );
  }
}

/// The ayah hits under the surah list: the Quran's own plain text, folded and
/// matched against what the member typed.
class _AyahResults extends ConsumerWidget {
  const _AyahResults({required this.query, required this.onOpen});

  final String query;
  final ValueChanged<QcfAyah> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final names = mushafSurahNames(l10n);
    final hits = ref.watch(qcfAyahSearchProvider(query));
    return hits.when(
      loading: () => Row(
        children: <Widget>[
          KhatwaSpinner(color: tokens.muted, size: 16),
          const SizedBox(width: 8),
          Text(l10n.searchAyahResults, style: KhatwaText.meta(tokens.muted)),
        ],
      ),
      // A section that cannot read the pack stays silent: the surah list below
      // still works, and the screen's own retry is the pull-to-refresh.
      error: (error, stack) => const SizedBox.shrink(),
      data: (ayahs) {
        if (ayahs.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              l10n.searchAyahEmpty,
              style: KhatwaText.meta(tokens.muted),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.searchAyahResults,
              style: KhatwaText.sectionLabel(tokens.muted),
            ),
            const SizedBox(height: 8),
            for (final ayah in ayahs)
              _AyahHitRow(
                ayah: ayah,
                surahName: ayah.surah >= 1 && ayah.surah <= names.length
                    ? names[ayah.surah - 1]
                    : '',
                onTap: () => onOpen(ayah),
              ),
          ],
        );
      },
    );
  }
}

/// The target a reference names — «آية ٢٥٥ · سورة البقرة», «الجزء ٣»,
/// «صفحة ٣٠٠» — with one tap that goes straight there.
///
/// It is the whole answer for a reference: a member who knows what they want
/// should not have to walk a list to it. The one tap opens the printed page,
/// and for an āyah the āyah arrives already marked.
class _ReferenceCard extends StatelessWidget {
  const _ReferenceCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  /// The kind's own glyph: the reader's for an āyah, the juz', the page's.
  final IconData icon;

  /// What it opens, named the way the rest of the tab names it.
  final String label;

  /// Opens it.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Pressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: tokens.card,
            border: Border.all(color: tokens.line),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: tokens.pri),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KhatwaText.rowTitle(tokens.ink),
                ),
              ),
              Icon(LucideIcons.chevronLeft, size: 18, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// One ayah hit: its reference and the first two lines of its text.
class _AyahHitRow extends StatelessWidget {
  const _AyahHitRow({
    required this.ayah,
    required this.surahName,
    required this.onTap,
  });

  final QcfAyah ayah;
  final String surahName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _Pressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: tokens.card,
            border: Border.all(color: tokens.line),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.searchAyahHit(
                  arabicDigits(ayah.ayah),
                  l10n.mushafSurahName(surahName),
                ),
                style: KhatwaText.rowTitle(tokens.ink),
              ),
              const SizedBox(height: 4),
              Text(
                ayah.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.rtl,
                style: KhatwaText.rowSub(tokens.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One page tile in the grid: the page's number and the surah (or surahs)
/// printed on it.
///
/// Pure text drawn in Khatwa's own type — **no thumbnail**, no image, no font
/// load. A page's script is only meaningful inside its own 2 MB page font, so a
/// live preview would cost a download and a font load per cell to say what one
/// line of text says exactly. The names come from the page→surah table, so the
/// grid costs nothing in RAM, download or APK size.
class _PageTile extends StatelessWidget {
  const _PageTile({
    required this.page,
    required this.labelSlot,
    required this.onTap,
  });

  final int page;
  final double labelSlot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final names = mushafSurahNames(l10n);
    final label = mushafSurahsOnPage(page)
        .map(
          (surah) =>
              surah >= 1 && surah <= names.length ? names[surah - 1] : '',
        )
        .where((name) => name.isNotEmpty)
        .join(' · ');
    return _Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        key: ValueKey('page_card_$page'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.card,
          border: Border.all(color: tokens.line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '$page',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KhatwaText.rowTitle(tokens.ink),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: labelSlot,
              child: Align(
                alignment: Alignment.topCenter,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KhatwaText.meta(tokens.muted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _emeraldFor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? KhatwaColors.emeraldDark
    : KhatwaColors.emerald;

int _juzOfPage(int page) => mushafJuzOfPage(page);

int _surahForPage(int page) => mushafSurahOfPage(page);

/// Madani surahs (standard revelation-type list used by the
/// mushaf apps; the rest are Makki). Verify against the real
/// mushaf data source when it lands.
const Set<int> _madaniSurahs = <int>{
  2,
  3,
  4,
  5,
  8,
  9,
  13,
  22,
  24,
  33,
  47,
  48,
  49,
  55,
  57,
  58,
  59,
  60,
  61,
  62,
  63,
  64,
  65,
  66,
  76,
  98,
  99,
  110,
};
