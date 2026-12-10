import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/group_event.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/khatwa_search_field.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// How many events one "load more" reveals — HTML `GLOG_PAGE`.
const int _pageSize = 8;

/// One log event as the sheet reads it: the sentence, an optional sub-line, the
/// Damascus clock chip, the icon key [_styleForType] maps, and the day header
/// it belongs under.
typedef _LogRowData = ({
  String title,
  String sub,
  String time,
  String type,
  String day,
});

/// One recorded event as one readable row.
///
/// The server already resolved both names and the Damascus day and clock, so
/// this is pure presentation: no lookup table, no device clock — and **no demo
/// data**, because every row is a trigger that really fired.
_LogRowData _rowFor(
  GroupEvent event,
  AppLocalizations l10n, {
  required String groupName,
}) {
  final (title, sub, type) = _sentence(event, l10n, event.person, groupName);
  return (
    title: title,
    sub: sub,
    time: _clockLabel(event.clock, l10n),
    type: type,
    day: _dayHeader(event, l10n),
  );
}

/// The Arabic sentence for one `kind`, and the style key the sheet maps.
///
/// Every kind the triggers write has copy. An unknown kind — an event a newer
/// server records that this build predates — says so plainly rather than
/// vanishing: hiding a real event would be worse than a generic line.
(String, String, String) _sentence(
  GroupEvent event,
  AppLocalizations l10n,
  String name,
  String groupName,
) {
  switch (event.kind) {
    case 'member_joined':
      return (l10n.logJoinedGroup(name), '', 'join');
    case 'member_left':
      return (l10n.logLeftGroup(name), '', 'leave');
    case 'member_kicked':
      return (l10n.logMemberKicked(name), '', 'remove');
    case 'member_banned':
      return (l10n.logMemberBanned(name), '', 'remove');
    case 'member_unbanned':
      return (l10n.logMemberUnbanned(name), '', 'join');
    case 'admin_transfer':
      return (l10n.logAdminTransferred(name), '', 'admin');
    case 'group_renamed':
      return (l10n.logGroupRenamed(event.text('to') ?? ''), '', 'edit');
    case 'pages_changed':
      return (l10n.logPagesChanged(event.number('to') ?? 0), '', 'edit');
    case 'privacy_changed':
      return (l10n.logPrivacyChanged(), '', 'edit');
    case 'code_regenerated':
      return (l10n.logCodeRegenerated(), '', 'edit');
    case 'group_settings':
      return (l10n.logSettingsChanged(), '', 'settings');
    case 'group_ended':
      return (l10n.logGroupEnded(), '', 'edit');
    case 'freeze_used':
      return (l10n.logFreezeActivated(name), '', 'freeze');
    case 'bid_placed':
      return (
        l10n.logBidPlaced(name, event.number('pages') ?? 0),
        l10n.logBidPlacedSub(groupName),
        'bid',
      );
    case 'bid_cancelled':
      return (
        l10n.logBidCancelled(name, event.number('pages') ?? 0),
        l10n.logBidPlacedSub(groupName),
        'bid',
      );
    case 'streak_broken':
      return (l10n.logStreakBroken(), '', 'freeze');
    case 'join_requested':
      return (l10n.logJoinRequested(name), '', 'join');
    case 'join_approved':
      return (l10n.logJoinApproved(name), '', 'join');
    case 'join_rejected':
      return (l10n.logJoinRejected(name), '', 'join');
    default:
      return (l10n.logEventGeneric, '', 'edit');
  }
}

/// The day header an event belongs under: today, yesterday, or its date.
///
/// [GroupEvent.dayOffset] comes from the server's Damascus today, not from the
/// phone: a device in another timezone (or with a wrong clock) must still
/// group a late-night join under the day it really happened.
String _dayHeader(GroupEvent event, AppLocalizations l10n) {
  if (event.dayOffset <= 0) return l10n.today;
  if (event.dayOffset == 1) return l10n.yesterday;
  final day = event.day;
  return '${day.day}/${day.month}/${day.year}';
}

