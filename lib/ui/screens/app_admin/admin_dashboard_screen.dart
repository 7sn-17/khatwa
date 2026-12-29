import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/ui/screens/app_admin/admin_badges_section.dart';
import 'package:khatwa/ui/screens/app_admin/admin_sections.dart';
import 'package:khatwa/ui/screens/app_admin/admin_widgets.dart';
import 'package:khatwa/ui/screens/reports/reports_penalties_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The seven sections of the app-admin dashboard (spec §4).
enum AdminSection {
  /// The four headline numbers.
  stats,

  /// Groups: search, list/grid, and full authority over one group.
  groups,

  /// Users: search, list/grid, and one ban action.
  users,

  /// Verification badge copy and the automatic leader-blue switch.
  badges,

  /// Member-limit increase requests.
  requests,

  /// Reports and the penalties they settle into, across every group.
  reports,

  /// One message to everyone.
  broadcast,
}

/// «لوحة تحكم المشرف» — one screen, sections switched from a menu that is
/// *revealed* behind the content rather than drawn over it.
///
/// Reachable only when the server says the caller is the app admin
/// (`my_app_admin`), and every read and write inside it is refused by the
/// server for anyone else — the hidden entry point is convenience, never the
/// security boundary.
///
/// Cost: only the pending count is read on open. A section reads its own data
/// when it is first shown and keeps it for the session; the list/grid toggle
/// and the request filters are free, and there is no polling anywhere.
class AdminDashboardScreen extends ConsumerStatefulWidget {
  /// Creates the dashboard. [initialSection] opens one section directly (used
  /// when an app-admin report notice is tapped).
  const AdminDashboardScreen({
    this.initialSection = AdminSection.stats,
    super.key,
  });

  /// The section shown first.
  final AdminSection initialSection;

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _menu = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  late AdminSection _section = widget.initialSection;

  /// The sections that have been shown at least once. An unvisited section is
  /// never built, so it never loads anything — and a visited one stays mounted,
  /// which is what keeps its scroll, search and view mode for the session.
  late final Set<AdminSection> _visited = <AdminSection>{widget.initialSection};

  @override
  void dispose() {
    _menu.dispose();
    super.dispose();
  }

