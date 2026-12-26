import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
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
