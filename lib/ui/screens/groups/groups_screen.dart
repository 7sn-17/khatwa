import 'dart:async';

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/placeholder/placeholder_data.dart';
import 'package:khatwa/ui/screens/create_group/create_group_screen.dart';
import 'package:khatwa/ui/screens/group/group_screen.dart';
import 'package:khatwa/ui/screens/group_log/group_log_screen.dart';
import 'package:khatwa/ui/widgets/khatwa_search_field.dart';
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
/// `--line`, `--muted`, `--soft`. The four public-group tiles keep
/// their distinct HTML gradient colours; nothing else on the
/// screen invents a colour. In particular the seed-generated
/// `ColorScheme.primary` is NOT used here: it does not follow the
/// HTML dark `--pri`, so the join pill, the filled `+` button and
/// the join-sheet button all use [_pri]/[_onPri] below.
///
/// DEMO: the public-group cards are the HTML prototype's
/// `publicGroups` seed data, kept in this file so no shared file is
/// touched. Replace with a mapping from the real Riverpod providers.
// TODO(provider): wire public groups + join from Riverpod providers.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

/// HTML `--pri`: light #0E5A4F, dark #4CC5A5 (HTML dark `--pri`).
Color _pri(bool isDark) =>
    isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;

/// Text/icon colour on top of `--pri`: white in light, #07332B in
/// dark (HTML: `#groupsAdd` / `.pub-join` dark colour).
Color _onPri(bool isDark) => isDark ? const Color(0xFF07332B) : Colors.white;

/// One public/discovery group, exactly the HTML `publicGroups` shape.
class _PublicGroup {
  const _PublicGroup({
    required this.name,
    required this.memberCount,
    required this.pagesPerDay,
    required this.icon,
    required this.color,
    required this.colorEnd,
  });

  final String name;
  final int memberCount;
  final int pagesPerDay;
  final IconData icon;

  /// Gradient tile colours (HTML `cover`, 145deg top-left → bottom-right).
  final Color color;
  final Color colorEnd;
}

class _GroupsScreenState extends State<GroupsScreen> {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// DEMO DATA ONLY — HTML prototype `publicGroups`, in order.
  List<_PublicGroup> _publicGroups(AppLocalizations l10n) => <_PublicGroup>[
    _PublicGroup(
      name: l10n.groupsNameKhtmaRmdan,
      memberCount: 124,
      pagesPerDay: 10,
      icon: LucideIcons.moon,
      color: const Color(0xFFC08A2E),
      colorEnd: const Color(0xFF8A5E14),
    ),
    _PublicGroup(
      name: l10n.groupsNameSfhaKlYwm,
      memberCount: 58,
      pagesPerDay: 1,
      icon: LucideIcons.bookOpen,
      color: const Color(0xFF2F6FA3),
      colorEnd: const Color(0xFF1D4D78),
    ),
    _PublicGroup(
      name: l10n.groupsNameRfqaAlfjr,
      memberCount: 37,
      pagesPerDay: 3,
      icon: LucideIcons.sunrise,
      color: const Color(0xFF12705F),
      colorEnd: const Color(0xFF0A3A33),
    ),
    _PublicGroup(
      name: l10n.groupsNameKhtmaFyShhryn,
      memberCount: 86,
      pagesPerDay: 5,
      icon: LucideIcons.usersRound,
      color: const Color(0xFFB5651D),
      colorEnd: const Color(0xFF7A4210),
    ),
  ];

  @override
  void initState() {
    super.initState();
    DemoSession.screenMounted();
  }

  @override
  void dispose() {
    _searchController.dispose();
    DemoSession.screenDisposed();
    super.dispose();
  }

  List<_PublicGroup> get _filtered => _query.isEmpty
      ? _publicGroups(l10n)
      : _publicGroups(l10n)
            .where((g) => g.name.contains(_query))
            .toList(growable: false);

