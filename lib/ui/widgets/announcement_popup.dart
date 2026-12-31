import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/gregorian_date.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/ranking_board.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/open_ranking_provider.dart';
import 'package:khatwa/ui/screens/ranking/ranking_screen.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Presents whatever in-app announcements are waiting, oldest first.
///
/// Both the app admin's broadcast and a member-limit decision arrive this way
/// (spec §9.4, §10). They are read from the queue the server already keeps —
/// `my_popup_notifications` — so "shown once" is simply "not read yet": each
/// popup marks its row read when it is dismissed, so it never appears again.
///
/// Cost: **one** small read per app entry, and nothing on a screen change, a
/// tab switch or a resume in the same session. Called from the shell's first
/// frame, so its context is inside the Navigator and the dialogs have a place
/// to go.
///
/// Fail-soft throughout on purpose: an announcement must never block the app.
Future<void> presentWaitingAnnouncements(
  BuildContext context,
  WidgetRef ref,
) async {
  // Never stack on top of another window: on a launch that also has an update
  // dialog or a patch card, that one is answered first.
  for (var attempt = 0; attempt < 6; attempt++) {
    if (!context.mounted) return;
    final navigator = Navigator.maybeOf(context);
    if (navigator == null || !navigator.canPop()) break;
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }
  if (!context.mounted) return;

  final List<PopupAnnouncement> waiting;
  try {
    waiting = await ref.read(popupAnnouncementsProvider.future);
  } on Object {
    return;
  }

  for (final announcement in waiting) {
    if (!context.mounted) return;
    var viewRanking = false;
    if (announcement.type == 'season_announcement') {
      viewRanking = await showSeasonAnnouncementPopup(
        context,
        announcement: announcement,
      );
    } else {
      await showAnnouncementPopup(context, announcement: announcement);
    }
    try {
      await ref
          .read(notificationsRepositoryProvider)
          .markRead(ids: <int>[announcement.id]);
    } on Object {
      // Marking failed: it shows once more next time. Losing it would be worse
      // than repeating it.
    }
    if (viewRanking && context.mounted) {
      ref.read(openRankingProvider.notifier).request();
      return;
    }
  }
}

/// Shows one announcement, centred, over a calm dim.
///
/// The card carries one dismiss button, «حسناً»; tapping outside closes it too,
/// and either way it counts as seen.
Future<void> showAnnouncementPopup(
  BuildContext context, {
  required PopupAnnouncement announcement,
}) {
  final l10n = AppLocalizations.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final reduce = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: l10n.adminDashAnnouncementOk,
    // Light mode takes a lighter dim than dark, so it never reads as a black
    // screen (the same pair every dialog in the app uses).
    barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
    transitionDuration: reduce
        ? Duration.zero
        : const Duration(milliseconds: 240),
    // A transparency Material: without one, every Text on this page inherits
    // Flutter's yellow, double-underlined error style (see showKhatwaBusy).
    pageBuilder: (context, _, _) => Material(
      type: MaterialType.transparency,
      child: _AnnouncementCard(
        title: announcement.title,
        body: announcement.body,
        onClose: () => Navigator.of(context).pop(),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.03),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({
    required this.title,
    required this.body,
    required this.onClose,
  });

  final String title;
  final String body;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        constraints: const BoxConstraints(maxWidth: 340),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
        decoration: BoxDecoration(
          // The app's own hero surface, in both modes: an announcement is the
          // app talking, so it wears the brand's emerald rather than a plain
          // white card that reads like a system dialog.
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[t.hero, KhatwaColors.heroDeep],
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: t.gold.withValues(alpha: 0.7)),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x6605140F),
              blurRadius: 48,
              offset: Offset(0, 20),
            ),
          ],
        ),
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    shape: BoxShape.circle,
                    border: Border.all(color: t.gold.withValues(alpha: 0.55)),
                  ),
                  child: Icon(LucideIcons.bell, size: 21, color: t.gold),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  height: 1.45,
                  color: KhatwaColors.darkInk,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13,
                  height: 1.75,
                  color: KhatwaColors.darkInk.withValues(alpha: 0.78),
                ),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: ElevatedButton(
                  onPressed: onClose,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: t.gold,
                    foregroundColor: const Color(0xFF1B1405),
                    elevation: 0,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
                    ),
                  ),
                  child: Text(
                    l10n.adminDashAnnouncementOk,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1B1405),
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

