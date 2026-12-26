import 'dart:async';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/clock_label.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/horizontal_swipe_guard.dart';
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
/// notification permission is **not** asked for here: the first session
/// explains it (and the exact-alarm access) from
/// `presentFirstRunPermissionPrompts`, and this screen only reports the true
/// state — a system dialog raised in the middle of a settings screen is
/// exactly how a permission gets refused.
class RemindersScreen extends ConsumerStatefulWidget {
  /// Creates the reminders sub-screen.
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

typedef _ReminderGroup = ({
  String id,
  String name,
  String? iconName,
  int? cover,
  String? pictureUrl,
});

class _RemindersScreenState extends ConsumerState<RemindersScreen>
    with WidgetsBindingObserver {
  /// The chip the member picked; null means "the first group", decided once
  /// the groups have loaded.
  String? _selectedGroupId;

  /// The group whose alarms the last reschedule ran for, so it runs once when
  /// the screen opens and once whenever another chip is picked.
  String? _syncedGroupId;

  /// Notification permission: null until the device state has been read.
  bool? _permissionGranted;

  /// Whether the OS allows exact alarms; null until it has been checked.
  bool? _exactAllowed;

  /// The battery-optimisation row is shown on the first open only; the choice
  /// is stored, never kept in memory.
  bool _batteryDismissed = false;

  /// Whether Android already exempts Khatwa from battery optimisation. When
  /// true the «توفير الطاقة» card is gone — the member has answered it.
  bool _batteryIgnored = false;

  /// The last reschedule had to pull a stored time back into its band.
  bool _clamped = false;

  /// The one clean sentence an action shows when it cannot do what it
  /// promised (e.g. the battery settings could not be opened).
  String? _error;

  /// The five-second timer behind «تجربة الإشعار».
  Timer? _testTimer;

  /// Whether the test is waiting to fire, and the one line it leaves after.
  bool _testPending = false;
  bool _testSent = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _testTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // After the first frame, so a slow platform read never delays the route's
    // first build (and the setState it ends in has something to rebuild).
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_loadDeviceState()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The member may have just granted the battery exemption in the system
    // dialog. Re-read the OS answer on return so the card can disappear.
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadDeviceState());
    }
  }

  /// Reads the device's real permission state. The explanations and the
  /// prompts belong to the first session (`presentFirstRunPermissionPrompts`);
  /// this screen only reports what the OS says, so opening it never raises a
  /// system dialog. Checks the exact-alarm setting and reads the
  /// dismissed-note flag. Fail-soft: nothing here can block the screen.
  Future<void> _loadDeviceState() async {
    if (!mounted) return;
    final service = ref.read(reminderServiceProvider);
    final store = ref.read(reminderPrefsStoreProvider);
    final granted = await service.notificationsAllowed();
    final exact = await service.exactAlarmsAllowed();
    final batteryIgnored = await service.batteryOptimizationIgnored();
    if (!mounted) return;
    setState(() {
      _permissionGranted = granted;
      _exactAllowed = exact;
      _batteryDismissed = store.batteryNoteDismissed();
      _batteryIgnored = batteryIgnored;
    });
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

  /// Writes one slot's own switch — the day-end warning has its own — then
  /// reschedules that group only.
  Future<void> _setSlotEnabled(
    String groupId,
    ReminderSlot slot,
    bool enabled,
  ) async {
    await ref
        .read(reminderPrefsStoreProvider)
        .setSlotEnabled(groupId, slot, enabled);
    if (!mounted) return;
    setState(() {});
    await _reschedule(groupId);
  }

  /// Opens the system's own notification settings for this app.
  ///
  /// The honest road once notifications are off: Android will not raise the
  /// POST_NOTIFICATIONS prompt twice, so the only screen that can turn them
  /// back on is the one the system owns.
  Future<void> _openNotificationSettings() async {
    setState(() {
      _error = null;
      _testSent = false;
    });
    const intent = AndroidIntent(
      action: 'android.settings.APP_NOTIFICATION_SETTINGS',
      arguments: <String, Object>{
        'android.provider.extra.APP_PACKAGE': AppConstants.packageName,
      },
    );
    try {
      await intent.launch();
    } on Object {
      if (!mounted) return;
      setState(() => _error = l10n.remindersNotifOpenFailed);
    }
  }

  /// Posts the test notification after **five seconds**.
  ///
  /// The delay is the point: it gives the member time to lock the screen, so
  /// the test arrives the way a real reminder does — as a heads-up on the
  /// channel the reminders use, not a toast while they watch the button.
  Future<void> _runTest() async {
    final service = ref.read(reminderServiceProvider);
    _testTimer?.cancel();
    setState(() {
      _testPending = true;
      _testSent = false;
      _error = null;
    });
    _testTimer = Timer(const Duration(seconds: 5), () async {
      await service.showTest();
      if (!mounted) return;
      setState(() {
        _testPending = false;
        _testSent = true;
      });
    });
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

    // The data `Group` type is never named in this UI file (layering: ui never
    // imports `data/`); only the look fields the group tile needs travel on.
    final rows = <_ReminderGroup>[];
    final loaded = groups;
    if (loaded != null) {
      for (final g in loaded) {
        rows.add((
          id: g.id,
          name: g.name,
          iconName: g.iconName,
          cover: g.cover,
          pictureUrl: g.pictureUrl,
        ));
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
    List<_ReminderGroup> rows,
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
      Padding(
        padding: EdgeInsetsDirectional.only(start: 4.w, bottom: 6.h),
        child: Text(
          l10n.remindersChooseGroup,
          style: KhatwaText.sectionLabel(t.muted),
        ),
      ),
      KhatwaHorizontalSwipeGuard(
        padding: EdgeInsets.symmetric(vertical: 4.h),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const AlwaysScrollableScrollPhysics(),
          child: Row(
            children: <Widget>[
              for (var i = 0; i < rows.length; i++) ...<Widget>[
                if (i > 0) SizedBox(width: 8.w),
                _GroupReminderTile(
                  group: rows[i],
                  selected: rows[i].id == selectedId,
                  onTap: () => _selectGroup(rows[i].id),
                ),
              ],
            ],
          ),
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
              // The day-end warning says what makes it different: it is the one
              // reminder that is skipped when the day is already done.
              subtitle: slot == ReminderSlot.evening
                  ? l10n.remindersDayEndHint
                  : null,
              showChevron: true,
              onTap: () => unawaited(_pickTime(selectedId, slot)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ValuePill(clockLabel(store.time(selectedId, slot), l10n)),
                  SizedBox(width: 4.w),
                  Switch(
                    value: store.isSlotEnabled(selectedId, slot),
                    onChanged: (value) =>
                        unawaited(_setSlotEnabled(selectedId, slot, value)),
                  ),
                ],
              ),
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
      // The two permissions that decide whether a reminder can arrive, each
      // reporting the OS's own answer rather than an assumption.
      _statusCard(l10n),
      if (!_batteryDismissed && !_batteryIgnored)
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
      _testCard(l10n, t),
      Padding(
        padding: EdgeInsetsDirectional.only(top: 10.h, start: 4.w, end: 4.w),
        child: Text(l10n.remindersWhyNote, style: KhatwaText.meta(t.muted)),
      ),
      // Nothing here fires while the master switch on the previous screen is
      // off, so the screen says so rather than offering controls that quietly
      // do nothing.
      if (!ref.watch(reminderMasterProvider))
        _QuietNote(icon: Lu.bell, text: l10n.remindersMasterOffNote),
    ];
  }

  /// The two permissions that decide whether a reminder can arrive, written as
  /// the OS answers them.
  ///
  /// Each row carries the system's own answer and, when it is not allowed, the
  /// one action that can change it: the app's notification settings for
  /// «الإشعارات», the exact-alarm screen for «المنبهات الدقيقة». A null answer
  /// reads «—» — the state is still being read, and a guess is not worth
  /// printing.
  Widget _statusCard(AppLocalizations l10n) {
    final granted = _permissionGranted;
    final exact = _exactAllowed;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 12.h),
      child: RowsCard(
        children: <Widget>[
          SettingRow(
            icon: Lu.bell,
            title: l10n.remindersStatusNotifications,
            value: _statusText(l10n, granted),
            danger: granted == false,
            showChevron: granted == false,
            onTap: granted == false
                ? () => unawaited(_openNotificationSettings())
                : null,
          ),
          SettingRow(
            icon: Lu.timer,
            title: l10n.remindersStatusExact,
            value: _statusText(l10n, exact),
            danger: exact == false,
            showChevron: exact == false,
            onTap: exact == false ? () => unawaited(_allowExact()) : null,
          ),
        ],
      ),
    );
  }

  /// The OS's own answer in one word, or «—» while it is still being read.
  String _statusText(AppLocalizations l10n, bool? allowed) {
    if (allowed == null) return '—';
    return allowed ? l10n.remindersStatusAllowed : l10n.remindersStatusDenied;
  }

  /// «تجربة الإشعار» — the one control that proves the channel, the permission
  /// and the sound together, five seconds after it is asked for.
  Widget _testCard(AppLocalizations l10n, KhatwaTokens t) {
    final pending = _testPending;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 12.h),
      child: KhatwaCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l10n.remindersTestTitle, style: KhatwaText.rowTitle(t.ink)),
            SizedBox(height: 2.h),
            Text(l10n.remindersTestHint, style: KhatwaText.rowSub(t.muted)),
            SizedBox(height: 10.h),
            KhatwaButton(
              label: pending
                  ? l10n.remindersTestPending
                  : l10n.remindersTestAction,
              kind: KhatwaButtonKind.soft,
              height: 44,
              busy: pending,
              onPressed: pending ? null : () => unawaited(_runTest()),
            ),
            if (_testSent) ...<Widget>[
              SizedBox(height: 8.h),
              Text(l10n.remindersTestSent, style: KhatwaText.meta(t.muted)),
            ],
          ],
        ),
      ),
    );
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

