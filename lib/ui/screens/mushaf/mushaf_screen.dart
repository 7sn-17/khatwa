import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_page_provider.dart';
import 'package:khatwa/ui/placeholder/placeholder_data.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/khatwa_search_field.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Mushaf tab — rebuilt from the approved HTML prototype.
///
/// Structure kept from the HTML (same order, same identity):
/// hero "تابع من حيث وقفت" with progress ring, Ajza entry button,
/// three quick tools (العلامات / آخر قراءة / صفحة محددة), surah
/// section with grid/list toggle, search and مكية/مدنية filter,
/// surah grid cards and list rows. Tapping a surah, a Juz or a
/// bookmark opens [MushafReaderPage], which renders the real QCF
/// page text with that page's own font when the font is bundled:
/// the dev build ships the first pages, and a page whose font is
/// missing shows the "not bundled" placeholder instead of ever
/// falling back to a system font.
///
/// Polishes over the HTML: full 114-surah list (the HTML dummy had
/// only 9 named surahs), a working مكية/مدنية filter, a clear
/// "114 سورة" count, a search clear button, native press/ripple
/// feedback, an animated hero ring, staggered entrance, animated
/// grid/list switch, and a full-screen reader whose chrome hides
/// itself after a few seconds like the HTML reader.
///
/// Surah names, revelation type and ayah counts below are the
/// standard Madani mushaf metadata (names only — no Quran text).
// TODO(provider): wire the hero, bookmarks and go-to-page to the repo's
/// mushaf providers and drop the demo values.
class MushafScreen extends StatefulWidget {
  const MushafScreen({super.key, required this.scrollController});

  /// Drives the surah list's scroll position, shared with the shell.
  final ScrollController scrollController;

  @override
  State<MushafScreen> createState() => _MushafScreenState();
}

enum _SurahFilter { all, makki, madani }

/// Demo bookmarks, kept in memory only until the repo's bookmarks
/// provider exists. Seeded like the HTML prototype: سورة الكهف
/// (page 293) and سورة الملك (page 562).
// TODO(provider): replace with the provider.
final Set<int> _savedBookmarks = <int>{293, 562};

/// Demo reading position (DEMO ONLY): the last page the reader was
/// on. Seeded from the demo group; the reader writes back on open
/// and on every page turn, so the hero ("تابع من حيث وقفت") updates
/// when the reader closes. TODO(provider): replace with the repo's
/// reading-position provider.
class MushafReadingPosition {
  MushafReadingPosition._();

  static int _page = PlaceholderData.groupA.currentPage;

  /// The 1-based page the reader is on.
  static int get page => _page;

  /// Sets the reading position, clamped to a real page.
  static set page(int value) {
    _page = value.clamp(1, AppConstants.totalMushafPages);
  }
}

