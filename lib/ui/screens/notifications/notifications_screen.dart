import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/open_admin_reports_provider.dart';
import 'package:khatwa/logic/providers/open_points_deductions_provider.dart';
import 'package:khatwa/logic/providers/open_ranking_provider.dart';
import 'package:khatwa/logic/providers/open_suggestion_provider.dart';
import 'package:khatwa/logic/providers/open_today_provider.dart';
import 'package:khatwa/ui/models/notification_target.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Notifications — the design's `#notifSheet`: a bottom sheet with a header
/// (bell + «الإشعارات» + «تعليم الكل كمقروء» while anything is unread), cards
/// in a 9px grid, per-kind icon tiles, and a kind pill + time on every card.
///
/// **Every row is real.** The list comes from `my_notifications`: the member's
/// own notifications that the server actually sent, with the words it actually
/// sent them (the send-notifications function renders them per type when it
/// delivers the push). A pending or deliberately skipped row never appears, so
/// nothing on this sheet claims something happened that did not.
///
/// Read state lives on the server too (`mark_notifications_read`): tapping a
/// card and «تعليم الكل كمقروء» both wait for the answer, and the bell badge
/// the top bar shows is the server's unread count.
///
/// Open it with [NotificationsScreen.show] — the bell calls that; never push
/// this widget as a route.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  /// Opens the notifications bottom sheet, exactly like the HTML
  /// `openSheet("#notifSheet")` (overlay + sheet sliding up).
  /// [showKhatwaSheet] owns the sizing (content-sized up to 86% of the screen,
  /// then scrolling inside), the grab handle, the padding and the entrance.
  ///
  /// [onRefresh] is the pull-to-refresh the caller wires to the inbox provider;
  /// a sheet without it scrolls exactly as before.
  static Future<void> show(
    BuildContext context, {
    Future<void> Function()? onRefresh,
  }) {
    return showKhatwaSheet<void>(
      context,
      onRefresh: onRefresh,
      builder: (_) => const NotificationsScreen(),
    );
  }

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen>
    with SingleTickerProviderStateMixin {
  /// Localizations for this screen's methods (build declares its own `l10n`,
  /// which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);

  /// Staggered entrance (HTML `rowIn`): rows fade + slide in.
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  /// «تعليم الكل كمقروء» is in flight: the pill counts, so it cannot be sent
  /// twice.
  bool _markingAll = false;

  /// Rows whose own mark is in flight: their dot fades while they wait.
  final Set<int> _marking = <int>{};

  /// The server's refusal, in one clean sentence inside the sheet.
  String? _error;

  @override
  void initState() {
    super.initState();
    _entrance.forward();
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  /// Marks one notification read, then takes the member where it points.
  ///
  /// The read is best-effort and never blocks the journey: a tap that lands on
  /// Today must not wait on the badge. A notice with nowhere to go simply stays
  /// put, marked read.
  Future<void> _open(UiNotification n) async {
    await _markOne(n);
    if (!mounted) return;
    final target = notificationTarget(n.type, groupId: n.groupId);
    if (target.openReports) {
      ref.read(openAdminReportsProvider.notifier).request();
    } else if (target.openBoard) {
      ref.read(openSuggestionProvider.notifier).requestBoard();
    } else if (target.openRanking) {
      ref.read(openRankingProvider.notifier).request();
    } else if (target.openPointsDeductions) {
      ref.read(openPointsDeductionsProvider.notifier).request();
    } else if (target.groupId != null) {
      ref.read(openTodayProvider.notifier).request(groupId: target.groupId);
    } else {
      return;
    }
    // The shell behind the sheet is what consumes the request, so the sheet
    // closes and the destination is revealed.
    await Navigator.of(context).maybePop();
  }

  /// Marks one notification read, then re-reads the list and the bell badge.
  Future<void> _markOne(UiNotification n) async {
    if (!n.unread || _markingAll || _marking.contains(n.id)) return;
    setState(() {
      _marking.add(n.id);
      _error = null;
    });
    try {
      await ref.read(notificationsRepositoryProvider).markRead(ids: [n.id]);
    } on Object {
      if (!mounted) return;
      setState(() {
        _marking.remove(n.id);
        _error = l10n.notifMarkFailed;
      });
      return;
    }
    ref
      ..invalidate(myNotificationsProvider)
      ..invalidate(unreadNotificationsProvider);
    if (!mounted) return;
    setState(() => _marking.remove(n.id));
  }

  /// Marks **every** unread notification read — including any older than the
  /// page this sheet loaded, which is what «الكل» means.
  Future<void> _markAll() async {
    if (_markingAll) return;
    setState(() {
      _markingAll = true;
      _error = null;
    });
    try {
      await ref.read(notificationsRepositoryProvider).markRead();
    } on Object {
      if (!mounted) return;
      setState(() {
        _markingAll = false;
        _error = l10n.notifMarkFailed;
      });
      return;
    }
    ref
      ..invalidate(myNotificationsProvider)
      ..invalidate(unreadNotificationsProvider);
    if (!mounted) return;
    setState(() => _markingAll = false);
  }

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

    // The inbox: auto-dispose, so every open of the sheet reads the truth
    // again.
    final inbox = ref.watch(myNotificationsProvider);
    // Spelled out rather than `?? const []`: in a list element context that
    // widens to `dynamic`, and the mapper needs the real row type.
    final rows = inbox.value;
    final items = <UiNotification>[
      if (rows != null)
        for (final row in rows) uiNotification(row, l10n),
    ];
    final hasUnread = items.any((n) => n.unread);
    final failed = inbox.hasError && !inbox.hasValue;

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
            if (hasUnread)
              KhatwaPressScale(
                pressedScale: 0.95,
                child: Material(
                  color: soft,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _markingAll ? null : () => unawaited(_markAll()),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 42),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      alignment: Alignment.center,
                      child: _markingAll
                          ? KhatwaSpinner(color: pri, size: 14)
                          : Text(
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
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.7,
                fontWeight: FontWeight.w700,
                color: isDark ? const Color(0xFFFCA5A5) : KhatwaColors.danger,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        if (failed)
          _LoadFailed(
            message: l10n.notifLoadFailed,
            ink: ink,
            muted: muted,
            pri: pri,
            onRetry: () => ref.invalidate(myNotificationsProvider),
          )
        else if (!inbox.hasValue)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 34),
            child: Center(child: KhatwaSpinner(color: pri, size: 22)),
          )
        else if (items.isEmpty)
          const _EmptyState()
        else
          ...List<Widget>.generate(items.length, (i) {
            final notif = items[i];
            final delay = CurvedAnimation(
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
                  bottom: i == items.length - 1 ? 0 : 10,
                ),
                child: _NotifCard(
                  notif: notif,
                  busy: _marking.contains(notif.id),
                  cardColor: card,
                  lineColor: line,
                  softColor: soft,
                  inkColor: ink,
                  mutedColor: muted,
                  priColor: pri,
                  onTap: () => unawaited(_open(notif)),
                ),
              ),
            );
          }),
      ],
    );
  }
}

