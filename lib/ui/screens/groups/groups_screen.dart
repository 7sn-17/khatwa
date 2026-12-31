import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/screens/create_group/create_group_screen.dart';
import 'package:khatwa/ui/screens/group/group_screen.dart';
import 'package:khatwa/ui/widgets/code_input.dart';
import 'package:khatwa/ui/widgets/design/khatwa_celebration.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/group_membership_dialogs.dart';
import 'package:khatwa/ui/widgets/khatwa_search_field.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Groups tab (المجموعات) — discovery only, exactly as the approved
/// HTML prototype (#view-groups).
///
/// The HTML tab has NO "مجموعاتي" heading and NO big create/code
/// buttons: a 24px title, a hash (join by code) icon button and an
/// emerald plus (create) icon button at the top, a search box, then
/// clean public-group cards (56px gradient tile, name, meta line,
/// emerald "انضم" pill). In the HTML the whole card is one button:
/// tapping anywhere on it — including the "انضم" pill — joins the
/// group immediately. There is no separate "open group" action on
/// this tab; the joined group is then opened from Today.
///
/// The screen renders inside AppShell (scaffold background
/// #F1F5F3 / #0B1513 + floating bottom nav with the Groups tab
/// active). It must never be screenshotted or shown bare: without
/// the shell the background is black and the nav is missing.
///
/// COLOUR RULE: every colour on this screen comes from the HTML
/// theme tokens only — `--pri` (#0E5A4F light, #4CC5A5 dark, with
/// #07332B text on it in dark), `--gold`, `--bg`, `--card`,
/// `--line`, `--muted`, `--soft`. The public-group tiles keep the
/// design's gradient families, picked from the group id so a group
/// looks the same on every launch; nothing else on the screen
/// invents a colour. In particular the seed-generated
/// `ColorScheme.primary` is NOT used here: it does not follow the
/// HTML dark `--pri`, so the join pill, the filled `+` button and
/// the join-sheet button all use [_pri]/[_onPri] below.
///
/// LIVE DATA: the list is `public_groups_list` through
/// `publicGroupsProvider` — **one** small paged call for the whole
/// page, never one call per card, and the RPC deliberately never
/// returns an invite code. Each row carries `is_member` and
/// `is_full` from the server, so the card can tell the truth
/// without re-deriving a rule it does not own:
///
/// * a group the caller already belongs to shows «عضو» and the card
///   opens the real group screen (the prototype had no such state:
///   its list was static seed data);
/// * a group the caller has a live join request on shows the waiting
///   wording and opens the request's sheet, so it can be withdrawn —
///   the one extra small read of the caller's own requests;
/// * a full group shows a muted «انضم» — the server would refuse it;
/// * anything else joins on tap, as in the prototype.
///
/// The search box filters the page that was fetched: discovery is
/// paged and the tab never pulls the whole table (free-tier rule).
class GroupsScreen extends ConsumerStatefulWidget {
  const GroupsScreen({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  ConsumerState<GroupsScreen> createState() => _GroupsScreenState();
}

/// HTML `--pri`: light #0E5A4F, dark #4CC5A5 (HTML dark `--pri`).
Color _pri(bool isDark) =>
    isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;

/// Text/icon colour on top of `--pri`: white in light, #07332B in
/// dark (HTML: `#groupsAdd` / `.pub-join` dark colour).
Color _onPri(bool isDark) => isDark ? const Color(0xFF07332B) : Colors.white;

/// One clean sentence for a refused join (by code or public) or create.
String _joinError(AppLocalizations l10n, GroupError error) => switch (error) {
  GroupError.invalidCode => l10n.errorInvalidCode,
  GroupError.groupFull => l10n.errorGroupFull,
  GroupError.tooManyGroups => l10n.errorTooManyGroups,
  GroupError.tooManyAdminGroups => l10n.errorTooManyAdminGroups,
  GroupError.aheadOfGroup => l10n.errorAheadOfGroup,
  _ => l10n.errorGeneric,
};

class _GroupsScreenState extends ConsumerState<GroupsScreen> {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// Groups whose join is in flight, so a double tap cannot send the same
  /// request twice and celebrate twice.
  final Set<String> _joining = <String>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Joins a public group straight from its card (PRD §6.2).
  ///
  /// The server owns every rule and the card shows what it answered: a join
  /// selects the new group so Today shows its wird at once, exactly as joining
  /// by code does.
  Future<void> _join(UiPublicGroup group) async {
    final l10n = AppLocalizations.of(context);
    if (group.isFull) {
      // The server's own rule, said the way it says it — no request that is
      // certain to be refused.
      KhatwaToast.show(
        context,
        title: l10n.errorGroupFull,
        type: ToastType.error,
      );
      return;
    }
    if (!_joining.add(group.id)) return;
    setState(() {});
    try {
      final current = await ref.read(currentGroupProvider.future);
      if (!mounted) return;
      if (current != null) {
        final ok = await showLeaveCurrentGroupConfirm(
          context,
          title: l10n.joinConfirmTitle(isolateName(group.name)),
          currentGroupName: current.name,
        );
        if (!ok || !mounted) return;
      }
      final joined = await ref
          .read(myGroupsProvider.notifier)
          .joinPublic(group.id);
      if (!mounted) return;
      await ref.read(selectedGroupIdProvider.notifier).select(joined.id);
      if (!mounted) return;
      KhatwaCelebration.show(
        context,
        confetti: false,
        title: l10n.joinedGroup,
        detail: l10n.logJoinedGroupDetail(joined.name),
      );
    } on GroupException catch (error) {
      if (!mounted) return;
      if (error.error == GroupError.aheadOfGroup) {
        await showAheadBlockedDialog(
          context,
          userPage: error.userPage ?? 0,
          groupPage: error.groupPage ?? 0,
        );
        return;
      }
      KhatwaToast.show(
        context,
        title: _joinError(l10n, error.error),
        type: ToastType.error,
      );
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _joining.remove(group.id));
    }
  }

  /// Pull-to-refresh: the discovery page, the caller's groups and their join
  /// requests are all network-first, so invalidating is the whole job and the
  /// spinner stays up until the fresh answers land.
  Future<void> _refresh() async {
    final l10n = AppLocalizations.of(context);
    ref
      ..invalidate(publicGroupsProvider)
      ..invalidate(myJoinRequestsProvider);
    try {
      await Future.wait<Object?>(<Future<Object?>>[
        ref.read(myGroupsProvider.notifier).reload(),
        ref.read(groupsTodayProvider.notifier).reload(),
        ref.read(publicGroupsProvider.future),
        ref.read(myJoinRequestsProvider.future),
      ]);
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.refreshFailed,
        type: ToastType.error,
      );
    }
  }

