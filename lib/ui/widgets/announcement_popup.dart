import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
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
    await showAnnouncementPopup(context, announcement: announcement);
    try {
      await ref
          .read(notificationsRepositoryProvider)
          .markRead(ids: <int>[announcement.id]);
    } on Object {
      // Marking failed: it shows once more next time. Losing it would be worse
      // than repeating it.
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
    pageBuilder: (context, _, _) => _AnnouncementCard(
      title: announcement.title,
      body: announcement.body,
      onClose: () => Navigator.of(context).pop(),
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
        margin: const EdgeInsets.symmetric(horizontal: 26),
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: t.line),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x4D05140F),
              blurRadius: 60,
              offset: Offset(0, 26),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: t.goldSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(LucideIcons.bell, size: 21, color: t.goldText),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13,
                height: 1.9,
                color: t.muted,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 48,
              child: TextButton(
                onPressed: onClose,
                style: TextButton.styleFrom(
                  backgroundColor: t.soft,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
                  ),
                ),
                child: Text(
                  l10n.adminDashAnnouncementOk,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: t.pri,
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