/// One group in the reminders picker: its real avatar, its name, and a clear
/// selected state — a card instead of a bare chip, so a member with several
/// groups can tell them apart at a glance.
class _GroupReminderTile extends StatelessWidget {
  const _GroupReminderTile({
    required this.group,
    required this.selected,
    required this.onTap,
  });

  final _ReminderGroup group;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final colors = GroupLook.colorsFor(group.cover, group.id);
    final iconName = GroupLook.iconNameFor(group.iconName, group.id);
    final icon = GroupLook.iconFor(iconName);
    return Semantics(
      button: true,
      selected: selected,
      label: group.name,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            width: 156.w,
            padding: EdgeInsetsDirectional.fromSTEB(10.w, 10.h, 8.w, 10.h),
            decoration: BoxDecoration(
              color: selected ? t.soft : t.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? t.gold : t.line,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                KhatwaGroupAvatar(
                  colors: colors,
                  icon: icon,
                  pictureUrl: group.pictureUrl,
                  size: 38.w,
                  radius: 12,
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    group.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: KhatwaText.rowTitle(
                      selected ? t.ink : t.ink.withValues(alpha: 0.86),
                    ),
                  ),
                ),
                if (selected) ...<Widget>[
                  SizedBox(width: 4.w),
                  Icon(Lu.check, size: 16.w, color: t.goldText),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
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
      insetPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KhatwaRadii.panel.r),
        side: BorderSide(color: t.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 340.w),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(18.w, 18.h, 18.w, 14.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.remindersPickTimeTitle,
                textAlign: TextAlign.center,
                style: KhatwaText.dialogTitle(t.ink),
              ),
              SizedBox(height: 3.h),
              Text(
                _slotLabel(l10n, widget.slot),
                textAlign: TextAlign.center,
                style: KhatwaText.screenSub(t.muted),
              ),
              SizedBox(height: 8.h),
              SizedBox(height: 164.h, child: _wheel(t)),
              SizedBox(height: 10.h),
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
                      onPressed: () =>
                          Navigator.of(context).pop(_times[_index]),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wheel(KhatwaTokens t) {
    final l10n = AppLocalizations.of(context);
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
                    clockLabel(_times[index], l10n),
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