/// Shows the rich end-of-period announcement (top three points of the month
/// and/or week). Returns true when the member chose «عرض التصنيف».
Future<bool> showSeasonAnnouncementPopup(
  BuildContext context, {
  required PopupAnnouncement announcement,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final reduce = MediaQuery.disableAnimationsOf(context);
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: AppLocalizations.of(context).close,
    barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
    transitionDuration: reduce
        ? Duration.zero
        : const Duration(milliseconds: 240),
    pageBuilder: (dialogContext, _, _) => Material(
      type: MaterialType.transparency,
      child: Center(
        child: _SeasonAnnouncementCard(
          announcement: announcement,
          onClose: () => Navigator.of(dialogContext).pop(false),
          onViewRanking: () => Navigator.of(dialogContext).pop(true),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.03),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
  return result ?? false;
}

class _SeasonAnnouncementCard extends ConsumerWidget {
  const _SeasonAnnouncementCard({
    required this.announcement,
    required this.onClose,
    required this.onViewRanking,
  });

  final PopupAnnouncement announcement;
  final VoidCallback onClose;
  final VoidCallback onViewRanking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final myId = ref.watch(accountUserProvider)?.id ?? '';
    final periods = _periods(announcement);
    final hasMonth = periods.any((p) => p['period'] == 'monthly');
    final hasWeek = periods.any((p) => p['period'] == 'weekly');
    final monthLabel = _monthPeriodLabel(periods);
    final weekLabel = _weekPeriodLabel(periods);
    final title = hasMonth && hasWeek
        ? (monthLabel != null
              ? l10n.seasonAnnouncementTitleBoth(monthLabel)
              : l10n.seasonAnnouncementTitleBothPlain)
        : hasMonth
        ? (monthLabel != null
              ? l10n.seasonAnnouncementTitleMonth(monthLabel)
              : l10n.seasonAnnouncementTitleMonthPlain)
        : (weekLabel != null
              ? l10n.seasonAnnouncementTitleWeekRange(weekLabel)
              : l10n.seasonAnnouncementTitleWeek);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      constraints: BoxConstraints(maxWidth: 380, maxHeight: maxHeight),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x6105140F),
            blurRadius: 56,
            offset: Offset(0, 24),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: t.soft,
                  shape: BoxShape.circle,
                ),
                child: Icon(LucideIcons.trophy, size: 20, color: t.pri),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                    height: 1.35,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 34,
                height: 34,
                child: Material(
                  color: t.soft,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onClose,
                    child: Semantics(
                      button: true,
                      label: l10n.close,
                      child: Icon(LucideIcons.x, size: 16, color: t.muted),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < periods.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: 16),
                    _SeasonPeriodSection(period: periods[i], myId: myId),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: KhatwaButton(
                  label: l10n.close,
                  kind: KhatwaButtonKind.soft,
                  height: 46,
                  fontSize: 13.5,
                  expand: true,
                  onPressed: onClose,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: KhatwaButton(
                  label: l10n.seasonAnnouncementViewRanking,
                  icon: LucideIcons.trophy,
                  kind: KhatwaButtonKind.gold,
                  height: 46,
                  fontSize: 13.5,
                  expand: true,
                  onPressed: onViewRanking,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SeasonPeriodSection extends StatelessWidget {
  const _SeasonPeriodSection({required this.period, required this.myId});

  final Map<String, Object?> period;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final monthly = period['period'] == 'monthly';
    final monthLabel = monthly
        ? _monthPeriodLabel(<Map<String, Object?>>[period])
        : null;
    final weekLabel = monthly
        ? null
        : _weekPeriodLabel(<Map<String, Object?>>[period]);
    final periodTitle = monthly
        ? (monthLabel != null
              ? l10n.seasonAnnouncementMonthChampion(monthLabel)
              : l10n.seasonAnnouncementMonth)
        : l10n.seasonAnnouncementWeek;
    final periodSub = monthly
        ? l10n.seasonAnnouncementMonthSub
        : (weekLabel ?? l10n.seasonAnnouncementWeekSub);
    final rows = _topRows(period, myId);
    final podium = <int, List<RankingBoardRow>>{
      1: <RankingBoardRow>[],
      2: <RankingBoardRow>[],
      3: <RankingBoardRow>[],
    };
    RankingBoardRow? mine;
    for (final row in rows) {
      if (row.place >= 1 && row.place <= 3) {
        podium[row.place]!.add(row);
        if (row.isMe) mine = row;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          periodTitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: t.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          periodSub,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 12,
            height: 1.6,
            color: t.muted,
          ),
        ),
        if (mine != null) ...<Widget>[
          const SizedBox(height: 8),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: t.gold.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: t.gold.withValues(alpha: 0.55)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(LucideIcons.star, size: 14, color: t.goldText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      l10n.seasonAnnouncementYouTop(mine.place),
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (rows.isEmpty)
          Text(
            l10n.noRankingYet,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13,
              color: t.muted,
            ),
          )
        else
          RankingPodium(
            first: podium[1]!,
            second: podium[2]!,
            third: podium[3]!,
            topLine: l10n.seasonAnnouncementPodiumLine,
            topIcon: LucideIcons.trophy,
            valueIcon: LucideIcons.star,
            unitLabel: l10n.rankUnitPoints,
            onTap: (_) {},
          ),
      ],
    );
  }
}

String? _monthPeriodLabel(List<Map<String, Object?>> periods) {
  for (final period in periods) {
    if (period['period'] != 'monthly') continue;
    final day =
        GregorianDate.parseDay(period['end_day']) ??
        GregorianDate.parseDay(period['start_day']);
    if (day != null) return GregorianDate.monthYear(day);
  }
  return null;
}

String? _weekPeriodLabel(List<Map<String, Object?>> periods) {
  for (final period in periods) {
    if (period['period'] != 'weekly') continue;
    final start = GregorianDate.parseDay(period['start_day']);
    final end = GregorianDate.parseDay(period['end_day']);
    if (start != null && end != null) {
      return GregorianDate.dateRange(start, end);
    }
  }
  return null;
}

List<Map<String, Object?>> _periods(PopupAnnouncement announcement) {
  final raw = announcement.data['periods'];
  if (raw is! List) return const <Map<String, Object?>>[];
  return <Map<String, Object?>>[
    for (final item in raw)
      if (item is Map) Map<String, Object?>.from(item),
  ];
}

List<RankingBoardRow> _topRows(Map<String, Object?> period, String myId) {
  final raw = period['top'];
  if (raw is! List) return const <RankingBoardRow>[];
  final rows = <RankingBoardRow>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final map = Map<String, Object?>.from(item);
    final userId = '${map['user_id'] ?? ''}';
    rows.add(
      RankingBoardRow(
        userId: userId,
        displayName: '${map['display_name'] ?? ''}',
        avatarUrl: map['avatar_url'] as String?,
        place: (map['place'] as num?)?.toInt() ?? 0,
        value: (map['points'] as num?)?.toInt() ?? 0,
        movement: 0,
        activeDays: 0,
        pages: 0,
        isMe: userId.isNotEmpty && userId == myId,
      ),
    );
  }
  rows.sort((a, b) {
    final byPlace = a.place.compareTo(b.place);
    if (byPlace != 0) return byPlace;
    final byValue = b.value.compareTo(a.value);
    if (byValue != 0) return byValue;
    return a.userId.compareTo(b.userId);
  });
  return rows;
}