  void _join(_PublicGroup group) {
    // HTML: card tap joins immediately and shows the success
    // overlay with confetti (showFx), NOT a toast:
    // title "انضممت إلى المجموعة", sub
    // "«name» — وردك اليوم بانتظارك في شاشة اليوم".
    // DEMO: the join is real in the demo stores — the group is
    // added to the joined list and becomes today's group, so
    // Today shows it at once. A second tap is guarded.
    // TODO(provider): call the real join provider, then show this on success.
    final id = 'pub-${group.name}';
    if (DemoGroupsStore.isJoined(id)) {
      // HTML `addJoinedGroup`: error toast, users icon.
      KhatwaToast.show(
        context,
        title: l10n.alreadyMember,
        detail: l10n.alreadyMemberDetail(group.name),
        type: ToastType.error,
        icon: LucideIcons.users,
      );
      return;
    }
    final joined = UiGroup(
      id: id,
      name: group.name,
      memberCount: group.memberCount + 1,
      pagesPerDay: group.pagesPerDay,
      privacy: GroupPrivacy.public,
      iconName: _iconNameFor(group.icon),
      color: group.color,
      colorEnd: group.colorEnd,
    );
    DemoGroupsStore.addGroup(joined);
    GroupLogStore.add(
      title: l10n.logJoinedGroup(PlaceholderData.currentUserName),
      sub: '«${group.name}»',
      type: 'join',
    );
    KhatwaSuccessFx.show(
      context,
      icon: LucideIcons.users,
      title: l10n.joinedGroup,
      detail: l10n.logJoinedGroupDetail(group.name),
    );
  }

  static String _iconNameFor(IconData icon) {
    if (icon == LucideIcons.moon) return 'moon';
    if (icon == LucideIcons.bookOpen) return 'book';
    if (icon == LucideIcons.sunrise) return 'sunrise';
    return 'users-round';
  }

  void _openJoinSheet() {
    // HTML .sheet background is var(--bg) and the .overlay scrim
    // is rgba(5,20,15,.55): in dark mode the sheet sits on #0B1513
    // with the green-tinted scrim, not on the card colour with the
    // default black54 scrim. Light mode keeps the current white
    // sheet and default scrim, unchanged.
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    unawaited(
      showKhatwaModalBottomSheet<String>(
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
      ).then((code) {
        if (code != null && code.isNotEmpty && mounted) {
          // HTML join-by-code success (showFx, confetti):
          // "انضممت إلى المجموعة" — "بالكود CODE — وردك اليوم بانتظارك".
          // DEMO: the code really joins — a known code joins its
          // group, an unknown code joins a group named by the code;
          // an already-joined group is guarded, not re-joined.
          final l10n = AppLocalizations.of(context);
          final known = DemoGroupsStore.seedGroupByCode(code);
          if (known != null && DemoGroupsStore.isJoined(known.id)) {
            // HTML `addJoinedGroup`: error toast, users icon.
            KhatwaToast.show(
              context,
              title: l10n.alreadyMember,
              detail: l10n.alreadyMemberDetail(known.name),
              type: ToastType.error,
              icon: LucideIcons.users,
            );
            return;
          }
          final joined =
              known ??
              UiGroup(
                id: 'code-${code.toUpperCase()}',
                name: 'مجموعة $code',
                memberCount: 1,
                pagesPerDay: 5,
                privacy: GroupPrivacy.privateByCode,
                iconName: 'users-round',
                color: const Color(0xFF12705F),
                inviteCode: code.toUpperCase(),
              );
          DemoGroupsStore.addGroup(joined);
          GroupLogStore.add(
            title: l10n.logJoinedGroup(PlaceholderData.currentUserName),
            sub: l10n.logJoinedByCodeSub(joined.name, code),
            type: 'join',
          );
          KhatwaSuccessFx.show(
            context,
            icon: LucideIcons.users,
            title: l10n.joinedGroup,
            detail: l10n.logJoinedByCodeDetail(joined.name, code),
          );
        }
      }),
    );
  }

