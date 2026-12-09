import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/placeholder/placeholder_data.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One notification, exactly as the HTML prototype's `dummyNotifs()`
/// renders it: icon, coloured tile, title, kind pill, time, unread.
class _Notif {
  const _Notif({
    required this.icon,
    required this.tileBg,
    required this.tileFg,
    required this.tileBgDark,
    required this.tileFgDark,
    required this.kind,
    required this.time,
    required this.title,
    required this.unread,
  });

  final IconData icon;
  final Color tileBg;
  final Color tileFg;

  /// Dark-mode tile colours: the light tints above are unreadable as
  /// pale boxes on a dark card, so each kind keeps its own dark tint
  /// (emerald / gold / orange / soft) instead of collapsing to one
  /// soft tile for every kind.
  final Color tileBgDark;
  final Color tileFgDark;
  final String kind;
  final String time;
  final String title;
  final bool unread;
}

/// DEMO DATA ONLY — copied from the HTML prototype's dummyNotifs().
// TODO(provider): wire to the repo's notifications provider; never ship as
/// real data.
List<_Notif> _demoNotifs(AppLocalizations l10n) => <_Notif>[
  _Notif(
    icon: LucideIcons.check,
    tileBg: const Color(0xFFDCF2E7),
    tileFg: const Color(0xFF0D6B4A),
    tileBgDark: KhatwaColors.darkSoft,
    tileFgDark: KhatwaColors.emeraldDark,
    kind: l10n.notifKindWrd,
    time: l10n.notifTimeQblSaaa,
    title: l10n.notifTitleAnhaAhmdAlkhtybWrdh,
    unread: true,
  ),
  _Notif(
    icon: LucideIcons.gavel,
    tileBg: const Color(0xFFF6E9CC),
    tileFg: const Color(0xFF7A5412),
    tileBgDark: KhatwaColors.goldSoftDark,
    tileFgDark: KhatwaColors.goldTextDark,
    kind: l10n.bidWord,
    time: l10n.notifTimeQblSaatyn,
    title: l10n.notifTitleZaydYwsfNasr4,
    unread: true,
  ),
  _Notif(
    icon: LucideIcons.flame,
    tileBg: const Color(0xFFFDEEE2),
    tileFg: const Color(0xFFB45309),
    tileBgDark: const Color(0xFF3A2415),
    tileFgDark: const Color(0xFFE8A25A),
    kind: l10n.notifKindSlsla,
    time: '6 صباحًا',
    title: l10n.notifTitleSlsltk24YwmaWrd,
    unread: true,
  ),
  _Notif(
    icon: LucideIcons.clock,
    tileBg: const Color(0xFFE2EFEA),
    tileFg: const Color(0xFF0E5A4F),
    tileBgDark: KhatwaColors.darkSoft,
    tileFgDark: KhatwaColors.emeraldDark,
    kind: l10n.notifKindTdhkyr,
    time: l10n.yesterday,
    title: l10n.notifTitleTdhkyrWrdHlqaAlaayla,
    unread: false,
  ),
];