class _MushafScreenState extends State<MushafScreen>
    with SingleTickerProviderStateMixin {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  bool _grid = true;
  String _query = '';
  _SurahFilter _filter = _SurahFilter.all;
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _goToPageController = TextEditingController();
  late final AnimationController _entrance;

  // DEMO: the user's current page — the last page the reader was
  // on (see [MushafReadingPosition]); the reader writes back here,
  // so the hero follows it. TODO(provider): wire to the repo's
  // reading-position provider.
  int get _currentPage => MushafReadingPosition.page;

  int get _currentJuz => _juzOfPage(_currentPage);

  int get _currentSurah => _surahForPage(_currentPage);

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

  Future<void> _openPage(int page, {String? title}) async {
    final clamped = page.clamp(1, AppConstants.totalMushafPages);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MushafReaderPage(page: clamped, title: title),
      ),
    );
    // The reader wrote the last page back to [MushafReadingPosition]
    // — refresh the hero ("تابع من حيث وقفت") on return.
    if (mounted) setState(() {});
  }

  void _openWirdToday() {
    final l10n = AppLocalizations.of(context);
    // HTML: "ورد اليوم" opens the reader for the current group; if the
    // user is in no group at all, it shows the info toast "لا ورد بعد"
    // and switches to the Today tab (the tab switch needs AppShell
    // wiring — flagged to the parent; the toast lives here).
    if (PlaceholderData.groups.isEmpty) {
      KhatwaToast.show(
        context,
        title: l10n.noWirdYet,
        detail: l10n.noWirdYetHint,
        // HTML: the no-wird toast carries the users icon.
        icon: LucideIcons.users,
      );
      return;
    }
    final wird = PlaceholderData.today();
    unawaited(_openPage(wird.fromPage, title: wird.surahName));
  }

  void _openSurah(int surah) {
    unawaited(
      _openPage(
        _surahStartPages[surah - 1],
        title:
            '${AppLocalizations.of(context).surahNamePrefix} '
            '${_surahNames(l10n)[surah - 1]}',
      ),
    );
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
      if (_normalize(_surahNames(l10n)[surah - 1]).contains(query)) return true;
      final number = int.tryParse(query);
      if (number == null) return false;
      if (number == surah) return true;
      final start = _surahStartPages[surah - 1];
      final end = surah < 114
          ? _surahStartPages[surah] - 1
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
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: <Widget>[
                  Text(
                    l10n.mushaf,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: widget.scrollController,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: <Widget>[
                  _Entrance(
                    animation: _entrance,
                    interval: const Interval(0, 0.5),
                    child: _HeroCard(
                      currentPage: _currentPage,
                      currentJuz: _currentJuz,
                      surahName:
                          '${l10n.surahNamePrefix} '
                          '${_surahNames(l10n)[_currentSurah - 1]}',
                      onContinue: () => _openPage(_currentPage),
                      onWirdToday: _openWirdToday,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Entrance(
                    animation: _entrance,
                    interval: const Interval(0.15, 0.65),
                    child: _AjzaButton(
                      currentJuz: _currentJuz,
                      onTap: _showJuzSheet,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _Entrance(
                    animation: _entrance,
                    interval: const Interval(0.3, 0.8),
                    child: _QuickToolsBar(
                      onBookmark: _showBookmarksSheet,
                      onLastReading: () => _openPage(_currentPage),
                      onSpecificPage: _showGoToSheet,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _Entrance(
                    animation: _entrance,
                    interval: const Interval(0.45, 1),
                    child: Column(
                      children: <Widget>[
                        _SurahHead(
                          countText: _countText(l10n, surahs.length),
                          grid: _grid,
                          onToggleGrid: (grid) => setState(() => _grid = grid),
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
                          onChanged: (value) => setState(() => _query = value),
                          borderRadius: 16,
                          showClearButton: true,
                        ),
                        const SizedBox(height: 10),
                        SegTabs(
                          labels: <String>[l10n.all, l10n.makki, l10n.madani],
                          index: _SurahFilter.values.indexOf(_filter),
                          onChanged: (i) =>
                              setState(() => _filter = _SurahFilter.values[i]),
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
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: AnimatedBuilder(
                          animation: animation,
                          builder: (context, inner) => Transform.translate(
                            offset: Offset(0, 6 * (1 - animation.value)),
                            child: Transform.scale(
                              scale: 0.985 + 0.015 * animation.value,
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
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showJuzSheet() async {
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
                    final isCurrent = juz == _currentJuz;
                    final isDone = juz < _currentJuz;
                    return _Pressable(
                      onTap: () {
                        Navigator.of(context).pop();
                        // HTML: openReaderPage("الجزء "+juz, start).
                        unawaited(
                          _openPage(
                            _juzStartPages[index],
                            title: '${l10n.juz} $juz',
                          ),
                        );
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
                              '${l10n.page} ${_juzStartPages[index]}',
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

  Future<void> _showBookmarksSheet() async {
    await showKhatwaModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        final marks = _savedBookmarks.toList()..sort();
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
                // HTML #bookmarksSheet: gold bookmark icon + "العلامات".
                Row(
                  children: <Widget>[
                    const Icon(
                      LucideIcons.bookmark,
                      size: 22,
                      color: KhatwaColors.gold,
                    ),
                    const SizedBox(width: 9),
                    Text(
                      l10n.marks,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (marks.isEmpty)
                  // HTML: plain centred note (no icon/title card).
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 22,
                      horizontal: 10,
                    ),
                    child: Text(
                      l10n.noBookmarksHint,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.9,
                        color: _muted(context),
                      ),
                    ),
                  )
                else
                  ...marks.map(
                    (page) => _Pressable(
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(_openPage(page));
                      },
                      borderRadius: BorderRadius.circular(13),
                      child: Container(
                        // HTML .bookmark-row: bottom border between rows.
                        decoration: BoxDecoration(
                          border: page == marks.last
                              ? null
                              : Border(
                                  bottom: BorderSide(color: _line(context)),
                                ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  // HTML .bookmark-row .sic: gold-soft
                                  // bg + gold text (dark: gold-soft-dark
                                  // bg + gold-2 text).
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? KhatwaColors.goldSoftDark
                                      : KhatwaColors.goldSoft,
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: Icon(
                                  LucideIcons.bookmark,
                                  // HTML .sic .m: 22px.
                                  size: 22,
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? KhatwaColors.goldTextDark
                                      : KhatwaColors.goldText,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      _surahNameForPage(l10n, page),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${l10n.page} $page • '
                                      '${l10n.juz} ${_juzOfPage(page)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: _muted(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                LucideIcons.chevronLeft,
                                size: 18,
                                color: _muted(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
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
    unawaited(_openPage(page, title: AppLocalizations.of(context).mushaf));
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
        final startPage = _surahStartPages[surah - 1];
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
                  '${l10n.surahNamePrefix} ${_surahNames(l10n)[surah - 1]}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.ayahsCount(_surahAyahs[surah - 1]),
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
          final startPage = _surahStartPages[surah - 1];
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
                            '${_surahNames(l10n)[surah - 1]}',
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$origin • '
                            '${l10n.ayahsCount(_surahAyahs[surah - 1])} • '
                            '${l10n.juz} ${_juzOfPage(startPage)}',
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

/// Full-screen mushaf reader, like the HTML reader.
///
/// Draws the real QCF text of each page with that page's own font
/// (`QCF_P<page>`, loaded at runtime once and cached). The chrome
/// (top bar + bottom navigation) hides itself a few seconds after
/// opening and comes back on tap; pages change with a slide
/// animation and the bookmark button pops when toggled. "اقرأ
/// الآن" from Today opens this page with the assigned wird page.
class MushafReaderPage extends ConsumerStatefulWidget {
  const MushafReaderPage({super.key, required this.page, this.title});

  /// The 1-based page to open.
  final int page;

  /// Optional title shown in the top chrome; derived from the page
  /// when omitted.
  final String? title;

  @override
  ConsumerState<MushafReaderPage> createState() => _MushafReaderPageState();
}

class _MushafReaderPageState extends ConsumerState<MushafReaderPage> {
  late int _page;
  late String _title;
  bool _chromeVisible = true;
  bool _forward = true;
  Timer? _hideTimer;
  double _dragDx = 0;

  /// Reader-local night mode (HTML #readerTheme toggles the app
  /// theme; the reader has no access to the app ThemeModeNotifier
  /// from here, so the toggle switches the reader page itself
  /// between the HTML light/dark reader backgrounds #fdfbf3 /
  /// #0b110d. TODO(provider): pass the app ThemeModeNotifier in through
  /// MushafScreen (AppShell owns it) to toggle the whole app.
  ///
  /// The page still starts on the app's brightness (see
  /// didChangeDependencies): in dark mode the reader must not
  /// open on the blinding light parchment.
  bool _readerDark = false;

  void _toggleReaderTheme() {
    setState(() => _readerDark = !_readerDark);
    _scheduleHide();
  }

  @override
  void initState() {
    super.initState();
    _page = widget.page.clamp(1, AppConstants.totalMushafPages);
    // The reader opens ON this page: it becomes the current reading
    // position, so the mushaf hero follows it on return.
    MushafReadingPosition.page = _page;
    // TODO(provider): keep the screen awake while reading — add wakelock_plus
    // to the real repo's pubspec and enable it here on open (disable
    // on dispose). No new dependency is added in this UI package.
    _scheduleHide();
  }

  // The default title needs AppLocalizations, an inherited widget
  // that cannot be read in initState — resolve it here instead.
  bool _titleReady = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_titleReady) {
      _title = widget.title ?? _defaultTitle(_page);
      _titleReady = true;
      // Start on the app's brightness, so dark mode opens the
      // dark reader page instead of the light parchment. The
      // in-reader toggle still flips it afterwards.
      _readerDark = Theme.of(context).brightness == Brightness.dark;
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  String _defaultTitle(int page) {
    final l10n = AppLocalizations.of(context);
    return '${l10n.surahNamePrefix} '
        '${_surahNames(l10n)[_surahForPage(page) - 1]}';
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted) setState(() => _chromeVisible = false);
    });
  }

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) _scheduleHide();
  }

  void _move(int delta) {
    final next = (_page + delta).clamp(1, AppConstants.totalMushafPages);
    if (next == _page) return;
    setState(() {
      _forward = delta > 0;
      _page = next;
      // HTML paintReader keeps the reader title unchanged on a
      // page turn (only the page number / juz change).
    });
    // Write the new page back, so the mushaf hero follows it.
    MushafReadingPosition.page = _page;
    _scheduleHide();
  }

  void _toggleBookmark() {
    final l10n = AppLocalizations.of(context);
    setState(() {
      if (_savedBookmarks.contains(_page)) {
        _savedBookmarks.remove(_page);
        // HTML: warn toast "أُزيلت العلامة" with the bookmark icon.
        KhatwaToast.show(
          context,
          title: l10n.bookmarkRemovedTitle,
          detail: l10n.bookmarkRemovedDetail(_page),
          type: ToastType.warning,
          icon: LucideIcons.bookmark,
        );
      } else {
        _savedBookmarks.add(_page);
        // HTML: gold toast "حُفظت العلامة" with the bookmark icon.
        KhatwaToast.show(
          context,
          title: l10n.bookmarkSavedTitle,
          detail: l10n.bookmarkSavedDetail(_page),
          type: ToastType.gold,
          icon: LucideIcons.bookmark,
        );
      }
    });
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bookmarked = _savedBookmarks.contains(_page);
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    // Chrome ink adapts to the page instead of using a scrim: dark
    // text/icons on the light parchment (#fdfbf3), light ones on the
    // dark page (#0b110d). No gradient, no shadow.
    final onPage = _readerDark
        ? const Color(0xFFE8EFE9)
        : const Color(0xFF16241C);
    final onPageMuted = _readerDark
        ? const Color(0xFFA9BCAF)
        : const Color(0xFF5D6E63);
    return KhatwaBackScope(
      child: Scaffold(
        backgroundColor: _readerDark
            ? const Color(0xFF0B110D)
            : const Color(0xFFFDFBF3),
        body: GestureDetector(
          onTap: _toggleChrome,
          // HTML: swipe the page to turn it (past 55px): swipe left
          // (dx<0) goes to the next page, swipe right to the previous.
          onHorizontalDragUpdate: (details) {
            _dragDx += details.delta.dx;
          },
          onHorizontalDragEnd: (_) {
            if (_dragDx.abs() >= 55) _move(_dragDx < 0 ? 1 : -1);
            _dragDx = 0;
          },
          behavior: HitTestBehavior.opaque,
          child: Stack(
            children: <Widget>[
              // The real page — QCF text in this page's own font,
              // flipped in on a page turn.
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  switchInCurve: const Cubic(0.16, 1, 0.3, 1),
                  switchOutCurve: const Cubic(0.16, 1, 0.3, 1),
                  transitionBuilder: (child, animation) {
                    // HTML .flipNext/.flipPrev (.38s): from
                    // opacity .25, translateX ±34px, rotateY ∓7deg.
                    final t = animation.value;
                    final dir = _forward ? 1 : -1;
                    return Opacity(
                      opacity: 0.25 + 0.75 * t,
                      child: Transform(
                        transform: Matrix4.identity()
                          ..translateByDouble((1 - t) * 34 * dir, 0, 0, 1)
                          ..rotateY((1 - t) * -7 * dir * 0.0174533),
                        alignment: Alignment.center,
                        child: child,
                      ),
                    );
                  },
                  child: _QcfPageView(
                    key: ValueKey<int>(_page),
                    page: _page,
                    dark: _readerDark,
                  ),
                ),
              ),
              // Top chrome — no scrim: the ink follows the page, and
              // it hides with opacity 0 + translateY(-12px).
              _ReaderChrome(
                visible: _chromeVisible,
                top: true,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(18, 16 + topPad, 18, 26),
                  child: Row(
                    children: <Widget>[
                      _ChromeButton(
                        icon: LucideIcons.chevronRight,
                        dark: _readerDark,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              _title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                height: 1.4,
                                fontWeight: FontWeight.w700,
                                color: onPage,
                              ),
                            ),
                            Text(
                              '${l10n.page} $_page • '
                              '${l10n.juz} ${_juzOfPage(_page)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: onPageMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _ChromeButton(
                        icon: LucideIcons.bookmark,
                        // HTML .chrome-btn.bookmarked: gold fill, dark
                        // text (#3d2c05), bookmark filled at .35.
                        dark: _readerDark,
                        filledGold: bookmarked,
                        onPressed: _toggleBookmark,
                      ),
                      const SizedBox(width: 10),
                      _ChromeButton(
                        icon: _readerDark ? LucideIcons.moon : LucideIcons.sun,
                        dark: _readerDark,
                        onPressed: _toggleReaderTheme,
                      ),
                    ],
                  ),
                ),
              ),
              // Bottom chrome — no scrim: 50px round nav buttons,
              // page/juz in the middle, 5px gold progress bar.
              _ReaderChrome(
                visible: _chromeVisible,
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 30, 16, 14 + bottomPad),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          _ChromeButton(
                            icon: LucideIcons.chevronRight,
                            dark: _readerDark,
                            onPressed: () => _move(-1),
                            size: 50,
                            enabled: _page > 1,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  // HTML reader mid: "الصفحة X من 604".
                                  l10n.readerPageOf(
                                    l10n.page,
                                    _page,
                                    AppConstants.totalMushafPages,
                                  ),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: onPage,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  '${l10n.juz} ${_juzOfPage(_page)}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: onPageMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          _ChromeButton(
                            icon: LucideIcons.chevronLeft,
                            dark: _readerDark,
                            onPressed: () => _move(1),
                            size: 50,
                            enabled: _page < AppConstants.totalMushafPages,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: SizedBox(
                          height: 5,
                          child: Stack(
                            children: <Widget>[
                              Container(
                                color: onPageMuted.withValues(alpha: 0.35),
                              ),
                              FractionallySizedBox(
                                widthFactor:
                                    _page / AppConstants.totalMushafPages,
                                alignment: AlignmentDirectional.centerStart,
                                child: Container(
                                  color: const Color(0xFFE7C26E),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Marker pill (HTML `.reader-marker`): "الصفحة X" at
              // the bottom centre, visible only while the chrome is
              // hidden (HTML `.reader.show-chrome .reader-marker`
              // fades it out and lifts it to 118px).
              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                bottom: _chromeVisible ? 118 + bottomPad : 20 + bottomPad,
                left: 0,
                right: 0,
                child: AnimatedOpacity(
                  opacity: _chromeVisible ? 0.0 : 1.0,
                  duration: const Duration(milliseconds: 300),
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _readerDark
                              ? const Color.fromRGBO(76, 197, 165, 0.12)
                              : const Color.fromRGBO(14, 90, 79, 0.10),
                          border: Border.all(
                            color: KhatwaColors.gold.withValues(alpha: 0.55),
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${l10n.page} $_page',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: _readerDark
                                ? const Color(0xFF4CC5A5)
                                : const Color(0xFF0E5A4F),
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The page fonts registered at runtime in this process, so each QCF
/// page font loads once even as the reader pages back and forth.
final Set<String> _loadedQcfFamilies = <String>{};

/// The reader's page body: the real QCF text of one mushaf page.
///
/// The page font is not declared in the pubspec as a family (only the
/// `assets/fonts/qcf/` folder is an asset), so it is loaded at runtime
/// once per page and cached. Until it is ready — or when the page is
/// not bundled (dev builds ship the first pages only) — the page shows
/// the "font not bundled" placeholder: mushaf text is never drawn with
/// a system font.
class _QcfPageView extends ConsumerStatefulWidget {
  const _QcfPageView({required this.page, required this.dark, super.key});

  /// The 1-based mushaf page to draw.
  final int page;

  /// Whether the reader page is in its dark theme.
  final bool dark;

  @override
  ConsumerState<_QcfPageView> createState() => _QcfPageViewState();
}

class _QcfPageViewState extends ConsumerState<_QcfPageView> {
  late Future<bool> _fontReady;

  @override
  void initState() {
    super.initState();
    _fontReady = _loadFont(widget.page);
  }

  @override
  void didUpdateWidget(covariant _QcfPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      _fontReady = _loadFont(widget.page);
    }
  }

  /// The runtime family name of [page]'s QCF font.
  static String _family(int page) => 'QCF_P$page';

  /// The bundled asset path of [page]'s font (page 1 → `QCF2001.ttf`).
  static String _asset(int page) =>
      'assets/fonts/qcf/QCF2${page.toString().padLeft(3, '0')}.ttf';

  /// Registers [page]'s font family once, returning false when the
  /// font is not bundled in this build.
  Future<bool> _loadFont(int page) async {
    final family = _family(page);
    if (_loadedQcfFamilies.contains(family)) return true;
    try {
      final loader = FontLoader(family)..addFont(rootBundle.load(_asset(page)));
      await loader.load();
      _loadedQcfFamilies.add(family);
      return true;
    } on Object {
      // The page is not bundled (dev build): report it instead of
      // ever drawing QCF glyphs with a system font.
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(mushafPageProvider(widget.page));
    return FutureBuilder<bool>(
      future: _fontReady,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        if (!(snapshot.data ?? false)) {
          return _PageNotBundled(dark: widget.dark);
        }
        return page.when(
          data: (data) => _pageContent(context, data),
          loading: () => const SizedBox.shrink(),
          error: (error, stack) => _PageNotBundled(dark: widget.dark),
        );
      },
    );
  }

  /// The scrollable QCF text block, plus the Basmala when the page
  /// opens a surah.
  Widget _pageContent(BuildContext context, MushafPage page) {
    final dark = widget.dark;
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final ink = dark ? const Color(0xFFE8EFE9) : const Color(0xFF16241C);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 104 + topPad, 22, 150 + bottomPad),
      child: Column(
        children: <Widget>[
          if (page.showsBasmala)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Image.asset(
                'assets/images/mushaf/basmala.png',
                height: 54,
                fit: BoxFit.contain,
                // The PNG is black: recolor it to the page ink so it
                // stays visible on the dark page too.
                color: ink,
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
            ),
          Text(
            page.verses.map((verse) => verse.qcf).join(' '),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: _family(page.page),
              fontSize: 30,
              height: 1.9,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// The reader's "page not bundled" placeholder: shown when a page's
/// QCF font is unavailable (dev builds ship the first pages only), so
/// mushaf text is never drawn with a system font.
class _PageNotBundled extends StatelessWidget {
  const _PageNotBundled({required this.dark});

  /// Whether the reader page is in its dark theme.
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ink = dark ? const Color(0xFFE8EFE9) : const Color(0xFF16241C);
    final muted = dark ? const Color(0xFFA9BCAF) : const Color(0xFF5D6E63);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(LucideIcons.bookOpen, size: 40, color: muted),
            const SizedBox(height: 14),
            Text(
              l10n.mushafFontMissing,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.8, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reader chrome wrapper (HTML `.reader-chrome`): fades + slides
/// out of view when hidden (.3s) and stops intercepting taps
/// (HTML `pointer-events:none` when hidden).
class _ReaderChrome extends StatelessWidget {
  const _ReaderChrome({
    required this.visible,
    required this.top,
    required this.child,
  });

  final bool visible;
  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top ? 0 : null,
      bottom: top ? null : 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 300),
          child: AnimatedSlide(
            offset: visible
                ? Offset.zero
                : Offset(0, top ? -12 / 100 : 12 / 100),
            duration: const Duration(milliseconds: 300),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Round translucent chrome button (HTML `.chrome-btn`): 44px
/// (50px in the bottom nav). The fill is a contrast-appropriate
/// translucent wash — dark over the light page, white over the dark
/// page — with no shadow or blur; disabled at 35% opacity. A
/// bookmarked button is gold-filled with dark text (HTML
/// `.bookmarked`).
class _ChromeButton extends StatelessWidget {
  const _ChromeButton({
    required this.icon,
    required this.onPressed,
    required this.dark,
    this.size = 44,
    this.enabled = true,
    this.filledGold = false,
  });

  final IconData icon;
  final VoidCallback onPressed;

  /// Whether the page behind the button is dark, so the fill and the
  /// icon stay legible on either the parchment or the dark page.
  final bool dark;
  final double size;
  final bool enabled;
  final bool filledGold;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.35,
      child: SizedBox(
        width: size,
        height: size,
        child: Material(
          color: filledGold
              ? KhatwaColors.gold
              : (dark ? Colors.white : Colors.black).withValues(
                  alpha: dark ? 0.16 : 0.08,
                ),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            child: Icon(
              icon,
              size: 22,
              color: filledGold
                  ? const Color(0xFF3D2C05)
                  : (dark ? Colors.white : const Color(0xFF16241C)),
            ),
          ),
        ),
      ),
    );
  }
}

Color _emeraldFor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? KhatwaColors.emeraldDark
    : KhatwaColors.emerald;

int _juzOfPage(int page) {
  var juz = 1;
  for (var i = 0; i < _juzStartPages.length; i++) {
    if (page >= _juzStartPages[i]) juz = i + 1;
  }
  return juz;
}

int _surahForPage(int page) {
  var surah = 1;
  for (var i = 0; i < _surahStartPages.length; i++) {
    if (page >= _surahStartPages[i]) surah = i + 1;
  }
  return surah;
}

/// Surah title ("سورة" + name) for a mushaf page: the surah-name
/// prefix + the surah that page belongs to.
String _surahNameForPage(AppLocalizations l10n, int page) {
  final surah = _surahForPage(page);
  return '${l10n.surahNamePrefix} ${_surahNames(l10n)[surah - 1]}';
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

/// Surah names in order (1–114). Names only — no Quran text.
List<String> _surahNames(AppLocalizations l10n) => <String>[
  l10n.firstSurahLabel,
  l10n.mushafAlbqra,
  l10n.mushafAlAmran,
  l10n.mushafAlnsa,
  l10n.mushafAlmayda,
  l10n.mushafAlanaam,
  l10n.mushafAlaaraf,
  l10n.mushafAlanfal,
  l10n.mushafAltwba,
  l10n.mushafYwns,
  l10n.mushafHwd,
  l10n.mushafYwsf,
  l10n.mushafAlrad,
  l10n.mushafAbrahym,
  l10n.mushafAlhjr,
  l10n.mushafAlnhl,
  l10n.mushafAlasra,
  l10n.mushafAlkhf,
  l10n.mushafMrym,
  l10n.mushafTh,
  l10n.mushafAlanbya,
  l10n.mushafAlhj,
  l10n.mushafAlmwmnwn,
  l10n.mushafAlnwr,
  l10n.mushafAlfrqan,
  l10n.mushafAlshara,
  l10n.mushafAlnml,
  l10n.mushafAlqss,
  l10n.mushafAlankbwt,
  l10n.mushafAlrwm,
  l10n.mushafLqman,
  l10n.mushafAlsjda,
  l10n.mushafAlahzab,
  l10n.mushafSba,
  l10n.mushafFatr,
  l10n.mushafYs,
  l10n.mushafAlsafat,
  l10n.mushafS,
  l10n.mushafAlzmr,
  l10n.mushafGhafr,
  l10n.mushafFslt,
  l10n.mushafAlshwra,
  l10n.mushafAlzkhrf,
  l10n.mushafAldkhan,
  l10n.mushafAljathya,
  l10n.mushafAlahqaf,
  l10n.mushafMhmd,
  l10n.mushafAlfth,
  l10n.mushafAlhjrat,
  l10n.mushafQ,
  l10n.mushafAldharyat,
  l10n.mushafAltwr,
  l10n.mushafAlnjm,
  l10n.mushafAlqmr,
  l10n.mushafAlrhmn,
  l10n.mushafAlwaqaa,
  l10n.mushafAlhdyd,
  l10n.mushafAlmjadla,
  l10n.mushafAlhshr,
  l10n.mushafAlmmthna,
  l10n.mushafAlsf,
  l10n.friday,
  l10n.mushafAlmnafqwn,
  l10n.mushafAltghabn,
  l10n.mushafAltlaq,
  l10n.mushafAlthrym,
  l10n.mushafAlmlk,
  l10n.mushafAlqlm,
  l10n.mushafAlhaqa,
  l10n.mushafAlmaarj,
  l10n.mushafNwh,
  l10n.mushafAljn,
  l10n.mushafAlmzml,
  l10n.mushafAlmdthr,
  l10n.mushafAlqyama,
  l10n.mushafAlansan,
  l10n.mushafAlmrslat,
  l10n.mushafAlnba,
  l10n.mushafAlnazaat,
  l10n.mushafAbs,
  l10n.mushafAltkwyr,
  l10n.mushafAlanftar,
  l10n.mushafAlmtffyn,
  l10n.mushafAlanshqaq,
  l10n.mushafAlbrwj,
  l10n.mushafAltarq,
  l10n.mushafAlaala,
  l10n.mushafAlghashya,
  l10n.mushafAlfjr,
  l10n.mushafAlbld,
  l10n.mushafAlshms,
  l10n.mushafAllyl,
  l10n.mushafAldha,
  l10n.mushafAlshrh,
  l10n.mushafAltyn,
  l10n.mushafAlalq,
  l10n.mushafAlqdr,
  l10n.mushafAlbyna,
  l10n.mushafAlzlzla,
  l10n.mushafAlaadyat,
  l10n.mushafAlqaraa,
  l10n.mushafAltkathr,
  l10n.mushafAlasr,
  l10n.mushafAlhmza,
  l10n.mushafAlfyl,
  l10n.mushafQrysh,
  l10n.mushafAlmaawn,
  l10n.mushafAlkwthr,
  l10n.mushafAlkafrwn,
  l10n.mushafAlnsr,
  l10n.mushafAlmsd,
  l10n.mushafAlakhlas,
  l10n.mushafAlflq,
  l10n.lastSurahLabel,
];

/// Ayah counts per surah (1–114), standard Kufi count.
const List<int> _surahAyahs = <int>[
  7,
  286,
  200,
  176,
  120,
  165,
  206,
  75,
  129,
  109,
  123,
  111,
  43,
  52,
  99,
  128,
  111,
  110,
  98,
  135,
  112,
  78,
  118,
  64,
  77,
  227,
  93,
  88,
  69,
  60,
  34,
  30,
  73,
  54,
  45,
  83,
  182,
  88,
  75,
  85,
  54,
  53,
  89,
  59,
  37,
  35,
  38,
  29,
  18,
  45,
  60,
  49,
  62,
  55,
  78,
  96,
  29,
  22,
  24,
  13,
  14,
  11,
  11,
  18,
  12,
  12,
  30,
  52,
  52,
  44,
  28,
  28,
  20,
  56,
  40,
  31,
  50,
  40,
  46,
  42,
  29,
  19,
  36,
  25,
  22,
  17,
  19,
  26,
  30,
  20,
  15,
  21,
  11,
  8,
  8,
  19,
  5,
  8,
  8,
  11,
  11,
  8,
  3,
  9,
  5,
  4,
  7,
  3,
  6,
  3,
  5,
  4,
  5,
  6,
];

/// Start page of each surah (1-114) in the standard Madani mushaf.
const List<int> _surahStartPages = <int>[
  1,
  2,
  50,
  77,
  106,
  128,
  151,
  177,
  187,
  208,
  221,
  235,
  249,
  255,
  262,
  267,
  282,
  293,
  305,
  312,
  322,
  332,
  342,
  350,
  359,
  367,
  377,
  385,
  396,
  404,
  411,
  415,
  418,
  428,
  434,
  440,
  446,
  453,
  458,
  467,
  477,
  483,
  489,
  496,
  499,
  502,
  507,
  511,
  515,
  518,
  520,
  523,
  526,
  528,
  531,
  534,
  537,
  542,
  545,
  549,
  551,
  553,
  554,
  556,
  558,
  560,
  562,
  564,
  566,
  568,
  570,
  571,
  574,
  575,
  577,
  578,
  580,
  582,
  583,
  585,
  586,
  587,
  587,
  589,
  590,
  591,
  591,
  592,
  593,
  594,
  595,
  595,
  596,
  596,
  597,
  597,
  598,
  598,
  599,
  599,
  600,
  600,
  601,
  601,
  601,
  602,
  602,
  602,
  603,
  603,
  603,
  604,
  604,
  604,
];

/// Start page of each Juz (1-30) in the standard Madani mushaf.
const List<int> _juzStartPages = <int>[
  1,
  22,
  42,
  62,
  82,
  102,
  121,
  142,
  162,
  182,
  201,
  222,
  242,
  262,
  282,
  302,
  322,
  342,
  362,
  382,
  402,
  422,
  442,
  462,
  482,
  502,
  522,
  542,
  562,
  582,
];
