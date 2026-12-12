import 'dart:async';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// «تذكيرات الورد» — the device's own reminder settings, one group at a time
/// (Stage C, 3.6 / 4.3 / 4.7).
///
/// Everything here is local. The times, the on/off switch and which groups
/// have a reminder live in `ReminderPrefsStore`; saving a time reschedules
/// that one group's alarms on the device through `ReminderService`. There is
/// no server call on this screen, no polling and no new dependency.
///
/// The three times are Damascus wall-clock times (the app's only time
/// authority), which is why the card carries the «توقيت دمشق» note. The
/// notification permission is asked for here, on the screen's FIRST open —
/// never at app startup — and never blocks the screen: the app explains itself
/// first (its own dialog, shown once), and a refusal is one clean sentence with
/// the settings still usable. Later opens only report the true state; the
/// system dialog is never raised twice.
class RemindersScreen extends ConsumerStatefulWidget {
  /// Creates the reminders sub-screen.
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  /// The chip the member picked; null means "the first group", decided once
  /// the groups have loaded.
  String? _selectedGroupId;

  /// The group whose alarms the last reschedule ran for, so it runs once when
  /// the screen opens and once whenever another chip is picked.
  String? _syncedGroupId;

  /// Notification permission: null until the first open has asked for it.
  bool? _permissionGranted;

  /// Whether the OS allows exact alarms; null until it has been checked.
  bool? _exactAllowed;

  /// The battery-optimisation row is shown on the first open only; the choice
  /// is stored, never kept in memory.
  bool _batteryDismissed = false;

  /// The last reschedule had to pull a stored time back into its band.
  bool _clamped = false;

  /// The one clean sentence an action shows when it cannot do what it
  /// promised (e.g. the battery settings could not be opened).
  String? _error;

