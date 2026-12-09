import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/ui/screens/home/group_view.dart';
import 'package:khatwa/ui/screens/home/groups_tab.dart';
import 'package:khatwa/ui/screens/home/mushaf_tab.dart';
import 'package:khatwa/ui/screens/home/rank_tab.dart';
import 'package:khatwa/ui/screens/home/settings_views.dart';
import 'package:khatwa/ui/screens/home/today_view.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/nav_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The four root tabs, in the design's right-to-left order.
enum HomeTab {
  /// اليوم.
  today,

  /// المصحف.
  mushaf,

  /// المجموعات.
  groups,

  /// الترتيب.
  rank,
}

/// A screen presented above the tabs (the design's `.view.sub`).
enum SubScreen {
  /// مجموعة — the group detail.
  group,

  /// الإعدادات.
  settings,

  /// إحصائياتي.
  stats,

  /// الخصوصية.
  privacy,

  /// حول التطبيق.
  about,

  /// إنشاء مجموعة.
  create,
}

/// The app shell: four preserved tabs, the floating nav, and the sub-screens
/// that slide over them exactly like the prototype's view stack.
class HomeShell extends ConsumerStatefulWidget {
  /// Creates the shell.
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  HomeTab _tab = HomeTab.today;
  SubScreen? _sub;
  int _groupId = 1;
  SubScreen? _returnTo;

  void _open(SubScreen screen, {int? groupId, SubScreen? returnTo}) {
    setState(() {
      _sub = screen;
      if (groupId != null) _groupId = groupId;
      _returnTo = returnTo;
    });
  }

  void _close() {
    setState(() {
      _sub = _returnTo;
      _returnTo = null;
    });
  }

  void _closeAll() {
    setState(() {
      _sub = null;
      _returnTo = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final sub = _sub;

    ref.listen(profileControllerProvider, (previous, next) {
      final url = next.value?.avatarUrl;
      if (url != null && url != previous?.value?.avatarUrl) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(KhatwaImageWarmup.avatar(context, url));
        });
      }
    });

    return PopScope(
      canPop: sub == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _sub != null) _close();
      },
      child: Scaffold(
        backgroundColor: t.bg,
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: IndexedStack(
                index: _tab.index,
                children: <Widget>[
                  TodayView(
                    onOpenGroup: (id) => _open(SubScreen.group, groupId: id),
                    onOpenSettings: () => _open(SubScreen.settings),
                    onOpenGroups: () => setState(() => _tab = HomeTab.groups),
                  ),
                  const MushafTab(),
                  const GroupsTab(),
                  const RankTab(),
                ],
              ),
            ),
            if (sub != null)
              Positioned.fill(
                child: _SubHost(
                  screen: sub,
                  groupId: _groupId,
                  onBack: _close,
                  onCloseAll: _closeAll,
                  onOpen: _open,
                ),
              ),
            PositionedDirectional(
              start: 0,
              end: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: sub != null,
                child: AnimatedSlide(
                  offset: sub != null ? const Offset(0, 1.2) : Offset.zero,
                  duration: KhatwaMotion.view,
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: sub != null ? 0 : 1,
                    duration: KhatwaMotion.control,
                    child: _BottomNav(
                      tab: _tab,
                      onChanged: (tab) {
                        if (tab == _tab) return;
                        unawaited(HapticFeedback.selectionClick());
                        setState(() => _tab = tab);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Slides a sub-screen in from the bottom, above the tabs.
class _SubHost extends StatelessWidget {
  const _SubHost({
    required this.screen,
    required this.groupId,
    required this.onBack,
    required this.onCloseAll,
    required this.onOpen,
  });

  final SubScreen screen;
  final int groupId;
  final VoidCallback onBack;
  final VoidCallback onCloseAll;
  final void Function(SubScreen screen, {int? groupId, SubScreen? returnTo})
  onOpen;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final content = switch (screen) {
      SubScreen.group => GroupView(
        groupId: groupId,
        onBack: onBack,
        onOpenSettings: (id) =>
            onOpen(SubScreen.settings, groupId: id, returnTo: SubScreen.group),
      ),
      SubScreen.settings => SettingsView(
        onBack: onBack,
        onOpenStats: () =>
            onOpen(SubScreen.stats, returnTo: SubScreen.settings),
        onOpenPrivacy: () =>
            onOpen(SubScreen.privacy, returnTo: SubScreen.settings),
        onOpenAbout: () =>
            onOpen(SubScreen.about, returnTo: SubScreen.settings),
        onCreate: () => onOpen(SubScreen.create),
      ),
      SubScreen.stats => StatsView(onBack: onBack),
      SubScreen.privacy => PrivacyView(onBack: onBack, onDone: onCloseAll),
      SubScreen.about => AboutView(onBack: onBack),
      SubScreen.create => CreateGroupView(onBack: onBack, onDone: onCloseAll),
    };

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 34.h),
          child: child,
        ),
      ),
      child: ColoredBox(
        color: t.bg,
        child: SafeArea(bottom: false, child: content),
      ),
    );
  }
}