  /// Opens the real group screen for a row the caller belongs to.
  ///
  /// The group is read back from the server (the discovery row carries no
  /// invite code or khatmah pointer), and its day counts ride along with the
  /// one call the Today card already makes. When that has not answered yet the
  /// figures the list already had are kept, so nothing is invented.
  Future<void> _openGroup(
    String groupId, {
    int memberCount = 0,
    int doneCount = 0,
  }) async {
    final l10n = AppLocalizations.of(context);
    final group = await ref.read(groupProvider(groupId).future);
    if (!mounted) return;
    if (group == null) {
      KhatwaToast.show(
        context,
        title: l10n.groupUnavailable,
        type: ToastType.error,
      );
      return;
    }
    // Start from the figures the list had; the day counts replace them when
    // the caller's one small call answers.
    var members = memberCount;
    var done = doneCount;
    try {
      final counts = await ref.read(groupsTodayProvider.future);
      for (final row in counts) {
        if (row.groupId != groupId) continue;
        members = row.memberCount;
        done = row.doneCount;
        break;
      }
    } on Object {
      // Offline: the group still opens with the figures the list had.
    }
    if (!mounted) return;
    _pushGroupScreen(
      uiGroup(group: group, memberCount: members, doneCount: done),
    );
  }

  void _openJoinSheet() {
    // HTML .sheet background is var(--bg) and the .overlay scrim
    // is rgba(5,20,15,.55): in dark mode the sheet sits on #0B1513
    // with the green-tinted scrim, not on the card colour with the
    // default black54 scrim. Light mode keeps the current white
    // sheet and default scrim, unchanged.
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    // The sheet owns the join: it keeps the typed code, shows the wait where
    // the code was typed, and only closes on a real join.
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        barrierColor: isDark ? const Color(0x8C05140F) : null,
        backgroundColor: isDark
            ? Theme.of(context).scaffoldBackgroundColor
            : Theme.of(context).cardColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (context) => const _JoinByCodeSheet(),
      ),
    );
  }

  /// Opens the waiting state for a card the caller has a live request on.
  ///
  /// The design has no list for the caller's own requests, so the card's pill
  /// opens this small sheet: the server's waiting state, and one «إلغاء الطلب»
  /// that withdraws the request with the server and refreshes.
  void _openPendingSheet(UiPublicGroup group) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    unawaited(
      showKhatwaModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        barrierColor: isDark ? const Color(0x8C05140F) : null,
        backgroundColor: isDark
            ? Theme.of(context).scaffoldBackgroundColor
            : Theme.of(context).cardColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (_) =>
            _PendingRequestSheet(groupId: group.id, groupName: group.name),
      ),
    );
  }

  void _openCreateGroup() {
    Navigator.of(context).push(
      KhatwaSubRoute<void>(
        builder: (_) => CreateGroupScreen(
          // The screen creates the group on the server — its own button waits
          // for the answer — and then pops itself. Opening the group here must
          // therefore wait a frame, or the pop would take the group screen with
          // it. It hands back the real group it created.
          onCreated: (group) {
            Future<void>.delayed(Duration.zero, () {
              if (mounted) _pushGroupScreen(group);
            });
          },
        ),
      ),
    );
  }

  void _pushGroupScreen(UiGroup group) {
    Navigator.of(context)
        .push(KhatwaSubRoute<void>(builder: (_) => GroupScreen(group: group)));
  }

  /// The area under the search box: the page's cards, or one muted note that
  /// says why there are none.
  Widget _body({
    required AppLocalizations l10n,
    required List<UiPublicGroup> visible,
    required Set<String> pendingIds,
    required bool ready,
    required bool failed,
    required Color muted,
  }) {
    if (failed) {
      return Padding(
        key: const ValueKey<String>('error'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              l10n.errorGeneric,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: muted,
                fontSize: 13,
                height: 1.9,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(publicGroupsProvider),
              child: Text(l10n.groupRetry),
            ),
          ],
        ),
      );
    }
    // First load: nothing at all for the first 300 ms — a quick fetch shows no
    // loading UI — then the card skeleton, drawn at the discovery card's own
    // radius, padding and avatar size so the list cannot shift when the real
    // cards land. A failure was already stated above, with its retry.
    if (!ready) {
      return KhatwaLoadingPlaceholder(
        key: const ValueKey<String>('loading'),
        failed: false,
        skeleton: const _GroupListSkeleton(),
        onRetry: () => ref.invalidate(publicGroupsProvider),
      );
    }
    if (visible.isEmpty) {
      // Two different drawings: an empty server page and an empty search are
      // not the same thing, and showing the wrong one is a lie.
      return Padding(
        key: ValueKey<String>('empty-${_query.isEmpty}'),
        padding: const EdgeInsets.only(top: 6, bottom: 20),
        child: KhatwaEmptyState(
          illustration: _query.isEmpty
              ? 'assets/illustrations/discover.svg'
              : 'assets/illustrations/search.svg',
          title: _query.isEmpty ? l10n.noPublicGroups : l10n.noGroupsWithName,
          detail: _query.isEmpty
              ? l10n.discoverEmptyDetail
              : l10n.searchEmptyDetail,
        ),
      );
    }
    return Column(
      key: ValueKey<String>('list-${visible.length}'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < visible.length; i++)
          _Entrance(
            delay: Duration(milliseconds: 50 * i),
            child: _PublicGroupCard(
              group: visible[i],
              pending: pendingIds.contains(visible[i].id),
              joining: _joining.contains(visible[i].id),
              onTap: () {
                final group = visible[i];
                if (group.isMember) {
                  unawaited(
                    _openGroup(group.id, memberCount: group.memberCount),
                  );
                } else if (pendingIds.contains(group.id)) {
                  _openPendingSheet(group);
                } else {
                  unawaited(_join(group));
                }
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;

    // One paged discovery call; the cards are filtered from it locally.
    final groups = ref.watch(publicGroupsProvider);
    final myGroups = ref.watch(myGroupsProvider).value ?? const [];
    final counts = ref.watch(groupsTodayProvider).value ?? const [];
    UiGroup? mine;
    if (myGroups.isNotEmpty) {
      final group = myGroups.first;
      var memberCount = group.memberCount;
      var doneCount = 0;
      for (final row in counts) {
        if (row.groupId != group.id) continue;
        memberCount = row.memberCount;
        doneCount = row.doneCount;
        break;
      }
      mine = uiGroup(
        group: group,
        memberCount: memberCount,
        doneCount: doneCount,
      );
    }
    // The caller's own live join requests: one small read for the whole tab,
    // never one per card. A card that carries one shows the waiting state; the
    // state is the server's, not a local flag set when the join was attempted.
    final pendingRequests = ref.watch(myJoinRequestsProvider).value;
    final pendingIds = <String>{
      if (pendingRequests != null)
        for (final request in pendingRequests) request.groupId,
    };
    final visible = <UiPublicGroup>[];
    final rows = groups.value;
    if (rows != null) {
      for (final group in rows) {
        if (group.isMember) continue;
        if (_query.isEmpty || group.name.contains(_query)) {
          visible.add(uiPublicGroup(group));
        }
      }
    }

    return RefreshIndicator(
      // The app's own emerald, never the framework's blue.
      color: KhatwaTokens.of(context).pri,
      onRefresh: _refresh,
      child: ListView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          16 + MediaQuery.paddingOf(context).top,
          16,
          122,
        ),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.groups,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: 24,
                    color: isDark
                        ? KhatwaColors.darkInk
                        : KhatwaColors.lightInk,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _HeaderIconButton(
                    key: const ValueKey<String>('joinByCode'),
                    icon: LucideIcons.hash,
                    tooltip: l10n.joinByCode,
                    onPressed: _openJoinSheet,
                  ),
                  const SizedBox(width: 9),
                  _HeaderIconButton(
                    key: const ValueKey<String>('createGroup'),
                    icon: LucideIcons.plus,
                    tooltip: l10n.createGroup,
                    onPressed: _openCreateGroup,
                    filled: true,
                  ),
                ],
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: KhatwaSearchField(
              controller: _searchController,
              hintText: l10n.searchPublicGroupsHint,
              onChanged: (value) {
                setState(() => _query = value.trim());
              },
              horizontalPadding: 18,
              showClearButton: true,
            ),
          ),
          if (mine case final myGroup?) ...<Widget>[
            _SectionHeader(label: l10n.myGroupSection, top: 8),
            _MyGroupCard(
              group: myGroup,
              onTap: () => unawaited(
                _openGroup(
                  myGroup.id,
                  memberCount: myGroup.memberCount,
                  doneCount: myGroup.doneCount,
                ),
              ),
            ),
          ],
          _SectionHeader(
            label: l10n.groupsCanJoinSection,
            top: mine == null ? 8 : 18,
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            transitionBuilder: (child, animation) {
              return FadeTransition(opacity: animation, child: child);
            },
            child: _body(
              l10n: l10n,
              visible: visible,
              pendingIds: pendingIds,
              ready: groups.hasValue,
              failed: groups.hasError && !groups.hasValue,
              muted: muted,
            ),
          ),
          const SizedBox(height: 18),
          _GroupActionsCard(
            onCreate: _openCreateGroup,
            onJoinByCode: _openJoinSheet,
          ),
        ],
      ),
    );
  }
}

