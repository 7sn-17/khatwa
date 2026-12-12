import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/permission_prompt_provider.dart';
import 'package:khatwa/logic/providers/push_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// Explains — and only then asks for — the two permissions the app needs.
///
/// Runs once at the start of the first session after sign-in, from the shell:
///
/// 1. **Notifications.** The app says what they are for, then — only if the
///    member agrees — the Android permission dialog appears.
/// 2. **Exact alarms.** The wird reminder fires at a Damascus wall-clock time,
///    which Android 12+ only guarantees with this access. Its own reason comes
///    first, and «فتح الإعدادات» takes the member to the system screen.
///
/// Asking from the reminders sub-screen (where it used to happen) surprised
/// people in the middle of a settings screen — the surest way to get a
/// permission refused. A permission that is already granted skips its dialog,
/// an answer is never asked twice, and nothing here blocks a screen or throws.
Future<void> presentFirstRunPermissionPrompts(
  BuildContext context,
  WidgetRef ref,
) async {
  final store = ref.read(permissionPromptStoreProvider);

  if (!store.notificationsShown()) {
    await store.setNotificationsShown(true);
    final push = ref.read(pushServiceProvider);
    if (!await push.notificationsAllowed()) {
      if (!context.mounted) return;
      final l10n = AppLocalizations.of(context);
      final agreed = await showKhatwaConfirm(
        context,
        icon: Lu.bell,
        title: l10n.remindersPermissionTitle,
        message: l10n.remindersPermissionBody,
        confirmLabel: l10n.remindersPermissionAllow,
        cancelLabel: l10n.remindersPermissionLater,
      );
      if (agreed == true) await push.requestPermission();
    }
  }

  if (!store.alarmsShown()) {
    await store.setAlarmsShown(true);
    final reminders = ref.read(reminderServiceProvider);
    if (!await reminders.exactAlarmsAllowed()) {
      if (!context.mounted) return;
      final l10n = AppLocalizations.of(context);
      final agreed = await showKhatwaConfirm(
        context,
        icon: Lu.timer,
        title: l10n.alarmsPromptTitle,
        message: l10n.alarmsPromptBody,
        confirmLabel: l10n.alarmsPromptAllow,
        cancelLabel: l10n.remindersPermissionLater,
      );
      if (agreed == true) await reminders.requestExactAlarmsPermission();
    }
  }
}
