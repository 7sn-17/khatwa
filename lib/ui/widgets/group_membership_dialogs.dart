import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Isolates a user/group name inside an Arabic sentence.
String isolateName(String value) => '\u2068$value\u2069';

/// Concise confirmation before joining/creating while already in a group.
///
/// Centred popup (never a long sheet): title, one line saying the current group
/// will be left automatically, one reassuring line, and تأكيد / إلغاء.
Future<bool> showLeaveCurrentGroupConfirm(
  BuildContext context, {
  required String title,
  required String currentGroupName,
}) async {
  final l10n = AppLocalizations.of(context);
  final result = await showKhatwaDialog<bool>(
    context,
    builder: (dialogContext) {
      final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
      final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
      final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
      final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
      final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
      final onAccent = isDark ? const Color(0xFF07332B) : Colors.white;
      return KhatwaDialogCard(
        icon: LucideIcons.users,
        title: title,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.leaveCurrentGroupLine(isolateName(currentGroupName)),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.75,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.progressStaysLine,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.75,
                fontWeight: FontWeight.w700,
                color: accent,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: TextButton(
                      key: const ValueKey<String>('leaveConfirmCancel'),
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      style: TextButton.styleFrom(
                        backgroundColor: soft,
                        foregroundColor: ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      child: Text(
                        l10n.cancel,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: ElevatedButton(
                      key: const ValueKey<String>('leaveConfirmOk'),
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      style: ElevatedButton.styleFrom(
                        elevation: 0,
                        backgroundColor: accent,
                        foregroundColor: onAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      child: Text(
                        l10n.confirm,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}

/// Refusal popup when the member's page is ahead of the whole target group.
///
/// Visually distinct from the confirmation (danger medallion, one button,
/// no join/cancel pair) so it reads immediately as «you cannot join».
Future<void> showAheadBlockedDialog(
  BuildContext context, {
  required int userPage,
  required int groupPage,
}) {
  final l10n = AppLocalizations.of(context);
  return showKhatwaDialog<void>(
    context,
    builder: (dialogContext) {
      final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
      final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
      final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        constraints: const BoxConstraints(maxWidth: 340),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        decoration: BoxDecoration(
          color: Theme.of(dialogContext).cardColor,
          borderRadius: BorderRadius.circular(26),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x6105140F),
              blurRadius: 56,
              offset: Offset(0, 24),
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
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: KhatwaColors.danger.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    LucideIcons.shieldAlert,
                    size: 25,
                    color: KhatwaColors.danger,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l10n.cannotJoinTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18.5,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.aheadOfGroupReason(userPage, groupPage),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.75,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: ElevatedButton(
                  key: const ValueKey<String>('aheadBlockedOk'),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: KhatwaColors.danger,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  child: Text(
                    l10n.okLabel,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Shared handling for a refused membership: ahead-of-group opens the
/// distinct refusal popup; every other refusal returns false so the caller
/// can show its own one-line error.
Future<bool> showAheadBlockedIfNeeded(
  BuildContext context,
  Object error,
) async {
  if (error is! GroupAheadFailure) return false;
  await showAheadBlockedDialog(
    context,
    userPage: error.userPage,
    groupPage: error.groupPage,
  );
  return true;
}

/// A tiny local carrier so callers can pass parsed page numbers without
/// importing the data layer into UI helper signatures.
class GroupAheadFailure implements Exception {
  const GroupAheadFailure({required this.userPage, required this.groupPage});

  final int userPage;
  final int groupPage;
}