  @override
  void initState() {
    super.initState();
    // After the first frame: the explainer is a dialog, and a dialog must not
    // be pushed while the route is still building (the previous code awaited a
    // platform call first, which is why this was safe before the explainer).
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_loadDeviceState()),
    );
  }

  /// Explains itself once, then asks the OS for permission; on every later open
  /// it only reports the true state. Checks the exact-alarm setting and reads
  /// the dismissed-note flag. Fail-soft: nothing here can block the screen.
  Future<void> _loadDeviceState() async {
    if (!mounted) return;
    final service = ref.read(reminderServiceProvider);
    final store = ref.read(reminderPrefsStoreProvider);
    // The system dialog used to appear with no warning on a first open, which
    // is exactly where a refusal comes from. The app explains itself first,
    // once per install; after that the member's answer belongs to the OS, and
    // the screen only reports it — a second dialog is never raised.
    final bool granted;
    if (store.permissionExplainerSeen()) {
      granted = await service.notificationsAllowed();
    } else {
      final agreed = await _explainPermission();
      if (!mounted) return;
      await store.setPermissionExplainerSeen(true);
      granted = agreed && await service.requestPermission();
    }
    final exact = await service.exactAlarmsAllowed();
    if (!mounted) return;
    setState(() {
      _permissionGranted = granted;
      _exactAllowed = exact;
      _batteryDismissed = store.batteryNoteDismissed();
    });
  }

  /// The app's own reason for the permission, before the OS ever asks.
  ///
  /// Returns whether the member agreed to be asked. Saying «ليس الآن» is a real
  /// answer: nothing is requested and the screen reports that reminders cannot
  /// arrive until the permission is given.
  Future<bool> _explainPermission() async {
    final l10n = AppLocalizations.of(context);
    final agreed = await showKhatwaConfirm(
      context,
      icon: Lu.bell,
      title: l10n.remindersPermissionTitle,
      message: l10n.remindersPermissionBody,
      confirmLabel: l10n.remindersPermissionAllow,
      cancelLabel: l10n.remindersPermissionLater,
    );
    return agreed == true;
  }

  /// Cancels and rearms [groupId]'s reminders, then records whether the run
  /// had to clamp a stored time — the stored value itself is not rewritten.
  Future<void> _reschedule(String groupId) async {
    final service = ref.read(reminderServiceProvider);
    await service.syncGroup(groupId);
    if (!mounted) return;
    setState(() => _clamped = service.lastSyncClamped);
  }

  void _selectGroup(String groupId) {
    if (groupId == _selectedGroupId) return;
    setState(() {
      _selectedGroupId = groupId;
      _clamped = false;
    });
  }

  /// Writes the group's own switch, then reschedules that group only.
  Future<void> _setGroupEnabled(String groupId, bool enabled) async {
    final store = ref.read(reminderPrefsStoreProvider);
    await store.setGroupEnabled(groupId, enabled);
    if (!mounted) return;
    setState(() {});
    await _reschedule(groupId);
  }

  /// Opens the time wheel for one slot, writes the picked time locally and
  /// reschedules that group only. No server is touched.
  Future<void> _pickTime(String groupId, ReminderSlot slot) async {
    final store = ref.read(reminderPrefsStoreProvider);
    final picked = await _showTimePicker(slot, store.time(groupId, slot));
    if (picked == null || !mounted) return;
    await store.setTime(groupId, slot, picked);
    if (!mounted) return;
    setState(() {});
    await _reschedule(groupId);
  }

  Future<String?> _showTimePicker(ReminderSlot slot, String current) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showDialog<String>(
      context: context,
      // The dim lives on the dialog ROUTE's barrier, never on a box painted
      // inside the page: an in-page dim would swallow the outside tap, so the
      // window could not be closed by tapping away (AGENTS.md).
      barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
      builder: (_) => _TimePickerDialog(slot: slot, initial: current),
    );
  }

  /// Offers the system prompt for exact alarms, then re-reads the answer.
  Future<void> _allowExact() async {
    final service = ref.read(reminderServiceProvider);
    await service.requestExactAlarmsPermission();
    final allowed = await service.exactAlarmsAllowed();
    if (!mounted) return;
    setState(() => _exactAllowed = allowed);
  }

  /// Asks Android — in **one tap** — to let this app run unrestricted.
  ///
  /// `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` is the system's own dialog
  /// for this app; it is shown only to an app that declares
  /// `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` in its manifest (the release build
  /// adds it, see `tool/patch_android_release.py`). When the system refuses —
  /// an older build, or a ROM that ignores it — the battery-settings list is
  /// the honest fallback, and if even that cannot open, the row says so in one
  /// clean sentence instead of looking wired while doing nothing.
  Future<void> _openBatterySettings() async {
    setState(() => _error = null);
    const direct = AndroidIntent(
      action: 'android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
      data: 'package:${AppConstants.packageName}',
    );
    try {
      await direct.launch();
      return;
    } on Object {
      // Fall through to the list: never a dead tap.
    }
    const list = AndroidIntent(
      action: 'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS',
    );
    try {
      await list.launch();
    } on Object {
      if (!mounted) return;
      setState(() => _error = l10n.remindersBatteryOpenFailed);
    }
  }

  /// Records the dismissal so the row stays gone on later opens.
  Future<void> _dismissBattery() async {
    await ref.read(reminderPrefsStoreProvider).setBatteryNoteDismissed(true);
    if (!mounted) return;
    setState(() => _batteryDismissed = true);
  }

  AppLocalizations get l10n => AppLocalizations.of(context);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final groupsAsync = ref.watch(myGroupsProvider);
    final store = ref.watch(reminderPrefsStoreProvider);
    final groups = groupsAsync.value;

    // The only thing kept from each group is its id and name, so the data
    // `Group` type is never named in this UI file (layering: ui never imports
    // `data/`).
    final rows = <({String id, String name})>[];
    final loaded = groups;
    if (loaded != null) {
      for (final g in loaded) {
        rows.add((id: g.id, name: g.name));
      }
    }

    final wanted = _selectedGroupId;
    final selectedId = rows.isEmpty
        ? null
        : (wanted != null && rows.any((r) => r.id == wanted)
              ? wanted
              : rows.first.id);

    // One reschedule when the screen opens, and one per chip change; it
    // resets the clamped flag, so the note reflects this run only.
    if (selectedId != null && selectedId != _syncedGroupId) {
      _syncedGroupId = selectedId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_reschedule(selectedId));
      });
    }

    return KhatwaBackScope(
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          child: ListView(
            padding: subPadding(),
            children: <Widget>[
              SubHeader(
                title: l10n.remindersTitle,
                subtitle: l10n.remindersSubtitle,
              ),
              if (groups == null && groupsAsync.hasError)
                _LoadFailed(
                  message: l10n.remindersGroupsFailed,
                  onRetry: () => ref.invalidate(myGroupsProvider),
                )
              else if (groups == null)
                Padding(
                  padding: EdgeInsetsDirectional.only(top: 48.h),
                  child: Center(
                    child: KhatwaSpinner(color: t.pri, size: 22.w),
                  ),
                )
              else if (selectedId == null)
                const _EmptyState()
              else
                ..._groupSection(l10n, t, store, rows, selectedId),
            ],
          ),
        ),
      ),
    );
  }

  /// The selected group's card plus the Damascus note and the honest device
  /// notes that follow it.
  List<Widget> _groupSection(
    AppLocalizations l10n,
    KhatwaTokens t,
    ReminderPrefsStore store,
    List<({String id, String name})> rows,
    String selectedId,
  ) {
    var selectedName = '';
    for (final row in rows) {
      if (row.id == selectedId) {
        selectedName = row.name;
        break;
      }
    }
    final enabled = store.isGroupEnabled(selectedId);
    final error = _error;

    return <Widget>[
      SizedBox(height: 4.h),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            for (var i = 0; i < rows.length; i++) ...<Widget>[
              if (i > 0) SizedBox(width: 8.w),
              KhatwaChip(
                label: rows[i].name,
                selected: rows[i].id == selectedId,
                onTap: () => _selectGroup(rows[i].id),
              ),
            ],
          ],
        ),
      ),
      SizedBox(height: 14.h),
      RowsCard(
        children: <Widget>[
          SettingRow(
            icon: Lu.bell,
            title: l10n.remindersGroupToggle,
            subtitle: selectedName,
            trailing: Switch(
              value: enabled,
              onChanged: (value) =>
                  unawaited(_setGroupEnabled(selectedId, value)),
            ),
          ),
          for (final slot in ReminderSlot.values)
            SettingRow(
              icon: _slotIcon(slot),
              title: _slotLabel(l10n, slot),
              value: store.time(selectedId, slot),
              showChevron: true,
              onTap: () => unawaited(_pickTime(selectedId, slot)),
            ),
        ],
      ),
      Padding(
        padding: EdgeInsetsDirectional.only(top: 8.h, start: 4.w, end: 4.w),
        child: Text(
          l10n.remindersDamascusNote,
          style: KhatwaText.meta(t.muted),
        ),
      ),
      if (_clamped) _QuietNote(icon: Lu.info, text: l10n.remindersClampedNote),
      if (error != null) _ErrorLine(text: error),
      if (_exactAllowed == false)
        _NoteCard(
          icon: Lu.timer,
          title: l10n.remindersExactWarning,
          actionLabel: l10n.remindersExactAllow,
          onAction: () => unawaited(_allowExact()),
        ),
      if (!_batteryDismissed)
        _NoteCard(
          icon: Lu.clock,
          title: l10n.remindersBatteryTitle,
          body: l10n.remindersBatterySubtitle,
          // One tap asks the system directly; the card itself stays tappable
          // for anyone who taps the sentence instead of the button.
          actionLabel: l10n.remindersBatteryAllow,
          onAction: () => unawaited(_openBatterySettings()),
          onTap: () => unawaited(_openBatterySettings()),
          onDismiss: () => unawaited(_dismissBattery()),
        ),
      if (_permissionGranted == false)
        _QuietNote(icon: Lu.bell, text: l10n.remindersPermissionWarning),
      // Nothing here fires while the master switch on the previous screen is
      // off, so the screen says so rather than offering controls that quietly
      // do nothing.
      if (!ref.watch(reminderMasterProvider))
        _QuietNote(icon: Lu.bell, text: l10n.remindersMasterOffNote),
    ];
  }
}