/// The floating, edge-to-edge nav with the sliding soft pill.
class _BottomNav extends StatefulWidget {
  const _BottomNav({required this.tab, required this.onChanged});

  final HomeTab tab;
  final ValueChanged<HomeTab> onChanged;

  @override
  State<_BottomNav> createState() => _BottomNavState();
}

class _BottomNavState extends State<_BottomNav> {
  static const List<(NavGlyph, String)> _items = <(NavGlyph, String)>[
    (NavGlyph.today, 'اليوم'),
    (NavGlyph.mushaf, 'المصحف'),
    (NavGlyph.groups, 'المجموعات'),
    (NavGlyph.rank, 'الترتيب'),
  ];

  double? _dragIndex;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        14.w,
        0,
        14.w,
        14.h + bottom * 0.4,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth - 12.w;
          final slot = width / _items.length;
          final index = _dragIndex ?? widget.tab.index.toDouble();

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (details) {
              final box = context.findRenderObject() as RenderBox?;
              if (box == null) return;
              final local = box.globalToLocal(details.globalPosition).dx;
              final raw = (local - 6.w) / slot - 0.5;
              setState(() {
                _dragIndex = raw.clamp(0, _items.length - 1.0);
              });
            },
            onHorizontalDragEnd: (details) {
              final target = (_dragIndex ?? widget.tab.index.toDouble())
                  .round();
              setState(() => _dragIndex = null);
              widget.onChanged(HomeTab.values[target.clamp(0, 3)]);
            },
            child: Container(
              height: 66.h,
              padding: EdgeInsets.all(6.w),
              decoration: BoxDecoration(
                color: t.card.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(28.r),
                border: Border.all(color: t.line.withValues(alpha: 0.9)),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: t.isDark ? 0.42 : 0.14,
                    ),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Stack(
                children: <Widget>[
                  AnimatedPositioned(
                    duration: _dragIndex == null
                        ? const Duration(milliseconds: 300)
                        : Duration.zero,
                    curve: Curves.easeOutCubic,
                    left: 6.w + width - (index + 1) * slot,
                    top: 6.w,
                    bottom: 6.w,
                    width: slot,
                    child: Container(
                      decoration: BoxDecoration(
                        color: t.soft,
                        borderRadius: BorderRadius.circular(22.r),
                        border: Border.all(
                          color: t.pri.withValues(alpha: 0.16),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: <Widget>[
                      for (var i = 0; i < _items.length; i++)
                        Expanded(
                          child: GestureDetector(
                            onTap: () => widget.onChanged(HomeTab.values[i]),
                            behavior: HitTestBehavior.opaque,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                NavIcon(
                                  glyph: _items[i].$1,
                                  active: widget.tab.index == i,
                                  color: widget.tab.index == i
                                      ? t.pri
                                      : t.muted,
                                  size: 23.w,
                                ),
                                SizedBox(height: 3.h),
                                Text(
                                  _items[i].$2,
                                  style: TextStyle(
                                    fontSize: 10.5.sp,
                                    fontWeight: widget.tab.index == i
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: widget.tab.index == i
                                        ? t.pri
                                        : t.muted,
                                  ),
                                ),
                              ],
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
      ),
    );
  }
}
