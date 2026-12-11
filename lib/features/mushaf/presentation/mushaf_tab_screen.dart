import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/data/mushaf_downloader.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_night.dart';
import 'package:khatwa/features/mushaf/presentation/open_mushaf_reader.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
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
enum _BrowseSection { surahs, ajza, pages, bookmarks }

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
  final TextEditingController _goToPageController = TextEditingController();
  late final AnimationController _entrance;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..forward();
  }

  @override
  void dispose() {
    _entrance.dispose();
    _searchController.dispose();
    _goToPageController.dispose();
    super.dispose();
  }

  Color _soft(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? KhatwaColors.darkSoft
      : KhatwaColors.lightSoft;

  Color _muted(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? KhatwaColors.darkMuted
      : KhatwaColors.lightMuted;

  Color _line(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? KhatwaColors.darkLine
      : KhatwaColors.lightLine;

  Future<void> _openPage(int page) async {
    await openMushafReader(context, initialPage: page);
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
    final l10n = AppLocalizations.of(context);
    int? startPage;
    try {
      final group = await ref.read(currentGroupProvider.future);
      if (group != null) {
        final view = await ref.read(todayWirdProvider(group.id).future);
        startPage = view.startPage;
      }
    } on Object {
      // Offline with nothing cached: fall through to the honest note.
      startPage = null;
    }
    if (!mounted) return;
    if (startPage == null) {
      KhatwaToast.show(
        context,
        title: l10n.noWirdYet,
        detail: l10n.noWirdYetHint,
        // HTML: the no-wird toast carries the users icon.
        icon: LucideIcons.users,
      );
      return;
    }
    unawaited(_openPage(startPage));
  }

  void _openSurah(int surah) {
    unawaited(_openPage(kMushafSurahs[surah - 1].startPage));
  }

  void _openJuz(int juz) {
    unawaited(_openPage(kMushafAjza[juz - 1].startPage));
  }

  String _normalize(String value) => value
      .trim()
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي');

  List<int> get _filteredSurahs {
    final query = _normalize(_query);
    final all = List<int>.generate(114, (i) => i + 1);
    return all.where((surah) {
      if (_filter == _SurahFilter.makki && _madaniSurahs.contains(surah)) {
        return false;
      }
      if (_filter == _SurahFilter.madani && !_madaniSurahs.contains(surah)) {
        return false;
      }
      if (query.isEmpty) return true;
      final name = _normalize(mushafSurahNames(l10n)[surah - 1]);
      if (name.contains(query)) return true;
      final number = int.tryParse(query);
      if (number == null) return false;
      if (number == surah) return true;
      final start = kMushafSurahs[surah - 1].startPage;
      final end = surah < 114
          ? kMushafSurahs[surah].startPage - 1
          : AppConstants.totalMushafPages;
      return number >= start && number <= end;
    }).toList();
  }

  String _countText(AppLocalizations l10n, int count) {
    if (count == 0) return '';
    return l10n.surahCount(count);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surahs = _filteredSurahs;
    // The page the reader last stored, or page 1 (سورة الفاتحة) until the
    // user has read anything here — a real start, never an invented page.
    final currentPage = ref.watch(mushafReadingPositionProvider) ?? 1;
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
                  Text(
                    l10n.mushaf,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  // The three browsing sections. All of them are navigation
                  // only; none of them is a second reader.
                  SegTabs(
                    labels: <String>[
                      l10n.surahs,
                      l10n.mushafAjza,
                      l10n.mushafPages,
                      l10n.mushafBookmarksTab,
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
              child: _section == _BrowseSection.pages
                  ? _PagesGrid(
                      onTap: _openPage,
                      scrollController: widget.scrollController,
                    )
                  : ListView(
                      controller: widget.scrollController,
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
                        const SizedBox(height: 12),
                        _Entrance(
                          animation: _entrance,
                          interval: const Interval(0.15, 0.65),
                          child: _AjzaButton(
                            currentJuz: currentJuz,
                            onTap: () => _showJuzSheet(currentJuz),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _Entrance(
                          animation: _entrance,
                          interval: const Interval(0.3, 0.8),
                          child: _QuickToolsBar(
                            onBookmark: () => setState(
                              () => _section = _BrowseSection.bookmarks,
                            ),
                            onLastReading: () => _openPage(currentPage),
                            onSpecificPage: _showGoToSheet,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_section == _BrowseSection.ajza)
                          _JuzSection(currentJuz: currentJuz, onTap: _openJuz),
                        if (_section == _BrowseSection.bookmarks)
                          _BookmarksSection(onTap: _openPage),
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
                                  hintText: l10n.searchSurahOrPage,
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
                          if (surahs.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 24),
                              child: KhatwaEmptyState(
                                icon: LucideIcons.search,
                                title: l10n.search,
                                detail: l10n.noSearchResults,
                              ),
                            )
                          else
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
          ],
        ),
      ),
    );
  }

  Future<void> _showJuzSheet(int currentJuz) async {
    await showKhatwaModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: _line(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // HTML #juzSheet: book-open icon in pri + "الأجزاء",
                // sub "اختر جزءاً لفتح أول صفحة منه."
                Row(
                  children: <Widget>[
                    Icon(
                      LucideIcons.bookOpen,
                      size: 22,
                      color: _emeraldFor(context),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      l10n.ajza,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  // Sheet sub; the Ajza button hint l10n.juzHint is
                  // the longer "30 جزءاً — …" text.
                  l10n.juzSheetHint,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: _muted(context)),
                ),
                const SizedBox(height: 16),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    // HTML .juz-grid (final): gap 8.
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.95,
                  ),
                  itemCount: 30,
                  itemBuilder: (context, index) {
                    final juz = index + 1;
                    final isCurrent = juz == currentJuz;
                    final isDone = juz < currentJuz;
                    return _Pressable(
                      onTap: () {
                        Navigator.of(context).pop();
                        // HTML: openReaderPage("الجزء "+juz, start).
                        unawaited(_openPage(kMushafAjza[index].startPage));
                      },
                      borderRadius: BorderRadius.circular(16),
                      scale: 0.93, // HTML .juz-btn:active{transform:scale(.93)}
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: isCurrent
                              ? const LinearGradient(
                                  // HTML .juz-btn.current:
                                  // linear-gradient(150deg, #E7C26E,
                                  // var(--gold)).
                                  begin: Alignment(-0.5, -0.866),
                                  end: Alignment(0.5, 0.866),
                                  colors: <Color>[
                                    Color(0xFFE7C26E),
                                    KhatwaColors.gold,
                                  ],
                                )
                              : null,
                          color: isCurrent
                              ? null
                              : isDone
                              ? _soft(context)
                              : Theme.of(context).cardColor,
                          border: isCurrent || isDone
                              ? null
                              : Border.all(color: _line(context)),
                          // HTML .juz-btn (final): radius 16.
                          borderRadius: BorderRadius.circular(16),
                          // HTML .juz-btn.current has a shadow, but it
                          // must stay contained: the Juz grid spacing is
                          // 9px, so the shadow may extend at most ~8px
                          // (offset 2 + blur 6) and never reach the tile
                          // below it.
                          boxShadow: isCurrent
                              ? <BoxShadow>[
                                  const BoxShadow(
                                    color: Color.fromRGBO(192, 138, 46, 0.28),
                                    blurRadius: 6,
                                    offset: Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Text(
                              '$juz',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: isCurrent
                                    ? const Color(0xFF3D2C05)
                                    : isDone
                                    ? _emeraldFor(context)
                                    : null,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${l10n.page} ${kMushafAjza[index].startPage}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: isCurrent
                                    ? const Color(0xFF3D2C05)
                                          .withValues(alpha: 0.72)
                                    : _muted(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showGoToSheet() async {
    _goToPageController.clear();
    await showKhatwaModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              24 + MediaQuery.of(context).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: _line(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.goToPage,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  // HTML #gotoSheet .ssub.
                  l10n.goToPageHint,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: _muted(context)),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _goToPageController,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  // HTML .code-input: centred, 17px, letter-spacing 3.
                  style: const TextStyle(fontSize: 17, letterSpacing: 3),
                  onSubmitted: (_) => _confirmGoTo(context),
                  decoration: InputDecoration(
                    // HTML #gotoPage placeholder: "293".
                    hintText: '293',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                ),
                const SizedBox(height: 12),
                // HTML #gotoConfirm: .btn primary wide, min-height 54.
                // Flat emerald button, white text (dark: #07332B).
                SizedBox(
                  height: 54,
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => _confirmGoTo(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          Theme.of(context).brightness == Brightness.dark
                          ? KhatwaColors.emeraldDark
                          : KhatwaColors.emerald,
                      foregroundColor:
                          Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF07332B)
                          : Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(l10n.openPage),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _confirmGoTo(BuildContext sheetContext) {
    final page = int.tryParse(_goToPageController.text.trim());
    if (page == null || page < 1 || page > AppConstants.totalMushafPages) {
      // HTML: error toast "رقم صفحة غير صحيح" /
      // "اكتب رقم صفحة بين 1 و604." with the book icon.
      KhatwaToast.show(
        context,
        title: l10n.invalidPageTitle,
        detail: l10n.invalidPageDetail,
        type: ToastType.error,
        icon: LucideIcons.book,
      );
      return;
    }
    Navigator.of(sheetContext).pop();
    // HTML: openReaderPage("المصحف", page).
    unawaited(_openPage(page));
  }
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

/// Ajza entry button — same as the HTML: emerald gradient icon
/// tile, title + hint, gold "جزؤك الآن" chip, chevron.
class _AjzaButton extends StatelessWidget {
  const _AjzaButton({required this.currentJuz, required this.onTap});

  final int currentJuz;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      scale: 0.985, // HTML .ajza-btn:active{transform:scale(.985)}
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          border: Border.all(
            color: Theme.of(context).brightness == Brightness.dark
                ? KhatwaColors.darkLine
                : KhatwaColors.lightLine,
          ),
          borderRadius: BorderRadius.circular(22),
          // HTML .ajza-btn has a shadow, but it must stay contained:
          // the gap to the quick tools below is 10px, so the shadow
          // may extend at most ~10px (offset 2 + blur 8) and fade out
          // inside the gap instead of bleeding onto the buttons below.
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                gradient: LinearGradient(
                  // HTML .ajza-ic:
                  // linear-gradient(150deg, var(--pri), #0a3a33).
                  // In dark mode --pri is #4CC5A5, not the light emerald.
                  begin: const Alignment(-0.5, -0.866),
                  end: const Alignment(0.5, 0.866),
                  colors: <Color>[
                    if (Theme.of(context).brightness == Brightness.dark)
                      KhatwaColors.emeraldDark
                    else
                      KhatwaColors.emerald,
                    const Color(0xFF0A3A33),
                  ],
                ),
                // HTML .ajza-ic has a shadow, but it must stay inside
                // the card: the tile ends 16px above the card's bottom
                // edge, so the shadow may extend at most ~11px
                // (offset 3 + blur 8) and never pass the card edge.
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color:
                        (Theme.of(context).brightness == Brightness.dark
                                ? KhatwaColors.emeraldDark
                                : KhatwaColors.emerald)
                            .withValues(alpha: 0.20),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(
                LucideIcons.layoutGrid,
                size: 27,
                // Dark: the tile gradient starts bright #4CC5A5, so a
                // white icon on it is low-contrast; use #07332B there.
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF07332B)
                    : Colors.white,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.ajza,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    l10n.juzHint,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? KhatwaColors.darkMuted
                          : KhatwaColors.lightMuted,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                // HTML .ajza-now: gold-soft bg + gold text in light;
                // in dark the later palette rule switches it to a
                // soft bg with gold-2 text.
                color: Theme.of(context).brightness == Brightness.dark
                    ? KhatwaColors.darkSoft
                    : KhatwaColors.goldSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: <Widget>[
                  Text(
                    l10n.yourJuzNow,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? KhatwaColors.goldTextDark
                          : KhatwaColors.goldText,
                    ),
                  ),
                  Text(
                    '$currentJuz',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? KhatwaColors.goldTextDark
                          : KhatwaColors.goldText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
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
    );
  }
}

/// The three quick actions (العلامات / آخر قراءة / صفحة محددة) drawn
/// as ONE rounded container split into three equal-width segments,
/// joined edge-to-edge with thin 1px separators between them.
/// Only the outer container is rounded; each segment shares the
/// container's colour and has no border or radius of its own.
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      // Clips the segments (and their ripples) to the rounded
      // container; the segments themselves stay rectangular.
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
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
            _QuickSeparator(color: line),
            Expanded(
              child: _QuickToolSegment(
                icon: LucideIcons.clock,
                label: l10n.lastReading,
                onTap: onLastReading,
              ),
            ),
            _QuickSeparator(color: line),
            Expanded(
              child: _QuickToolSegment(
                icon: LucideIcons.search,
                label: l10n.specificPage,
                onTap: onSpecificPage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One segment of the joined [_QuickToolsBar]: icon over label,
/// tappable with the shared press/ripple feedback. It has no
/// border or radius of its own — the bar supplies both.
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
    return _Pressable(
      onTap: onTap,
      // The segment is rectangular; only the bar is rounded, so
      // the ripple stays inside its own segment and never spills
      // over the separators.
      borderRadius: BorderRadius.zero,
      scale: 0.96, // HTML .mtool:active{transform:scale(.96)}
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        alignment: Alignment.center,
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

/// Thin 1px separator drawn between two segments of the joined
/// quick-actions bar.
class _QuickSeparator extends StatelessWidget {
  const _QuickSeparator({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(width: 1, color: color);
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
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.15,
      ),
      itemCount: surahs.length,
      itemBuilder: (context, index) {
        final surah = surahs[index];
        final madani = _madaniSurahs.contains(surah);
        final startPage = kMushafSurahs[surah - 1].startPage;
        return _Pressable(
          onTap: () => onTap(surah),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.all(15),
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
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    _SurahOrnament(
                      number: surah,
                      size: 38,
                      numberColor: _emeraldFor(context),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? KhatwaColors.darkSoft
                            : KhatwaColors.lightSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        madani ? l10n.madani : l10n.makki,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _emeraldFor(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${l10n.surahNamePrefix} '
                  '${mushafSurahNames(l10n)[surah - 1]}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.ayahsCount(kMushafSurahs[surah - 1].ayahCount),
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? KhatwaColors.darkMuted
                        : KhatwaColors.lightMuted,
                  ),
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      '${l10n.juz} ${_juzOfPage(startPage)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? KhatwaColors.darkMuted
                            : KhatwaColors.lightMuted,
                      ),
                    ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SetLabel(l10n.mushafAjza),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            // Two columns on purpose: thirty cells in three cramped columns
            // left no room for the surah a juz begins with, which is the one
            // thing that makes a juz recognisable.
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 2.6,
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
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.76,
            ),
            itemCount: kMushafPageCount,
            itemBuilder: (context, index) => _PageThumb(
              page: index + 1,
              onTap: () => widget.onTap(index + 1),
            ),
          ),
        ),
      ],
    );
  }
}

/// The pages saved on this device, newest first.
///
/// The same list the reader's bookmark button writes to (device-local, shared
/// preferences), so a page saved while reading is one tap away from anywhere.
class _BookmarksSection extends ConsumerWidget {
  const _BookmarksSection({required this.onTap});

  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final pages = ref.watch(mushafBookmarksProvider).reversed.toList();
    if (pages.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
        child: Column(
          children: <Widget>[
            Icon(Lu.bookmark, size: 30, color: tokens.muted),
            const SizedBox(height: 10),
            Text(
              l10n.bookmarksEmpty,
              textAlign: TextAlign.center,
              style: KhatwaText.body(tokens.muted),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SetLabel(l10n.mushafBookmarksTab),
        const SizedBox(height: 10),
        for (final page in pages)
          _BookmarkRow(page: page, onTap: () => onTap(page)),
      ],
    );
  }
}

/// One saved page: its number, the surah it belongs to, and a way back to it.
class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({required this.page, required this.onTap});

  final int page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final name = mushafSurahNames(l10n)[mushafSurahOfPage(page) - 1];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _Pressable(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.line),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: <Widget>[
                Icon(Lu.bookMarked, size: 18, color: KhatwaColors.gold),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.mushafSurahName(name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.rowTitle(tokens.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.readerPageOf(l10n.page, page, kMushafPageCount),
                        style: KhatwaText.rowSub(tokens.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Lu.chevronLeft, size: 16, color: tokens.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One page thumbnail in the grid.
class _PageThumb extends ConsumerWidget {
  const _PageThumb({required this.page, required this.onTap});

  final int page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A cell that is built is a cell that is on screen, so asking for the page
    // here is exactly what "browsing warms the cache" means: lowest priority,
    // and it never pre-empts the page the user actually opens.
    ref.read(mushafDownloaderProvider).hint(<int>[
      page,
    ], priority: MushafDownloader.priorityVisible);
    final file = ref.watch(mushafPageFileProvider(page));
    final tokens = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget thumb = const SizedBox.expand();
    if (file != null) {
      thumb = Image.file(
        file,
        fit: BoxFit.contain,
        cacheWidth: 220,
        errorBuilder: (context, error, stackTrace) => const SizedBox.expand(),
      );
      if (isDark) {
        thumb = ColorFiltered(colorFilter: kMushafNightFilter, child: thumb);
      }
    }
    return _Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Column(
        children: <Widget>[
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(color: tokens.soft, child: thumb),
            ),
          ),
          const SizedBox(height: 4),
          Text('$page', style: KhatwaText.meta(tokens.muted)),
        ],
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

/// Surah title ("سورة" + name) for a mushaf page: the surah-name
/// prefix + the surah that page belongs to.
String _surahNameForPage(AppLocalizations l10n, int page) {
  final name = mushafSurahNames(l10n)[mushafSurahOfPage(page) - 1];
  return '${l10n.surahNamePrefix} $name';
}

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