  void _toggleMenu() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _menu.value = _menu.value > 0.5 ? 0 : 1;
      return;
    }
    if (_menu.value > 0.5) {
      _menu.animateBack(0, curve: Curves.easeOutCubic);
    } else {
      _menu.animateTo(1, curve: Curves.easeOutCubic);
    }
  }

  void _closeMenu() {
    if (_menu.value == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _menu.value = 0;
    } else {
      _menu.animateBack(0, curve: Curves.easeOutCubic);
    }
  }

  void _select(AdminSection section) {
    setState(() {
      _section = section;
      _visited.add(section);
    });
    _closeMenu();
  }

  String _title(AppLocalizations l10n) => switch (_section) {
    AdminSection.stats => l10n.adminDashStats,
    AdminSection.groups => l10n.adminDashGroups,
    AdminSection.users => l10n.adminDashUsers,
    AdminSection.badges => l10n.adminDashBadges,
    AdminSection.requests => l10n.adminDashRequests,
    AdminSection.reports => l10n.reportsPenaltiesTitle,
    AdminSection.broadcast => l10n.adminDashBroadcast,
  };

  IconData _icon(AdminSection section) => switch (section) {
    AdminSection.stats => LucideIcons.trendingUp,
    AdminSection.groups => LucideIcons.usersRound,
    AdminSection.users => LucideIcons.users,
    AdminSection.badges => LucideIcons.badgeCheck,
    AdminSection.requests => LucideIcons.circleAlert,
    AdminSection.reports => LucideIcons.gavel,
    AdminSection.broadcast => LucideIcons.send,
  };

  Widget _body(AdminSection section) => switch (section) {
    AdminSection.stats => AdminStatsSection(
      onOpenRequests: () => _select(AdminSection.requests),
    ),
    AdminSection.groups => const AdminGroupsSection(),
    AdminSection.users => const AdminUsersSection(),
    AdminSection.badges => const AdminBadgesSection(),
    AdminSection.requests => const AdminRequestsSection(),
    AdminSection.reports => const ReportsPenaltiesBody(embedded: true),
    AdminSection.broadcast => const AdminBroadcastSection(),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    _menu.duration = reduce ? Duration.zero : const Duration(milliseconds: 340);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final size = MediaQuery.sizeOf(context);
    final menuWidth = size.width * 0.74;
    final pending = ref.watch(appAdminPendingCountProvider).value ?? 0;
    final sectionMs = reduce
        ? Duration.zero
        : const Duration(milliseconds: 200);

    return Scaffold(
      backgroundColor: t.bg,
      body: AnimatedBuilder(
        animation: _menu,
        builder: (context, _) {
          final progress = reduce
              ? (_menu.value > 0.5 ? 1.0 : 0.0)
              : _menu.value;
          final shift = (rtl ? -1 : 1) * menuWidth * progress * 0.92;
          return Stack(
            children: <Widget>[
              PositionedDirectional(
                top: 0,
                bottom: 0,
                start: 0,
                width: menuWidth,
                child: _AdminMenu(
                  progress: progress,
                  section: _section,
                  pending: pending,
                  onSelect: _select,
                  iconFor: _icon,
                ),
              ),
              Transform.translate(
                offset: Offset(shift, 0),
                child: Transform.scale(
                  scale: 1 - 0.06 * progress,
                  child: GestureDetector(
                    onTap: progress > 0.02 ? _closeMenu : null,
                    onHorizontalDragUpdate: (details) {
                      final delta = (rtl ? -1 : 1) * details.delta.dx;
                      _menu.value = (_menu.value + delta / menuWidth).clamp(
                        0.0,
                        1.0,
                      );
                    },
                    onHorizontalDragEnd: (_) {
                      if (_menu.value > 0.5) {
                        if (reduce) {
                          _menu.value = 1;
                        } else {
                          _menu.animateTo(1, curve: Curves.easeOutCubic);
                        }
                      } else {
                        _closeMenu();
                      }
                    },
                    child: AbsorbPointer(
                      absorbing: progress > 0.5,
                      child: Container(
                        decoration: BoxDecoration(
                          color: t.bg,
                          borderRadius: BorderRadius.circular(24 * progress),
                          boxShadow: progress > 0.01
                              ? const <BoxShadow>[
                                  BoxShadow(
                                    color: Color(0x3305140F),
                                    blurRadius: 34,
                                    offset: Offset(0, 12),
                                  ),
                                ]
                              : null,
                        ),
                        clipBehavior: Clip.antiAlias,
                        // The header must never sit under the status bar: the
                        // panel is the whole screen.
                        child: SafeArea(
                          child: Column(
                            children: <Widget>[
                              _Header(
                                title: _title(l10n),
                                progress: progress,
                                pending: pending,
                                onMenu: _toggleMenu,
                                onClose: () => Navigator.of(context).maybePop(),
                              ),
                              Expanded(
                                child: Stack(
                                  children: <Widget>[
                                    for (final section in AdminSection.values)
                                      if (_visited.contains(section))
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            ignoring: section != _section,
                                            child: AnimatedOpacity(
                                              opacity: section == _section
                                                  ? 1
                                                  : 0,
                                              duration: sectionMs,
                                              curve: Curves.easeOutCubic,
                                              child: AnimatedSlide(
                                                offset: section == _section
                                                    ? Offset.zero
                                                    : const Offset(0, 0.012),
                                                duration: sectionMs,
                                                curve: Curves.easeOutCubic,
                                                child: _body(section),
                                              ),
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
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The header, part of the moving panel so it travels with it.
class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.progress,
    required this.pending,
    required this.onMenu,
    required this.onClose,
  });

  final String title;
  final double progress;
  final int pending;
  final VoidCallback onMenu;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 4),
      child: Row(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              IconButton(
                onPressed: onMenu,
                tooltip: l10n.adminDashMenu,
                icon: AnimatedSwitcher(
                  duration: KhatwaMotion.control,
                  transitionBuilder: (child, animation) => RotationTransition(
                    turns: Tween<double>(
                      begin: 0.75,
                      end: 1,
                    ).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: Icon(
                    progress > 0.5 ? LucideIcons.x : LucideIcons.menu,
                    key: ValueKey<bool>(progress > 0.5),
                    size: 22,
                    color: t.ink,
                  ),
                ),
              ),
              if (pending > 0)
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: t.gold,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
          ),
          IconButton(
            onPressed: onClose,
            tooltip: l10n.adminDashClose,
            icon: Icon(LucideIcons.arrowLeft, size: 20, color: t.muted),
          ),
        ],
      ),
    );
  }
}

/// The menu, revealed behind the panel. It never slides over the content and is
/// never covered by a scrim sheet.
class _AdminMenu extends StatelessWidget {
  const _AdminMenu({
    required this.progress,
    required this.section,
    required this.pending,
    required this.onSelect,
    required this.iconFor,
  });

  final double progress;
  final AdminSection section;
  final int pending;
  final ValueChanged<AdminSection> onSelect;
  final IconData Function(AdminSection) iconFor;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final labels = <AdminSection, String>{
      AdminSection.stats: l10n.adminDashStats,
      AdminSection.groups: l10n.adminDashGroups,
      AdminSection.users: l10n.adminDashUsers,
      AdminSection.badges: l10n.adminDashBadges,
      AdminSection.requests: l10n.adminDashRequests,
      AdminSection.reports: l10n.reportsPenaltiesTitle,
      AdminSection.broadcast: l10n.adminDashBroadcast,
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 18, 10, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, bottom: 16),
              child: Text(
                l10n.adminDashTitle,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: t.muted,
                ),
              ),
            ),
            for (var i = 0; i < AdminSection.values.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                // Each item fades and settles a little later than the one
                // above it: a 30 ms stagger without a second animation.
                child: Opacity(
                  opacity: progress.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, (1 - progress) * (6 + i * 2.0)),
                    child: _MenuTile(
                      label: labels[AdminSection.values[i]]!,
                      icon: iconFor(AdminSection.values[i]),
                      selected: section == AdminSection.values[i],
                      badge: AdminSection.values[i] == AdminSection.requests
                          ? pending
                          : 0,
                      onTap: () => onSelect(AdminSection.values[i]),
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

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Material(
      color: selected ? t.soft : Colors.transparent,
      borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 19, color: selected ? t.pri : t.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? t.ink : t.muted,
                  ),
                ),
              ),
              if (badge > 0)
                Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: t.goldSoft,
                    borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
                  ),
                  child: Text(
                    '$badge',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: t.goldText,
                      fontFeatures: kAdminTabular,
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