/// The discovery list's placeholder: four cards at the **exact** geometry of
/// [_PublicGroupCard] — 16px padding, radius 20, a 56×56 tile with radius 17 —
/// so revealing the real cards moves nothing.
class _GroupListSkeleton extends StatelessWidget {
  const _GroupListSkeleton();

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < 4; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              border: Border.all(color: t.line),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              children: <Widget>[
                KhatwaSkeleton(width: 66, height: 66, radius: 20),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      KhatwaSkeleton.line(width: 150, height: 16),
                      SizedBox(height: 8),
                      KhatwaSkeleton.line(width: 110, height: 13),
                    ],
                  ),
                ),
                SizedBox(width: 14),
                KhatwaSkeleton(width: 78, height: 40, radius: KhatwaRadii.pill),
              ],
            ),
          ),
      ],
    );
  }
}

/// Card entrance (HTML `.pub-card` stagger): fades in while rising
/// 6px over 250ms, each card 50ms after the previous one. One-shot
/// on first build only; searching/filtering re-uses the same
/// widgets, so the list never re-animates on every keystroke.
class _Entrance extends StatefulWidget {
  const _Entrance({required this.delay, required this.child});

  final Duration delay;
  final Widget child;

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _delayTimer = Timer(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 6 * (1 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Small section label above «مجموعتي» and the joinable list.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, this.top = 18});