  void _openCreateGroup() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CreateGroupScreen(
          // DOUBLE-POP FIX: CreateGroupScreen already pops itself
          // after onCreated (create_group_screen.dart `_create`
          // calls onCreated then maybePop), so this callback must
          // NOT pop again — the old pop() here popped the Groups
          // tab underneath. The group is registered first, then
          // opened on the next frame, after the create route has
          // popped itself.
          onCreated: (group) {
            DemoGroupsStore.addGroup(group);
            Future<void>.delayed(Duration.zero, () {
              if (mounted) _openGroup(group);
            });
          },
        ),
      ),
    );
  }

  void _openGroup(UiGroup group) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => GroupScreen(group: group)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final visible = _filtered;

    return ListView(
      controller: widget.scrollController,
      // HTML `.view` padding: 16px sides, 122px bottom so the last
      // card never slides under the floating bottom nav, plus the
      // status-bar inset so the title clears the system bar.
      padding: EdgeInsets.fromLTRB(
        16,
        16 + MediaQuery.paddingOf(context).top,
        16,
        122,
      ),
      children: <Widget>[
        // Subhead: 24px title + hash (join) and plus (create) icon buttons.
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                l10n.groups,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 24,
                  // Pinned to the ink token: in dark mode the title
                  // must stay #E7F0EC on #0B1513 — never a dimmed or
                  // seed-derived colour.
                  color: isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk,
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
        // Search box (HTML .searchbox): 10px top, 16px bottom.
        // Shared KhatwaSearchField — the icon + hint midline is
        // built into that widget once (see its doc); do not build
        // another TextField here.
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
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
        // Search results cross-fade (150ms) when the result count
        // changes — the HTML re-renders instantly; this is the
        // "almost identical but better" native touch.
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          transitionBuilder: (child, animation) {
            return FadeTransition(opacity: animation, child: child);
          },
          child: visible.isEmpty
              // HTML .empty-note (muted, like the HTML).
              ? Padding(
                  key: const ValueKey<String>('empty'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 22,
                  ),
                  child: Text(
                    l10n.noGroupsWithName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: muted,
                      fontSize: 13,
                      height: 1.9,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                )
              : Column(
                  key: ValueKey<String>('list-${visible.length}'),
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (int i = 0; i < visible.length; i++)
                      _Entrance(
                        delay: Duration(milliseconds: 50 * i),
                        child: _PublicGroupCard(
                          group: visible[i],
                          onJoin: () => _join(visible[i]),
                        ),
                      ),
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

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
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

/// 42px circle header icon button (HTML .iconbtn).
/// The create button is the filled emerald variant (#groupsAdd).
/// Press feedback (HTML `.iconbtn:active`): the icon shrinks to
/// 0.93 while pressed, 130ms, plus the native InkWell ripple.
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
      // Listener (raw pointer events) drives the press scale: it fires
      // deterministically on pointer down/up, unlike InkWell.onTapDown,
      // which the Tooltip's long-press recogniser can swallow.
      child: Listener(
        onPointerDown: (_) => _setPressed(true),
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: Material(
          // HTML `#groupsAdd`: background var(--pri) — NOT the
          // seed-generated ColorScheme.primary.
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

/// Clean public-group card (HTML .pub-card): 56px gradient tile,
/// name, "N عضواً · M صفحات يومياً" meta, emerald "انضم" pill.
/// The whole card is one button, as in the HTML: tapping anywhere
/// on it joins the group immediately.
/// Press feedback (HTML `.pub-card:active`): the card shrinks to
/// 0.99 and its background fades to soft, 130/150ms, plus the
/// native InkWell ripple.
class _PublicGroupCard extends StatefulWidget {
  const _PublicGroupCard({required this.group, required this.onJoin});

  final _PublicGroup group;
  final VoidCallback onJoin;

  @override
  State<_PublicGroupCard> createState() => _PublicGroupCardState();
}

class _PublicGroupCardState extends State<_PublicGroupCard> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  _PublicGroup get group => widget.group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    return AnimatedScale(
      key: ValueKey<String>('pressScale-${group.name}'),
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
            key: ValueKey<String>('join-${group.name}'),
            onTap: widget.onJoin,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(17),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[group.color, group.colorEnd],
                      ),
                    ),
                    child: Icon(group.icon, size: 27, color: Colors.white),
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
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      // HTML `.pub-join`: background var(--pri).
                      color: _pri(isDark),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      l10n.join,
                      style: TextStyle(
                        color: _onPri(isDark),
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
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

/// Join-by-code sheet (HTML #joinSheet): grab handle, title, subtitle,
/// "KHATWA-0000" code field, 54px primary join button.
class _JoinByCodeSheet extends StatefulWidget {
  const _JoinByCodeSheet();

  @override
  State<_JoinByCodeSheet> createState() => _JoinByCodeSheetState();
}

class _JoinByCodeSheetState extends State<_JoinByCodeSheet> {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  final TextEditingController _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _submit() {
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
    Navigator.of(context).pop(code.toUpperCase());
  }

  @override
  Widget build(BuildContext context) {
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
              // HTML caret-color is var(--emerald-2): the seed
              // primary (#0E5A4F) caret is nearly invisible in
              // dark mode, so use --pri.
              cursorColor: _pri(isDark),
              maxLength: 12,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'KHATWA-0000',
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
                onPressed: _submit,
                // HTML primary action: emerald --pri, not the generic
                // gold ElevatedButton theme (that gold belongs to the
                // "أنهيت وردي" finish button only).
                // Flat: no elevation shadow — the HTML button's soft
                // shadow must not bleed onto anything below it.
                style: ElevatedButton.styleFrom(
                  backgroundColor: _pri(isDark),
                  foregroundColor: _onPri(isDark),
                  elevation: 0,
                ),
                child: Text(l10n.join),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
