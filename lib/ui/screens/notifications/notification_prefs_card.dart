import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/adhkar_reminder_provider.dart';
import 'package:khatwa/logic/providers/notification_prefs_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/ui/screens/notifications/reminders_screen.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// «الإشعارات» — what the member wants to be told (Stage C, Part 2).
///
/// The switches live **inline in Settings**, under the «الإشعارات» heading:
/// they used to sit one tap away behind a chevron, which made a two-second
/// decision look like a screen of its own. There are six — the reminders the
/// device sends, then the five kinds the server owns.
///
/// Every switch is real — the server refuses to queue a kind the member turned
/// off (`notification_pref_kind`), so a toggle cannot be a lie — and the two
/// administrative kinds are deliberately NOT here: a warning or a group
/// announcement is not the member's to silence, which is why the card says so
/// under the rows.
///
/// The first row is different in kind: reminders are the device's own schedule,
/// so its switch is local (`reminderMasterProvider`) and its chevron is the one
/// sub-screen left — «تذكيرات الورد» — where the per-group times live, because
/// that is a real piece of UI (six time pickers), not a toggle.
///
/// A switch moves at once and rolls back if the server refuses, and the control
/// is dead while its write is in flight, so a second tap cannot resend it.
class NotificationPrefsCard extends ConsumerStatefulWidget {
  /// Creates the card.
  const NotificationPrefsCard({super.key});

  @override
  ConsumerState<NotificationPrefsCard> createState() =>
      _NotificationPrefsCardState();
}

class _NotificationPrefsCardState extends ConsumerState<NotificationPrefsCard> {
  /// The kind whose write is in flight, or `reminders` for the master switch.
  String? _busy;

  /// One clean sentence for a write that did not stick.
  String? _error;

  /// Writes one server switch and says so when it does not stick.
  Future<void> _setKind(String kind, bool enabled) async {
    setState(() {
      _busy = kind;
      _error = null;
    });
    final ok = await ref
        .read(notificationPrefsProvider.notifier)
        .setKind(kind, enabled);
    if (!mounted) return;
    final failed = AppLocalizations.of(context).notificationsPrefsSaveFailed;
    setState(() {
      _busy = null;
      if (!ok) _error = failed;
    });
  }

  /// Flips the device's master reminder switch.
  Future<void> _setMaster(bool enabled) async {
    setState(() {
      _busy = 'reminders';
      _error = null;
    });
    await ref.read(reminderMasterProvider.notifier).set(enabled);
    if (!mounted) return;
    setState(() => _busy = null);
  }

  /// Flips the one switch that owns all three local adhkar reminders.
  Future<void> _setAdhkar(bool enabled) async {
    setState(() {
      _busy = 'adhkar';
      _error = null;
    });
    await ref.read(adhkarReminderEnabledProvider.notifier).set(enabled);
    if (!mounted) return;
    setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final prefs = ref.watch(notificationPrefsProvider);
    final master = ref.watch(reminderMasterProvider);
    final adhkarReminder = ref.watch(adhkarReminderEnabledProvider);
    final error = _error;
    final failed = l10n.notificationsPrefsFailed;
    final values = prefs.value;

    // The card's own order and its own copy; only the kind names come from the
    // server.
    final rows = <({String kind, String label, String sub, IconData icon})>[
      (
        kind: 'encouragement',
        label: l10n.notificationsEncouragement,
        sub: l10n.notificationsEncouragementSub,
        icon: Lu.heart,
      ),
      (
        kind: 'bidding',
        label: l10n.notificationsBidding,
        sub: l10n.notificationsBiddingSub,
        icon: Lu.trophy,
      ),
      (
        kind: 'friend_finished',
        label: l10n.notificationsFriends,
        sub: l10n.notificationsFriendsSub,
        icon: Lu.users,
      ),
      (
        kind: 'khatmah',
        label: l10n.notificationsKhatmah,
        sub: l10n.notificationsKhatmahSub,
        icon: Lu.bookOpen,
      ),
      (
        kind: 'streak',
        label: l10n.notificationsStreak,
        sub: l10n.notificationsStreakSub,
        icon: Lu.flame,
      ),
    ];

    final localRows = <Widget>[
      SettingRow(
        icon: Lu.bell,
        title: l10n.notificationsReminders,
        subtitle: l10n.notificationsRemindersSub,
        // The design's first row carries both controls: the switch, and the
        // way into the per-group times.
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Switch(
              value: master,
              onChanged: _busy == 'reminders'
                  ? null
                  : (value) => unawaited(_setMaster(value)),
            ),
            SizedBox(width: 6.w),
            Icon(Lu.chevronLeft, size: 16.w, color: t.muted),
          ],
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const RemindersScreen()),
        ),
      ),
      SettingRow(
        icon: Lu.sparkles,
        title: l10n.notificationsAdhkar,
        subtitle: l10n.notificationsAdhkarSub,
        trailing: Switch(
          value: adhkarReminder,
          onChanged: _busy == 'adhkar'
              ? null
              : (value) => unawaited(_setAdhkar(value)),
        ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (values == null)
          // The two local switches belong to this device and must remain
          // usable offline even when the server's kinds cannot be read.
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              RowsCard(children: localRows),
              _LoadingOrFailed(
                failed: prefs.hasError ? failed : null,
                onRetry: () => ref.invalidate(notificationPrefsProvider),
              ),
            ],
          )
        else
          RowsCard(
            children: <Widget>[
              ...localRows,
              for (final row in rows)
                SettingRow(
                  icon: row.icon,
                  title: row.label,
                  subtitle: row.sub,
                  trailing: Switch(
                    // A kind with no stored value is on: the product default,
                    // and what the server does too.
                    value: values[row.kind] ?? true,
                    onChanged: _busy == null
                        ? (value) => unawaited(_setKind(row.kind, value))
                        : null,
                  ),
                ),
            ],
          ),
        if (error != null)
          Padding(
            padding: EdgeInsetsDirectional.only(top: 10.h, start: 4.w),
            child: Text(error, style: KhatwaText.meta(t.danger)),
          ),
      ],
    );
  }
}

/// The waiting state, and the one honest failure line with a retry.
class _LoadingOrFailed extends StatelessWidget {
  const _LoadingOrFailed({required this.failed, required this.onRetry});

  final String? failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final message = failed;
    if (message == null) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 30.h),
        child: Center(child: KhatwaSpinner(color: t.muted)),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 30.h),
      child: Column(
        children: <Widget>[
          Icon(Lu.info, size: 26.w, color: t.muted),
          SizedBox(height: 10.h),
          Text(
            message,
            textAlign: TextAlign.center,
            style: KhatwaText.body(t.muted),
          ),
          SizedBox(height: 12.h),
          KhatwaButton(label: l10n.retry, onPressed: onRetry),
        ],
      ),
    );
  }
}