  final String label;
  final double top;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, top, 4, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: ink,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// The caller's own group card at the top of the Groups tab: name, members
/// and wird progress, tapping opens the group.
class _MyGroupCard extends StatelessWidget {
  const _MyGroupCard({required this.group, required this.onTap});

  final UiGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final pri = _pri(isDark);
    final percent = (group.khatmahPercent * 100).round();
    return Material(
      color: Theme.of(context).cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey<String>('myGroupCard'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              GroupTile(
                color: group.color,
                colorEnd: group.colorEnd,
                iconName: group.iconName,
                pictureUrl: group.pictureUrl,
                size: 66,
                radius: 20,
                iconSize: 32,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.groupCardMeta(
                        group.memberCount,
                        l10n.pagesPerDayText(group.pagesPerDay),
                      ),
                      style: TextStyle(
                        color: muted,
                        fontSize: 13,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: SizedBox(
                        height: 6,
                        child: LinearProgressIndicator(
                          value: group.khatmahPercent,
                          backgroundColor: soft,
                          valueColor: AlwaysStoppedAnimation<Color>(pri),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$percent% ${l10n.khatmahOf}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: pri,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(LucideIcons.chevronLeft, size: 18, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// 42px circle header icon button (HTML .iconbtn).
/// The create button is the filled emerald variant (#groupsAdd).
class _HeaderIconButton extends StatefulWidget {
  const _HeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.filled = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool filled;

  @override
  State<_HeaderIconButton> createState() => _HeaderIconButtonState();
}

class _HeaderIconButtonState extends State<_HeaderIconButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return SizedBox(
      width: 42,
      height: 42,
      child: Listener(
        onPointerDown: (_) => _setPressed(true),
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: Material(
          color: widget.filled ? _pri(isDark) : Theme.of(context).cardColor,
          shape: CircleBorder(
            side: widget.filled ? BorderSide.none : BorderSide(color: line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onPressed,
            customBorder: const CircleBorder(),
            child: AnimatedScale(
              key: ValueKey<String>('pressScale-${widget.tooltip}'),
              scale: _pressed ? 0.93 : 1.0,
              duration: const Duration(milliseconds: 130),
              curve: Curves.easeOut,
              child: Tooltip(
                message: widget.tooltip,
                child: Icon(
                  widget.icon,
                  size: 22,
                  color: widget.filled ? _onPri(isDark) : ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Always-at-the-end polished green card with the two primary actions side by
/// side: create a private group and join by code.
class _GroupActionsCard extends StatelessWidget {
  const _GroupActionsCard({required this.onCreate, required this.onJoinByCode});

  final VoidCallback onCreate;
  final VoidCallback onJoinByCode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[
            Color(0xFF0F8A68),
            Color(0xFF0B6B52),
            Color(0xFF063F30),
          ],
          stops: <double>[0, 0.52, 1],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.18),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: KhatwaColors.heroDeep.withValues(
              alpha: isDark ? 0.30 : 0.20,
            ),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          PositionedDirectional(
            end: -28,
            top: -36,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.07),
                  width: 20,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    key: const ValueKey<String>('groupActionsIcon'),
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.20),
                      ),
                    ),
                    child: const Icon(
                      LucideIcons.usersRound,
                      size: 23,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.groupActionsHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.92),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: _ActionButton(
                          key: const ValueKey<String>(
                            'createPrivateGroupAction',
                          ),
                          icon: LucideIcons.plus,
                          title: l10n.createPrivateGroup,
                          onTap: onCreate,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ActionButton(
                          key: const ValueKey<String>('joinWithCodeAction'),
                          icon: LucideIcons.hash,
                          title: l10n.joinWithCode,
                          onTap: onJoinByCode,
                        ),
                      ),
                    ],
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

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 22, color: Colors.white),
              const SizedBox(height: 6),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                  color: Colors.white,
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

/// Clean public-group card (HTML .pub-card): 56px gradient tile,
/// name, "N عضواً · M صفحات يومياً" meta, and the state pill.
/// The whole card is one button, as in the HTML: tapping anywhere
/// on it joins the group immediately (or opens it, when the caller
/// is already a member; or opens the request, when they have a live
/// pending one).
/// Press feedback (HTML `.pub-card:active`): the card shrinks to
/// 0.99 and its background fades to soft, 130/150ms, plus the
/// native InkWell ripple.
class _PublicGroupCard extends StatefulWidget {
  const _PublicGroupCard({
    required this.group,
    required this.onTap,
    this.joining = false,
    this.pending = false,
  });

  final UiPublicGroup group;
  final VoidCallback onTap;

  /// The join for this card is with the server: the pill counts instead of
  /// offering the action again.
  final bool joining;

  /// The caller already has a live request on this group: the pill says it is
  /// waiting and the card opens the request's sheet instead of joining.
  final bool pending;

  @override
  State<_PublicGroupCard> createState() => _PublicGroupCardState();
}

class _PublicGroupCardState extends State<_PublicGroupCard> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  UiPublicGroup get group => widget.group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    return AnimatedScale(
      key: ValueKey<String>('pressScale-${group.id}'),
      scale: _pressed ? 0.99 : 1.0,
      duration: const Duration(milliseconds: 130),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: _pressed ? soft : Theme.of(context).cardColor,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(20),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey<String>('join-${group.id}'),
            onTap: widget.onTap,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: <Widget>[
                  // The discovery read carries the group's own look
                  // (`cover`, `icon_name`, `picture_url`), so this card draws
                  // exactly the tile Today and My Groups draw for the same
                  // group — picture first, then the chosen gradient + icon.
                  GroupTile(
                    color: group.color,
                    colorEnd: group.colorEnd,
                    iconName: group.iconName,
                    pictureUrl: group.pictureUrl,
                    // 66 rather than 56: the card's leading square is the
                    // group's face, and it should lead the card.
                    size: 66,
                    radius: 20,
                    iconSize: 32,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          group.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.groupCardMeta(
                            group.memberCount,
                            l10n.pagesPerDayText(group.pagesPerDay),
                          ),
                          style: TextStyle(
                            color: muted,
                            fontSize: 13,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  _JoinPill(
                    member: group.isMember,
                    full: group.isFull,
                    joining: widget.joining,
                    pending: widget.pending,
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

/// The card's pill: «انضم» for a group the caller can join, «عضو» for one they
/// already belong to (its card opens the group), «ممتلئة» for a group that is
/// already at its members cap, and the waiting wording for a group the caller
/// has a live join request on (its card opens the request). Same shape and
/// place as the prototype's pill — only the state changes, because the
/// prototype's list was static.
///
/// While the join is with the server the pill counts, so the card cannot be
/// pressed twice and the user sees that the press registered.
class _JoinPill extends StatelessWidget {
  const _JoinPill({
    required this.member,
    required this.full,
    required this.joining,
    required this.pending,
  });

  final bool member;
  final bool full;
  final bool joining;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final (label, background, foreground) = member
        ? (l10n.groupRoleMember, soft, _pri(isDark))
        : pending
        ? (l10n.joinPendingPill, soft, _pri(isDark))
        : full
        ? (l10n.groupFull, soft, muted)
        : (l10n.join, _pri(isDark), _onPri(isDark));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: joining ? soft : background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: SizedBox(
        height: 19,
        child: Center(
          child: joining
              ? KhatwaSpinner(size: 16, color: _pri(isDark))
              : Text(
                  label,
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Join-by-code sheet (HTML #joinSheet): grab handle, title, subtitle,
/// "KHATWA-0000" code field, 54px primary join button.
///
/// The sheet owns the join, so the wait happens where the code was typed: the
/// button disables itself and counts until the server answers, a refusal is one
/// clean sentence inside the sheet (which stays open with the code still
/// there), and only a real join closes it and celebrates. When the server
/// answers with a pending request instead, the sheet switches to the waiting
/// state, which offers to withdraw the request at once.
class _JoinByCodeSheet extends ConsumerStatefulWidget {
  const _JoinByCodeSheet();

  @override
  ConsumerState<_JoinByCodeSheet> createState() => _JoinByCodeSheetState();
}

/// The waiting state for one live join request: grab handle, title, the group
/// it is for, the server's waiting wording, and the one «إلغاء الطلب» action.
///
/// Shared by the card's request sheet and the join-by-code sheet, so both
/// withdraw through the same call and the state comes from the caller's own
/// request list — a real server row, never a local flag.
class _PendingRequestSheet extends StatelessWidget {
  const _PendingRequestSheet({required this.groupId, required this.groupName});

  final String groupId;
  final String groupName;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + media.viewInsets.bottom),
        child: _PendingRequestPanel(
          groupId: groupId,
          groupName: groupName,
          onCancelled: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

class _PendingRequestPanel extends ConsumerStatefulWidget {
  const _PendingRequestPanel({
    required this.groupId,
    required this.groupName,
    required this.onCancelled,
  });

  final String groupId;
  final String groupName;

  /// Runs after the server has confirmed the withdrawal.
  final VoidCallback onCancelled;

  @override
  ConsumerState<_PendingRequestPanel> createState() =>
      _PendingRequestPanelState();
}

class _PendingRequestPanelState extends ConsumerState<_PendingRequestPanel> {
  /// The withdrawal is with the server: the button goes dead and counts until
  /// it answers, so the request can never be sent twice.
  bool _busy = false;

  Future<void> _cancel(String requestId) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(myGroupsProvider.notifier).cancelJoinRequest(requestId);
    } on GroupException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      KhatwaToast.show(
        context,
        title: _joinError(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    KhatwaToast.show(
      context,
      title: l10n.joinRequestCancelled,
      type: ToastType.success,
      icon: LucideIcons.clock,
    );
    widget.onCancelled();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    // The request id comes from the caller's own list; the panel owns no flag
    // of its own, so a request already settled by the server shows no action.
    final rows = ref.watch(myJoinRequestsProvider).value ?? const [];
    String? found;
    for (final request in rows) {
      if (request.groupId == widget.groupId) {
        found = request.id;
        break;
      }
    }
    final requestId = found;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(
          child: Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: line,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.joinPendingSheetTitle,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          widget.groupName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: muted,
            fontSize: 13,
            height: 1.85,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Icon(LucideIcons.clock, size: 20, color: _pri(isDark)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.joinPendingWaiting,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.7,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 50,
          child: OutlinedButton(
            key: const ValueKey<String>('cancelJoinRequest'),
            onPressed: requestId == null || _busy
                ? null
                : () => unawaited(_cancel(requestId)),
            child: _busy
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      KhatwaSpinner(size: 16, color: _pri(isDark)),
                      const SizedBox(width: 8),
                      Text(l10n.cancellingJoinRequest),
                    ],
                  )
                : Text(l10n.cancelJoinRequest),
          ),
        ),
      ],
    );
  }
}

class _JoinByCodeSheetState extends ConsumerState<_JoinByCodeSheet> {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  final TextEditingController _codeController = TextEditingController();
  bool _busy = false;
  String? _error;

  /// The server answered with a pending request for this group: the sheet shows
  /// the waiting state (and its withdraw action) instead of the code field.
  String? _pendingGroupId;
  String _pendingName = '';

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      // HTML: error toast "أدخل كود الدعوة أولاً" with the message
      // "الكود الذي أرسله لك مشرف المجموعة."
      KhatwaToast.show(
        context,
        title: l10n.enterInviteCodeFirst,
        detail: l10n.enterInviteCodeDetail,
        type: ToastType.error,
        // HTML: the error toast carries the key icon, not the x.
        icon: LucideIcons.key,
      );
      return;
    }
    // Already in it? Say so instead of asking the server to join twice.
    final normalized = code.toUpperCase();
    final mine = ref.read(myGroupsProvider).value ?? const [];
    for (final group in mine) {
      if (group.inviteCode.toUpperCase() != normalized) continue;
      // HTML `addJoinedGroup`: error toast, users icon.
      KhatwaToast.show(
        context,
        title: l10n.alreadyMember,
        detail: l10n.alreadyMemberDetail(group.name),
        type: ToastType.error,
      );
      return;
    }
    final current = await ref.read(currentGroupProvider.future);
    if (!mounted) return;
    if (current != null) {
      String? targetName;
      try {
        targetName = await ref
            .read(groupRepositoryProvider)
            .previewGroupNameByCode(code);
      } on Object {
        if (!mounted) return;
        setState(() => _error = l10n.errorGeneric);
        return;
      }
      if (!mounted) return;
      if (targetName == null) {
        setState(() => _error = l10n.errorInvalidCode);
        return;
      }
      final ok = await showLeaveCurrentGroupConfirm(
        context,
        title: l10n.joinConfirmTitle(isolateName(targetName)),
        currentGroupName: current.name,
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(myGroupsProvider.notifier).join(code);
      if (!mounted) return;
      if (result.pending) {
        // The code opened a request, not a membership. Stay on the sheet's
        // waiting state so the request can be withdrawn at once — the sheet no
        // longer closes on a request, because there is nowhere else to cancel
        // it: the group is private and does not appear in the discovery list.
        setState(() {
          _busy = false;
          _pendingGroupId = result.groupId;
          _pendingName = result.name ?? code;
        });
        return;
      }
      if (result.groupId != null) {
        await ref.read(selectedGroupIdProvider.notifier).select(result.groupId);
        if (!mounted) return;
        KhatwaCelebration.show(
          context,
          confetti: false,
          title: l10n.joinedGroup,
          detail: l10n.logJoinedByCodeDetail(result.name ?? code, code),
        );
      }
      Navigator.of(context).pop();
    } on GroupException catch (error) {
      if (!mounted) return;
      if (error.error == GroupError.aheadOfGroup) {
        setState(() => _busy = false);
        await showAheadBlockedDialog(
          context,
          userPage: error.userPage ?? 0,
          groupPage: error.groupPage ?? 0,
        );
        return;
      }
      setState(() {
        _busy = false;
        _error = _joinError(l10n, error.error);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.errorGeneric;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingGroupId = _pendingGroupId;
    if (pendingGroupId != null) {
      // The request is open: show the waiting state and its withdraw action.
      return _PendingRequestSheet(
        groupId: pendingGroupId,
        groupName: _pendingName,
      );
    }
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 12,
          bottom: MediaQuery.of(context).viewInsets.bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            // HTML `.sheet h3` / `.ssub`: start-aligned 19px
            // title, 13px muted sub.
            Text(
              l10n.joinByCode,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.joinByCodeHint,
              style: TextStyle(
                color: muted,
                fontSize: 13,
                height: 1.85,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _codeController,
              // Typing again clears the server's last refusal.
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              // The code is four uppercase letters/digits. The field does the
              // normalising a member would otherwise have to: uppercase, no
              // spaces, letters and digits only — and the server uppercases and
              // trims too, so `abc1`, `ABC1` and ` abc1 ` are one code.
              keyboardType: TextInputType.text,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: <TextInputFormatter>[
                CodeTextInputFormatter(length: AppConstants.inviteCodeLength),
              ],
              // HTML caret-color is var(--emerald-2): the seed
              // primary (#0E5A4F) caret is nearly invisible in
              // dark mode, so use --pri.
              cursorColor: _pri(isDark),
              maxLength: AppConstants.inviteCodeLength,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: l10n.joinCodeFieldHint,
                counterText: '',
                filled: true,
                // HTML .code-input background is var(--card):
                // #142520 in dark, so the field reads as a card
                // on the #0B1513 sheet instead of a dark hole.
                // Light keeps the current fill, unchanged.
                fillColor: isDark
                    ? Theme.of(context).cardColor
                    : Theme.of(context).scaffoldBackgroundColor,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 15,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide(color: line, width: 1.5),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide(color: line, width: 1.5),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide(color: _pri(isDark), width: 1.5),
                ),
              ),
              style: const TextStyle(
                fontSize: 17,
                letterSpacing: 3,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 54,
              child: ElevatedButton(
                key: const ValueKey<String>('joinByCodeConfirm'),
                onPressed: _busy ? null : () => unawaited(_submit()),
                // HTML primary action: emerald --pri, not the generic
                // gold ElevatedButton theme (that gold belongs to the
                // "أنهيت وردي" finish button only).
                // Flat: no elevation shadow — the HTML button's soft
                // shadow must not bleed onto anything below it.
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pri(isDark),
                  foregroundColor: _onPri(isDark),
                  disabledBackgroundColor: _pri(isDark).withValues(alpha: 0.6),
                  disabledForegroundColor: _onPri(isDark),
                  elevation: 0,
                ),
                child: _busy
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          KhatwaSpinner(size: 16, color: _onPri(isDark)),
                          const SizedBox(width: 8),
                          Text(l10n.joining),
                        ],
                      )
                    : Text(l10n.join),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.8,
                    color: KhatwaColors.danger,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