/// The slot's glyph: sunrise / midday sun / moon.
IconData _slotIcon(ReminderSlot slot) => switch (slot) {
  ReminderSlot.morning => Lu.sunrise,
  ReminderSlot.afternoon => Lu.sun,
  ReminderSlot.evening => Lu.moon,
};

/// The slot's Arabic label.
String _slotLabel(AppLocalizations l10n, ReminderSlot slot) => switch (slot) {
  ReminderSlot.morning => l10n.reminderSlotMorning,
  ReminderSlot.afternoon => l10n.reminderSlotAfternoon,
  ReminderSlot.evening => l10n.reminderSlotEvening,
};

/// Every in-band `HH:mm` for a slot, from its floor to its ceiling inclusive.
List<String> _slotTimes(ReminderSlot slot) {
  final start = _minutesOf(slot.minTime);
  final end = _minutesOf(slot.maxTime);
  return <String>[for (var m = start; m <= end; m++) _hhmm(m)];
}

int _minutesOf(String hhmm) {
  final parts = hhmm.split(':');
  final hour = int.tryParse(parts.first) ?? 0;
  final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return hour * 60 + minute;
}

String _hhmm(int minutes) {
  final h = (minutes ~/ 60).toString().padLeft(2, '0');
  final m = (minutes % 60).toString().padLeft(2, '0');
  return '$h:$m';
}

class _QuietNote extends StatelessWidget {
  const _QuietNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 10.h, start: 4.w, end: 4.w),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.only(top: 2.h),
            child: Icon(icon, size: 14.w, color: t.muted),
          ),
          SizedBox(width: 6.w),
          Expanded(child: Text(text, style: KhatwaText.meta(t.muted))),
        ],
      ),
    );
  }
}