/// The Damascus wall clock ("HH:MM" from the server) as a 12-hour chip.
String _clockLabel(String clock, AppLocalizations l10n) {
  final parts = clock.split(':');
  if (parts.length != 2) return clock;
  final hour24 = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour24 == null || minute == null) return clock;
  final hour = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final mm = minute.toString().padLeft(2, '0');
  return '$hour:$mm ${hour24 < 12 ? l10n.timeAm : l10n.timePm}';
}

/// Group Log (سجل المجموعة), faithful to the HTML prototype sheet
/// (`#groupLogSheet`, v19): subtitle naming the group, a search box,
/// ONE compact 6-button icon filter bar (not several cards), a count
/// line, events grouped by day with a ruled day header, event cards
/// with a coloured icon tile, a bold title, an optional sub-line and a
/// time chip + category label, and a soft "load more" button that
/// reveals 8 more events at a time.
///
/// This is NOT a full screen — in the HTML it is a bottom sheet
/// (`.sheet`: grab handle, 26px top radius, dimmed overlay, 86%
/// max-height, slide-up .34s, scrollable inside). Open it with
/// [GroupLogScreen.show] from the group screen's menu
/// (⋮ → سجل المجموعة); never push this widget as a route.
/// Shadows appear only where the HTML has one: the active filter
/// button (`0 2px 8px rgba(18,33,31,.10)`). Everything else is flat.
class GroupLogScreen extends ConsumerStatefulWidget {
  const GroupLogScreen({super.key, required this.group});

  final UiGroup group;

  /// Opens the group log as a bottom sheet, exactly like the HTML
  /// `openGroupLog()` → `openSheet("#groupLogSheet")`.
  /// The shared [showKhatwaSheet] owns the sizing (content-sized
  /// up to 86% of the screen, then scrolling inside), the grab
  /// handle, the padding and the .34s HTML entrance.
  static Future<void> show(BuildContext context, {required UiGroup group}) {
    return showKhatwaSheet<void>(
      context,
      builder: (_) => GroupLogScreen(group: group),
    );
  }

  @override
  ConsumerState<GroupLogScreen> createState() => _GroupLogScreenState();
}