/// One notification card (HTML `.notif`): flat, 1px border, no shadow.
/// Unread: soft background, transparent border, bold title, red dot.
class _NotifCard extends StatelessWidget {
  const _NotifCard({
    required this.notif,
    required this.busy,
    required this.cardColor,
    required this.lineColor,
    required this.softColor,
    required this.inkColor,
    required this.mutedColor,
    required this.priColor,
    required this.onTap,
  });

  final UiNotification notif;

  /// This card's own "mark read" is in flight: the dot fades while it waits, so
  /// it never claims to be read before the server says so.
  final bool busy;
  final Color cardColor;
  final Color lineColor;
  final Color softColor;
  final Color inkColor;
  final Color mutedColor;
  final Color priColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final unread = notif.unread;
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
                      // The server's detail line, when it wrote one: the
                      // prototype's demo strings were a single sentence, real
                      // notifications carry a body, and hiding it would hide
                      // what the member was actually told.
                      if (notif.body.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 3),
                        Text(
                          notif.body,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.7,
                            color: mutedColor,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ],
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
                  AnimatedOpacity(
                    opacity: busy ? 0.35 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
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

/// The list could not be read: one clean sentence and a retry, never a blank
/// sheet that looks like «لا إشعارات».
class _LoadFailed extends StatelessWidget {
  const _LoadFailed({
    required this.message,
    required this.ink,
    required this.muted,
    required this.pri,
    required this.onRetry,
  });

  final String message;
  final Color ink;
  final Color muted;
  final Color pri;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 24, 10, 16),
      child: Column(
        children: <Widget>[
          Icon(LucideIcons.circleAlert, size: 34, color: pri),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.9,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 10),
          KhatwaPressScale(
            pressedScale: 0.96,
            child: Material(
              color: pri,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onRetry,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 9,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    l10n.retry,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Empty state: a quiet illustration instead of a bare glyph, so an inbox
/// with nothing in it reads as calm rather than broken.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KhatwaEmptyState(
      compact: true,
      illustration: 'assets/illustrations/notifications.svg',
      title: l10n.noNotificationsTitle,
      detail: l10n.noNotificationsDetail,
    );
  }
}