/// One clean sentence in place of a control that could not do its job.
class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 10.h, start: 4.w, end: 4.w),
      child: Text(text, style: KhatwaText.rowSub(t.danger)),
    );
  }
}

/// A card that carries an honest note: an exact-alarm warning with an action,
/// or the dismissible battery-optimisation row.
class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.onTap,
    this.onDismiss,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final bodyText = body;
    final actionText = actionLabel;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 12.h),
      child: KhatwaCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                IconTile(icon: icon, tone: TileTone.gold),
                SizedBox(width: 10.w),
                Expanded(
                  child: InkWell(
                    onTap: onTap,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: KhatwaText.rowTitle(t.ink)),
                        if (bodyText != null) ...<Widget>[
                          SizedBox(height: 2.h),
                          Text(bodyText, style: KhatwaText.rowSub(t.muted)),
                        ],
                      ],
                    ),
                  ),
                ),
                if (onDismiss != null)
                  SizedBox(
                    width: 34.w,
                    height: 34.w,
                    child: Material(
                      color: t.soft,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: onDismiss,
                        customBorder: const CircleBorder(),
                        child: Icon(Lu.x, size: 16.w, color: t.muted),
                      ),
                    ),
                  ),
              ],
            ),
            if (actionText != null) ...<Widget>[
              SizedBox(height: 10.h),
              KhatwaButton(
                label: actionText,
                kind: KhatwaButtonKind.soft,
                height: 44,
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Empty state: the member is in no group yet — the groups drawing says what
/// is missing, and the sentence says what to do about it.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KhatwaEmptyState(
      compact: true,
      illustration: 'assets/illustrations/groups.svg',
      title: l10n.remindersEmptyTitle,
      detail: l10n.remindersEmpty,
    );
  }
}

/// The groups list could not be read: one sentence and a retry, never a blank
/// screen that reads like the empty state.
class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 40.h),
      child: Column(
        children: <Widget>[
          Icon(Lu.circleAlert, size: 34.w, color: t.pri),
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

/// The on-brand time wheel for one reminder slot.
///
/// The wheel only ever holds the slot's own band (`minTime`–`maxTime`), so a
/// time outside what the product allows can never be picked. The dim is the
/// dialog route's barrier (`showDialog`'s `barrierColor` in the caller), never
/// a box inside this page — that is what keeps tap-away working (AGENTS.md).
class _TimePickerDialog extends StatefulWidget {
  const _TimePickerDialog({required this.slot, required this.initial});

  final ReminderSlot slot;
  final String initial;

  @override
  State<_TimePickerDialog> createState() => _TimePickerDialogState();
}

class _TimePickerDialogState extends State<_TimePickerDialog> {
  late final List<String> _times = _slotTimes(widget.slot);
  late int _index = _initialIndex();
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(initialItem: _index);

  int _initialIndex() {
    final i = _times.indexOf(widget.initial);
    return i < 0 ? 0 : i;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Dialog(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 24.h),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KhatwaRadii.panel.r),
        side: BorderSide(color: t.line),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(20.w, 20.h, 20.w, 16.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.remindersPickTimeTitle,
              textAlign: TextAlign.center,
              style: KhatwaText.dialogTitle(t.ink),
            ),
            SizedBox(height: 4.h),
            Text(
              _slotLabel(l10n, widget.slot),
              textAlign: TextAlign.center,
              style: KhatwaText.screenSub(t.muted),
            ),
            SizedBox(height: 10.h),
            SizedBox(height: 180.h, child: _wheel(t)),
            SizedBox(height: 12.h),
            Row(
              children: <Widget>[
                Expanded(
                  child: KhatwaButton(
                    label: l10n.cancel,
                    kind: KhatwaButtonKind.ghost,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                SizedBox(width: 9.w),
                Expanded(
                  child: KhatwaButton(
                    label: l10n.save,
                    onPressed: () => Navigator.of(context).pop(_times[_index]),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _wheel(KhatwaTokens t) {
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: Center(
            child: SizedBox(
              width: double.infinity,
              height: 40.h,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(KhatwaRadii.chip.r),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ListWheelScrollView.useDelegate(
            controller: _controller,
            itemExtent: 40.h,
            diameterRatio: 1.7,
            onSelectedItemChanged: (index) => setState(() => _index = index),
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: _times.length,
              builder: (context, index) {
                final on = index == _index;
                return Center(
                  child: Text(
                    _times[index],
                    style: TextStyle(
                      fontSize: (on ? 20 : 17).sp,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on ? t.pri : t.muted,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