class _GroupLogScreenState extends ConsumerState<GroupLogScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _filter = 'all';
  int _visibleCount = _pageSize;
  bool _loadingMore = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _isFiltered =>
      _filter != 'all' || _searchController.text.trim().isNotEmpty;

  /// The loaded events that survive the search and the category filter.
  ///
  /// Filtering is local on purpose: the sheet already holds a page, and asking
  /// the server again for every keystroke would be exactly the cost this
  /// feature must not have.
  List<_LogRowData> _rowsFor(List<GroupEvent> events, AppLocalizations l10n) {
    final query = _searchController.text.trim();
    final rows = <_LogRowData>[];
    for (final event in events) {
      final row = _rowFor(event, l10n, groupName: widget.group.name);
      if (_filter != 'all' &&
          _styleForType(row.type).category.name != _filter) {
        continue;
      }
      if (query.isNotEmpty &&
          !row.title.contains(query) &&
          !row.sub.contains(query) &&
          !row.time.contains(query)) {
        continue;
      }
      rows.add(row);
    }
    return rows;
  }

  /// Reveals more of what is already loaded, and only then asks the server for
  /// the next page.
  ///
  /// The log is a read, so it is never polled: one call when the sheet opens
  /// and one more when the reader asks for older events — never a request per
  /// row and never a refresh in the background.
  Future<void> _loadMore() async {
    if (_loadingMore) return;
    final l10n = AppLocalizations.of(context);
    final provider = groupLogProvider(widget.group.id);
    final events = ref.read(provider).valueOrNull ?? const <GroupEvent>[];
    final rows = _rowsFor(events, l10n);
    if (_visibleCount < rows.length) {
      setState(() => _visibleCount += _pageSize);
      return;
    }
    if (!ref.read(provider.notifier).hasMore) return;
    setState(() => _loadingMore = true);
    try {
      await ref.read(provider.notifier).loadMore();
      if (!mounted) return;
      setState(() => _visibleCount += _pageSize);
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = _LogColors.of(context);
    final provider = groupLogProvider(widget.group.id);
    final async = ref.watch(provider);
    final events = async.valueOrNull ?? const <GroupEvent>[];
    final filtered = _rowsFor(events, l10n);
    final visible = filtered.take(_visibleCount).toList();
    final hidden = filtered.length - visible.length;
    final canFetchMore =
        async.hasValue &&
        !async.isLoading &&
        ref.read(provider.notifier).hasMore;

    // Group the visible rows by day header, keeping day order.
    final dayOrder = <String>[];
    final byDay = <String, List<_LogRowData>>{};
    for (final row in visible) {
      byDay
          .putIfAbsent(row.day, () {
            dayOrder.add(row.day);
            return <_LogRowData>[];
          })
          .add(row);
    }

    // Sheet content (HTML `.sheet`): the shared showKhatwaSheet
    // shell owns the grab handle, the 12/20/22 padding and the
    // scrolling, so this is a plain Column sized to its content —
    // a ListView here would stretch the sheet to the full 86%
    // and leave empty space below short content.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Sheet h3 (HTML `.sheet h3`): 19px title with a 22px emerald
        // history icon, 9px gap, 4px margin below.
        Row(
          children: <Widget>[
            Icon(LucideIcons.history, size: 22, color: c.pri),
            const SizedBox(width: 9),
            Text(
              l10n.groupLog,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // Sheet subtitle — the group the log belongs to.
        Text(
          l10n.groupLogSub(widget.group.name),
          style: TextStyle(fontSize: 13, height: 1.85, color: c.muted),
        ),
        const SizedBox(height: 12),
        KhatwaSearchField(
          controller: _searchController,
          hintText: l10n.groupLogSearchHint,
          onChanged: (_) => setState(() => _visibleCount = _pageSize),
          fontSize: 13.5,
          fieldHeight: 42,
          horizontalPadding: 14,
          showClearButton: true,
          textInputAction: TextInputAction.search,
        ),
        const SizedBox(height: 9),
        _FilterBar(
          filter: _filter,
          colors: c,
          onChanged: (value) => setState(() {
            _filter = value;
            _visibleCount = _pageSize;
          }),
        ),
        if (filtered.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 9, 2, 0),
            child: Text(
              l10n.logArdMnHdtha(
                visible.length,
                filtered.length,
                _isFiltered ? l10n.logBadAltsfya : '',
              ),
              style: TextStyle(
                fontSize: 11.5,
                color: c.muted,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        if (async.isLoading && !async.hasValue)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(child: KhatwaSpinner(color: c.pri)),
          )
        else if (async.hasError && !async.hasValue)
          _LogErrorState(colors: c, onRetry: () => ref.invalidate(provider))
        else if (filtered.isEmpty)
          _EmptyState(colors: c, filtered: _isFiltered)
        else ...<Widget>[
          const SizedBox(height: 10),
          for (int d = 0; d < dayOrder.length; d++) ...<Widget>[
            if (d > 0) const SizedBox(height: 9),
            _DayHeader(label: dayOrder[d], colors: c, first: d == 0),
            const SizedBox(height: 9),
            for (int i = 0; i < byDay[dayOrder[d]]!.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 9),
              _LogRow(event: byDay[dayOrder[d]]![i], colors: c),
            ],
          ],
          if (hidden > 0 || canFetchMore) ...<Widget>[
            const SizedBox(height: 11),
            _PressScale(
              scale: 0.97,
              child: _LoadMoreButton(
                label: _loadingMore
                    ? l10n.loadingMore
                    : hidden > 0
                    ? l10n.groupLogLoadMore(hidden)
                    : l10n.loadMore,
                colors: c,
                onPressed: _loadMore,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// Resolved colours for the log, following the HTML custom properties
/// (`--card`, `--bg`, `--soft`, `--line`, `--muted`, `--ink`, `--pri`)
/// in both themes.
class _LogColors {
  const _LogColors({
    required this.card,
    required this.background,
    required this.soft,
    required this.line,
    required this.muted,
    required this.ink,
    required this.pri,
  });

  factory _LogColors.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _LogColors(
      card: isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard,
      background: isDark
          ? KhatwaColors.darkBackground
          : KhatwaColors.lightBackground,
      soft: isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
      line: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
      muted: isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted,
      ink: isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk,
      pri: isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
    );
  }

  final Color card;
  final Color background;
  final Color soft;
  final Color line;
  final Color muted;
  final Color ink;
  final Color pri;
}

/// Event category — HTML `glogCat()`: derived from the event icon.
enum _LogCategory { members, wird, bid, settings, admin }

/// Extra tile tone — HTML `tone` (`gold` / `danger`).
enum _LogTone { none, gold, danger }

/// Icon + category + tone for one event, mirroring the HTML
/// `glogCat()` mapping and the `addGroupLog()` call sites.
({IconData icon, _LogCategory category, _LogTone tone}) _styleForType(
  String type,
) {
  switch (type) {
    case 'join':
      return (
        icon: LucideIcons.users,
        category: _LogCategory.members,
        tone: _LogTone.none,
      );
    case 'leave':
      return (
        icon: LucideIcons.logOut,
        category: _LogCategory.members,
        tone: _LogTone.none,
      );
    case 'remove':
      return (
        icon: LucideIcons.logOut,
        category: _LogCategory.members,
        tone: _LogTone.danger,
      );
    case 'edit':
    case 'settings':
      return (
        icon: LucideIcons.settings,
        category: _LogCategory.settings,
        tone: _LogTone.none,
      );
    case 'freeze':
      return (
        icon: LucideIcons.snowflake,
        category: _LogCategory.wird,
        tone: _LogTone.none,
      );
    case 'bid':
      return (
        icon: LucideIcons.gavel,
        category: _LogCategory.bid,
        tone: _LogTone.gold,
      );
    case 'admin':
    case 'crown':
      return (
        icon: LucideIcons.crown,
        category: _LogCategory.admin,
        tone: _LogTone.gold,
      );
    case 'check':
      return (
        icon: LucideIcons.check,
        category: _LogCategory.wird,
        tone: _LogTone.none,
      );
    case 'book':
      return (
        icon: LucideIcons.bookOpen,
        category: _LogCategory.wird,
        tone: _LogTone.none,
      );
    case 'flame':
      return (
        icon: LucideIcons.flame,
        category: _LogCategory.wird,
        tone: _LogTone.none,
      );
    case 'clock':
      return (
        icon: LucideIcons.clock,
        category: _LogCategory.wird,
        tone: _LogTone.none,
      );
    case 'heart':
      return (
        icon: LucideIcons.heart,
        category: _LogCategory.members,
        tone: _LogTone.none,
      );
    case 'key':
      return (
        icon: LucideIcons.hash,
        category: _LogCategory.settings,
        tone: _LogTone.none,
      );
    case 'globe':
      return (
        icon: LucideIcons.globe,
        category: _LogCategory.settings,
        tone: _LogTone.none,
      );
    case 'lock':
      return (
        icon: LucideIcons.lock,
        category: _LogCategory.settings,
        tone: _LogTone.none,
      );
    case 'camera':
      return (
        icon: LucideIcons.camera,
        category: _LogCategory.settings,
        tone: _LogTone.none,
      );
    case 'sliders':
      return (
        icon: LucideIcons.slidersHorizontal,
        category: _LogCategory.settings,
        tone: _LogTone.none,
      );
    case 'send':
      return (
        icon: LucideIcons.send,
        category: _LogCategory.admin,
        tone: _LogTone.none,
      );
    case 'trash':
      return (
        icon: LucideIcons.trash2,
        category: _LogCategory.admin,
        tone: _LogTone.danger,
      );
    case 'flag':
      return (
        icon: LucideIcons.flag,
        category: _LogCategory.admin,
        tone: _LogTone.none,
      );
    case 'ban':
      return (
        icon: LucideIcons.ban,
        category: _LogCategory.admin,
        tone: _LogTone.danger,
      );
    case 'users':
      return (
        icon: LucideIcons.users,
        category: _LogCategory.members,
        tone: _LogTone.none,
      );
    default:
      return (
        icon: LucideIcons.settings,
        category: _LogCategory.settings,
        tone: _LogTone.none,
      );
  }
}

/// Category label shown beside the time — HTML `GLOG_CAT_LABELS`.
/// "المزايدات" has no l10n key, so the prototype wording is used here.
String _categoryLabel(AppLocalizations l10n, _LogCategory category) {
  switch (category) {
    case _LogCategory.members:
      return l10n.members;
    case _LogCategory.wird:
      return l10n.wird;
    case _LogCategory.bid:
      return l10n.filterBids;
    case _LogCategory.settings:
      return l10n.settings;
    case _LogCategory.admin:
      return l10n.supervision;
  }
}

/// Tile colours — HTML `.glog-ic` + `.cat-*` + `.danger` / `.gold`.
/// The blue (members) and danger-soft colours are not in the shared
/// theme, so they are local constants taken from the prototype.
({Color bg, Color fg}) _tileColors(
  _LogColors c,
  bool isDark,
  _LogCategory category,
  _LogTone tone,
) {
  if (tone == _LogTone.danger) {
    return (
      bg: isDark ? const Color(0xFF331A16) : const Color(0xFFFDECEA),
      // HTML dark `.glog-ic.danger`: #E08A82. Plain danger (#C4443B)
      // on the dark tile is ~3.3:1 — too dim for a 20px icon.
      fg: isDark ? const Color(0xFFE08A82) : KhatwaColors.danger,
    );
  }
  if (tone == _LogTone.gold) {
    return (
      bg: isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft,
      fg: isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText,
    );
  }
  switch (category) {
    case _LogCategory.members:
      return (
        bg: isDark ? const Color(0xFF173044) : const Color(0xFFE3EEF7),
        fg: isDark ? const Color(0xFF8FC3E8) : const Color(0xFF2F6FA3),
      );
    case _LogCategory.bid:
    case _LogCategory.admin:
      return (
        bg: isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft,
        fg: isDark ? const Color(0xFFE7C26E) : KhatwaColors.goldText,
      );
    case _LogCategory.settings:
      return (bg: c.soft, fg: c.muted);
    case _LogCategory.wird:
      return (bg: c.soft, fg: c.pri);
  }
}

/// Press shrink — HTML `:active { transform: scale(.96) }` on the
/// filter buttons and `scale(.97)` on `.btn`.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.scale, required this.child});

  final double scale;
  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    // HTML `@media (prefers-reduced-motion:reduce)` disables the
    // filter-button transitions; Flutter exposes the same setting here.
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1.0,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 100),
        child: widget.child,
      ),
    );
  }
}

/// HTML `.searchbox` (v19): card background, 1px line border,
/// 14px radius, 14px inline padding, 42px input, 13.5px text,
/// 17px muted search icon.
/// One compact icon filter bar — HTML `.glog-filters` (v19): a 6-column
/// grid on a soft background (16px radius, 4px padding, 2px gaps);
/// each button is a column of an 18px icon over a 10.5px bold label,
/// min-height 50px, 12px radius, muted when off; the active one sits
/// on the card colour in emerald with the HTML shadow.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.filter,
    required this.colors,
    required this.onChanged,
  });

  final String filter;
  final _LogColors colors;
  final ValueChanged<String> onChanged;

  static List<
    ({String id, IconData icon, String Function(AppLocalizations l10n) label})
  >
  _filters(AppLocalizations l10n) =>
      <
        ({
          String id,
          IconData icon,
          String Function(AppLocalizations l10n) label,
        })
      >[
        (id: 'all', icon: LucideIcons.history, label: (_) => l10n.all),
        (id: 'members', icon: LucideIcons.users, label: (_) => l10n.members),
        (id: 'wird', icon: LucideIcons.bookOpen, label: (_) => l10n.wird),
        (id: 'bid', icon: LucideIcons.gavel, label: (_) => l10n.bidWord),
        (
          id: 'settings',
          icon: LucideIcons.settings,
          label: (_) => l10n.settings,
        ),
        (id: 'admin', icon: LucideIcons.crown, label: (_) => l10n.supervision),
      ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final filters = _filters(l10n);
    return Container(
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < filters.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              child: _PressScale(
                scale: 0.96,
                child: _FilterButton(
                  key: ValueKey<String>('glog-filter-${filters[i].id}'),
                  active: filter == filters[i].id,
                  icon: filters[i].icon,
                  label: filters[i].label(l10n),
                  colors: colors,
                  onPressed: () => onChanged(filters[i].id),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    super.key,
    required this.active,
    required this.icon,
    required this.label,
    required this.colors,
    required this.onPressed,
  });

  final bool active;
  final IconData icon;
  final String label;
  final _LogColors colors;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          height: 50,
          decoration: BoxDecoration(
            color: active ? colors.card : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: active
                ? <BoxShadow>[
                    BoxShadow(
                      // HTML dark shadow is rgba(0,0,0,.25); the
                      // light ink shadow is invisible on dark.
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.black.withValues(alpha: 0.25)
                          : const Color(0x1A12211F),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 1),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 18, color: active ? colors.pri : colors.muted),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: active ? colors.pri : colors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// HTML `.glog-day`: 12.5px extra-bold emerald label between two
/// 1px hairlines, 10px gaps. First header of the list sits 2px down,
/// later ones 12px (plus the 9px grid gap, applied by the spacer).
class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.label,
    required this.colors,
    required this.first,
  });

  final String label;
  final _LogColors colors;
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: first ? 2 : 12, bottom: 1),
      child: Row(
        children: <Widget>[
          Expanded(child: Container(height: 1, color: colors.line)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: colors.pri,
              ),
            ),
          ),
          Expanded(child: Container(height: 1, color: colors.line)),
        ],
      ),
    );
  }
}