/// Notifications — faithful rebuild of the HTML prototype's
/// `#notifSheet`: a BOTTOM SHEET that slides up from the bottom
/// (HTML `.sheet`: card background, radius 26px top, padding
/// 12px 20px 22px, max-height 86%, translateY(105%) → 0 in .34s),
/// NOT a full screen. Grab handle 44×5, header with bell icon +
/// "الإشعارات" + "تعليم الكل كمقروء" pill (visible only while
/// there are unread notifications); cards in a 9px grid — 14px
/// padding, radius 18, 1px line border; an unread card has a soft
/// background and transparent border, its title bold; 46px icon
/// tile (radius 15), kind pill (11px bold) + time with a clock
/// icon, and a 9px red unread dot with a soft red ring.
///
/// Behaviour (HTML `renderNotifs`): tapping a notification marks
/// it read and re-renders; "تعليم الكل كمقروء" marks all read.
/// Empty state: bell icon + "لا إشعارات بعد" + explanatory text.
/// Press feedback is scale .985 (HTML `.notif:active`).
///
/// Open it with [NotificationsScreen.show] — the bell in the top
/// bar calls that; never push this widget as a route.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  /// Opens the notifications bottom sheet, exactly like the HTML
  /// `openSheet("#notifSheet")` (overlay + sheet sliding up).
  /// The shared [showKhatwaSheet] owns the sizing (content-sized
  /// up to 86% of the screen, then scrolling inside), the grab
  /// handle, the padding and the .34s HTML entrance.
  static Future<void> show(BuildContext context) {
    return showKhatwaSheet<void>(
      context,
      builder: (_) => const NotificationsScreen(),
    );
  }

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with SingleTickerProviderStateMixin {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  late List<bool> _unread;
  bool _seededUnread = false;

  /// Staggered entrance (HTML `rowIn`): rows fade + slide in.
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  @override
  void initState() {
    super.initState();
    _entrance.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Seed the read/unread flags once. Localizations are not
    // available in initState, so this lives here.
    if (!_seededUnread) {
      _seededUnread = true;
      _unread = _demoNotifs(AppLocalizations.of(context))
          .map((n) => n.unread)
          .toList();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  int get _unreadCount => _unread.where((u) => u).length;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;

    // Sheet content (HTML `.sheet`): the shared showKhatwaSheet
    // shell owns the grab handle, the 12/20/22 padding and the
    // scrolling, so this is a plain Column sized to its content —
    // a ListView here would stretch the sheet to the full 86%
    // and leave empty space below short content.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Header (HTML `.notif-head`): bell + title + mark-all pill.
        Row(
          children: <Widget>[
            Icon(LucideIcons.bell, size: 22, color: pri),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                l10n.notifications,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
            if (_unreadCount > 0)
              KhatwaPressScale(
                pressedScale: 0.95,
                child: Material(
                  color: soft,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      setState(
                        () =>
                            _unread = List<bool>.filled(_unread.length, false),
                      );
                      // Sync the Today bell badge (it reads
                      // NotificationsStore.unreadCount).
                      NotificationsStore.markAllRead();
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 42),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        l10n.markAllRead,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: pri,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        // Subtitle (HTML `.ssub`): margin 6px 2px 14px.
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 14),
          child: Text(
            l10n.latestFromGroups,
            style: TextStyle(
              fontSize: 13,
              color: muted,
              height: 1.85,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ),
        if (_demoNotifs(l10n).isEmpty)
          _EmptyState(ink: ink, muted: muted, pri: pri)
        else
          ...List<Widget>.generate(_demoNotifs(l10n).length, (i) {
            final notif = _demoNotifs(l10n)[i];
            final unread = _unread[i];
            final Animation<double> delay = CurvedAnimation(
              parent: _entrance,
              curve: Interval(
                (i * 0.12).clamp(0, 0.6),
                1,
                curve: Curves.easeOut,
              ),
            );
            return AnimatedBuilder(
              animation: delay,
              builder: (context, child) {
                return Opacity(
                  opacity: delay.value,
                  child: Transform.translate(
                    offset: Offset(0, 8 * (1 - delay.value)),
                    child: child,
                  ),
                );
              },
              child: Padding(
                padding: EdgeInsets.only(
                  // HTML .notif: margin-bottom 10.
                  bottom: i == _demoNotifs(l10n).length - 1 ? 0 : 10,
                ),
                child: _NotifCard(
                  notif: notif,
                  unread: unread,
                  cardColor: card,
                  lineColor: line,
                  softColor: soft,
                  inkColor: ink,
                  mutedColor: muted,
                  priColor: pri,
                  onTap: () {
                    // Sync the Today bell badge (it reads
                    // NotificationsStore.unreadCount).
                    if (_unread[i]) NotificationsStore.markOneRead();
                    setState(() => _unread[i] = false);
                  },
                ),
              ),
            );
          }),
      ],
    );
  }
}

/// One notification card (HTML `.notif`): flat, 1px border, no
/// shadow — the HTML has no shadow here. Unread: soft background,
/// transparent border, bold title.
class _NotifCard extends StatelessWidget {
  const _NotifCard({
    required this.notif,
    required this.unread,
    required this.cardColor,
    required this.lineColor,
    required this.softColor,
    required this.inkColor,
    required this.mutedColor,
    required this.priColor,
    required this.onTap,
  });

  final _Notif notif;
  final bool unread;
  final Color cardColor;
  final Color lineColor;
  final Color softColor;
  final Color inkColor;
  final Color mutedColor;
  final Color priColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // HTML dark rule: .screen[data-theme="dark"] .notif .nic uses
    // a soft bg + pri icon for EVERY tile, ignoring the demo
    // colours (the light theme keeps the per-kind colours).
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return KhatwaPressScale(
      pressedScale: 0.985,
      child: Material(
        color: unread ? softColor : cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: unread ? Colors.transparent : lineColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: isDark ? notif.tileBgDark : notif.tileBg,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    notif.icon,
                    size: 22,
                    color: isDark ? notif.tileFgDark : notif.tileFg,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        notif.title,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.65,
                          fontWeight: unread
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: inkColor,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: unread ? cardColor : softColor,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              notif.kind,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: priColor,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                LucideIcons.clock,
                                size: 13,
                                color: mutedColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                notif.time,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: mutedColor,
                                  fontFamily: AppTheme.fontFamily,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (unread) ...<Widget>[
                  const SizedBox(width: 8),
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: KhatwaColors.danger,
                      shape: BoxShape.circle,
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: KhatwaColors.danger.withValues(alpha: 0.16),
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty state (HTML `.notif-empty`): bell icon, bold title,
/// explanatory text.
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.ink,
    required this.muted,
    required this.pri,
  });

  final Color ink;
  final Color muted;
  final Color pri;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 26, 10, 14),
      child: Column(
        children: <Widget>[
          Icon(LucideIcons.bell, size: 40, color: pri),
          const SizedBox(height: 8),
          Text(
            l10n.noNotificationsTitle,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.noNotificationsDetail,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.9,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}