/// One event — HTML `.glog-item` (v19): app-background fill, 1px line
/// border, 17px radius, 13px/14px padding; a 42px icon tile (14px
/// radius, 20px icon); a 15px extra-bold title, an optional 13px
/// sub-line in 72% ink, and a meta row with a bordered time chip
/// (11px bold muted, 12px clock icon) and the emerald category label.
class _LogRow extends StatelessWidget {
  const _LogRow({required this.event, required this.colors});

  final _LogRowData event;
  final _LogColors colors;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final style = _styleForType(event.type);
    final tile = _tileColors(colors, isDark, style.category, style.tone);
    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(17),
      ),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: tile.bg,
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Icon(style.icon, size: 20, color: tile.fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    event.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      height: 1.55,
                      color: colors.ink,
                    ),
                  ),
                  // HTML `.glog-sub`: 13px, 1.75 line-height, 72%
                  // ink, 2px below the title; shown only when the
                  // event has a sub-line.
                  if (event.sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        event.sub,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.75,
                          color: colors.ink.withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Container(
                          decoration: BoxDecoration(
                            color: colors.card,
                            border: Border.all(color: colors.line),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                LucideIcons.clock,
                                size: 12,
                                color: colors.muted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                event.time,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: colors.muted,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _categoryLabel(l10n, style.category),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: colors.pri,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// HTML `.btn.soft.wide` (`.glog-more`): soft background, emerald
/// 14px bold text, 52px min-height, 14px radius, no shadow.
class _LoadMoreButton extends StatelessWidget {
  const _LoadMoreButton({
    required this.label,
    required this.colors,
    required this.onPressed,
  });

  final String label;
  final _LogColors colors;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            color: colors.soft,
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.pri,
            ),
          ),
        ),
      ),
    );
  }
}

/// The log could not be read: one clean sentence and one way forward. The sheet
/// never blames the user's connection for a server answer, and it never shows
/// an empty log as if the group had no history.
class _LogErrorState extends StatelessWidget {
  const _LogErrorState({required this.colors, required this.onRetry});

  final _LogColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 24, 10, 14),
      child: Column(
        children: <Widget>[
          Icon(LucideIcons.history, size: 36, color: colors.pri),
          const SizedBox(height: 12),
          Text(
            l10n.errorGeneric,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onRetry,
            child: Text(
              l10n.retry,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: colors.pri,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// HTML `.glog-empty`: centred 36px emerald history icon, a 15px
/// extra-bold ink title and a 13px muted line (line-height 1.9).
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.colors, required this.filtered});

  final _LogColors colors;
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 24, 10, 14),
      child: Column(
        children: <Widget>[
          Icon(LucideIcons.history, size: 36, color: colors.pri),
          const SizedBox(height: 8),
          Text(
            filtered ? l10n.groupLogNoMatch : l10n.groupLogEmpty,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: colors.ink,
            ),
          ),
          Text(
            filtered ? l10n.groupLogNoMatchHint : l10n.groupLogEmptyHint,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.9, color: colors.muted),
          ),
        ],
      ),
    );
  }
}
