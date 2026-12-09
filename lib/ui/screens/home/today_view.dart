// Arabic UI copy and long layout expressions exceed 80 columns by design,
// and closure parameter types are inferred from the provider types.
// ignore_for_file: lines_longer_than_80_chars, avoid_types_on_closure_parameters, cascade_invocations
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/logic/demo/demo_state.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/sheets.dart';
import 'package:material_ui/material_ui.dart';

/// اليوم: the greeting header, one rich wordt card, the streak row, this week,
/// and my groups — the prototype's `#view-today`.
class TodayView extends ConsumerWidget {
  /// Creates the Today tab.
  const TodayView({
    required this.onOpenGroup,
    required this.onOpenSettings,
    required this.onOpenGroups,
    super.key,
  });

  /// Opens a group's detail.
  final ValueChanged<int> onOpenGroup;

  /// Opens الإعدادات.
  final VoidCallback onOpenSettings;

  /// Switches to the Groups tab.
  final VoidCallback onOpenGroups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    final controller = ref.read(demoControllerProvider.notifier);
    final group = demo.selected;
    final unread = demo.notifications
        .where((DemoNotification item) => item.unread)
        .length;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: viewPadding(),
        children: <Widget>[
          _Header(
            name: 'حسن المحمد',
            unread: unread,
            onAvatar: onOpenSettings,
            onBell: () => _openNotifications(context, ref),
          ),
          if (group == null)
            _EmptyState(onCreate: onOpenSettings, onDiscover: onOpenGroups)
          else ...<Widget>[
            _TodayCard(
              group: group,
              streak: demo.streak,
              pointsToday: demo.pointsToday,
              onSwitch: () => _pickGroup(context, demo, controller),
              onFinish: () => controller.finish(group.id),
              onUndo: () => controller.undo(group.id),
              onBid: () => _openBid(context, group, controller),
              onFinishBid: () => controller.finishBid(group.id),
              onFreeze: () => _openFreeze(context, group),
              onRead: () =>
                  context.push('/read/${group.done ? group.to : group.from}'),
            ),
            _StatsRow(
              group: group,
              streak: demo.streak,
              members: demo.members,
              onPending: () => _openPending(context, demo, controller),
            ),
            _WeekCard(group: group),
            Padding(
              padding: EdgeInsetsDirectional.only(top: 14.h, start: 2.w),
              child: Row(
                children: <Widget>[
                  Text(
                    'مجموعاتي',
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: onOpenGroups,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 8.h,
                      ),
                      child: Text(
                        'عرض الكل',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: t.pri,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            KhatwaCard(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 4.h),
              margin: EdgeInsets.only(top: 9.h),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < demo.groups.length; i++) ...<Widget>[
                    _GroupRow(
                      group: demo.groups[i],
                      current: demo.groups[i].id == group.id,
                      onTap: () => onOpenGroup(demo.groups[i].id),
                    ),
                    if (i != demo.groups.length - 1)
                      Divider(height: 1, color: t.line),
                  ],
                ],
              ),
            ),
            SizedBox(height: 12.h),
          ],
        ],
      ),
    );
  }

  Future<void> _pickGroup(
    BuildContext context,
    DemoState demo,
    DemoController controller,
  ) {
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'اختر المجموعة',
            style: KhatwaText.dialogTitle(KhatwaTokens.of(context).ink),
          ),
          SizedBox(height: 6.h),
          Text(
            'تتغيّر البطاقة وسلسلة المجموعة وهذا الأسبوع بحسب المجموعة.',
            style: KhatwaText.body(KhatwaTokens.of(context).muted),
          ),
          SizedBox(height: 14.h),
          for (final group in demo.groups)
            Padding(
              padding: EdgeInsets.only(bottom: 6.h),
              child: _GroupRow(
                group: group,
                current: group.id == demo.selectedGroupId,
                onTap: () {
                  controller.selectGroup(group.id);
                  Navigator.of(sheetContext).pop();
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openBid(
    BuildContext context,
    DemoGroup group,
    DemoController controller,
  ) async {
    final t = KhatwaTokens.of(context);
    var value = group.bid > 0 ? group.bid : 3;
    await showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Column(
          children: <Widget>[
            Text(
              'المزايدة',
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.w800,
                color: t.ink,
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              'صفحات إضافية تقرأها اليوم من ورد الغد — '
              'ولا تُحسب لك إلا بعد أن تنهيها.',
              textAlign: TextAlign.center,
              style: KhatwaText.body(t.muted),
            ),
            SizedBox(height: 16.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
              decoration: BoxDecoration(
                color: t.soft,
                borderRadius: BorderRadius.circular(22.r),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  _StepperButton(
                    icon: Lu.minus,
                    onTap: () => setSheetState(() {
                      if (value > 1) value--;
                    }),
                  ),
                  Column(
                    children: <Widget>[
                      Text(
                        '$value',
                        style: TextStyle(
                          fontSize: 44.sp,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        'صفحات إضافية',
                        style: TextStyle(fontSize: 13.sp, color: t.muted),
                      ),
                    ],
                  ),
                  _StepperButton(
                    icon: Lu.plus,
                    onTap: () => setSheetState(() {
                      if (value < 20) value++;
                    }),
                  ),
                ],
              ),
            ),
            SizedBox(height: 16.h),
            Text(
              'اليوم تقرأ حتى الصفحة ${group.to + value} · '
              'غدًا تبدأ من ${group.to + value + 1}',
              textAlign: TextAlign.center,
              style: KhatwaText.body(t.muted),
            ),
            SizedBox(height: 18.h),
            KhatwaButton(
              label: 'زايد +$value صفحات',
              kind: KhatwaButtonKind.gold,
              height: 56,
              fontSize: 16,
              expand: true,
              onPressed: () {
                controller.setBid(group.id, value);
                Navigator.of(sheetContext).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFreeze(BuildContext context, DemoGroup group) {
    final t = KhatwaTokens.of(context);
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 58.w,
                height: 58.w,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: <Color>[Color(0xFF38BDF8), Color(0xFF0369A1)],
                  ),
                ),
                child: Icon(Lu.snowflake, size: 30.w, color: Colors.white),
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'تجميد «${group.name}»',
                      style: TextStyle(
                        fontSize: 17.sp,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                    SizedBox(height: 3.h),
                    Text(
                      group.freezeUsed
                          ? 'سلسلة هذه المجموعة محمية اليوم.'
                          : 'عندك ${group.freeze} تجميد متاح. '
                                'التجميد يحمي سلسلتك يوماً واحداً إن فاتك الورد.',
                      style: TextStyle(
                        fontSize: 13.sp,
                        color: t.muted,
                        height: 1.75,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 16.h),
          Container(
            padding: EdgeInsets.all(13.w),
            decoration: BoxDecoration(
              color: t.card,
              border: Border.all(color: t.line),
              borderRadius: BorderRadius.circular(15.r),
            ),
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      'نقاطك نحو التجميد التالي',
                      style: TextStyle(fontSize: 12.5.sp, color: t.muted),
                    ),
                    const Spacer(),
                    Text(
                      '${group.freezePts} / 70',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0369A1),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 9.h),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (group.freezePts / 70).clamp(0, 1),
                    minHeight: 9.h,
                    backgroundColor: t.soft,
                  ),
                ),
                SizedBox(height: 9.h),
                Text(
                  'كل يوم تنهي فيه وردك في هذه المجموعة تكسب 10 نقاط، '
                  'وعند 70 نقطة تحصل على تجميد واحد.',
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: t.muted,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 16.h),
          if (group.freezeUsed)
            KhatwaButton(
              label: 'التجميد مفعّل اليوم في هذه المجموعة',
              kind: KhatwaButtonKind.soft,
              height: 54,
              expand: true,
              onPressed: null,
            )
          else if (group.freeze > 0)
            KhatwaButton(
              label: 'استخدم التجميد اليوم',
              height: 56,
              fontSize: 15.5,
              expand: true,
              icon: Lu.snowflake,
              onPressed: () => Navigator.of(sheetContext).pop(),
            )
          else
            KhatwaButton(
              label: 'لا تجميد متاحاً بعد — أكمل جمع النقاط',
              kind: KhatwaButtonKind.soft,
              height: 54,
              expand: true,
              onPressed: null,
            ),
        ],
      ),
    );
  }

  Future<void> _openPending(
    BuildContext context,
    DemoState demo,
    DemoController controller,
  ) {
    final t = KhatwaTokens.of(context);
    final pending = demo.members
        .where((DemoMember member) => !member.done)
        .toList();
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            pending.isEmpty ? 'الكل أنهى' : 'لم يُنهوا بعد',
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            pending.isEmpty
                ? 'كل الأعضاء أنهوا ورد اليوم، تقبّل الله من الجميع.'
                : '${pending.length} لم يُنهوا ورد اليوم بعد — '
                      'شجّعهم بكلمة طيبة.',
            style: KhatwaText.body(t.muted),
          ),
          SizedBox(height: 12.h),
          for (final member in pending)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 6.h),
              child: Row(
                children: <Widget>[
                  MemberAvatar(
                    name: member.name,
                    color: member.color,
                    size: 44,
                  ),
                  SizedBox(width: 11.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          member.me ? '${member.name} (أنت)' : member.name,
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700,
                            color: t.ink,
                          ),
                        ),
                        Text(
                          'سلسلة ${member.streak} يوم • لم يُنهِ ورد اليوم',
                          style: TextStyle(fontSize: 12.sp, color: t.muted),
                        ),
                      ],
                    ),
                  ),
                  if (!member.me)
                    GestureDetector(
                      onTap: demo.encouraged.contains(member.name)
                          ? null
                          : () {
                              controller.encourage(member.name);
                              Navigator.of(sheetContext).pop();
                            },
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14.w,
                          vertical: 9.h,
                        ),
                        decoration: BoxDecoration(
                          color: demo.encouraged.contains(member.name)
                              ? t.soft
                              : t.goldSoft,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          demo.encouraged.contains(member.name)
                              ? 'شجّعته'
                              : 'شجّعه',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w700,
                            color: demo.encouraged.contains(member.name)
                                ? t.ok
                                : t.goldText,
                          ),
                        ),
                      ),
                    )
                  else
                    Tag(label: 'أنت'),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openNotifications(BuildContext context, WidgetRef ref) {
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Consumer(
        builder: (sheetContext, ref, _) {
          final t = KhatwaTokens.of(context);
          final demo = ref.watch(demoControllerProvider);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Lu.bell, size: 20.w, color: t.pri),
                  SizedBox(width: 8.w),
                  Text(
                    'الإشعارات',
                    style: TextStyle(
                      fontSize: 19.sp,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: ref
                        .read(demoControllerProvider.notifier)
                        .markAllRead,
                    child: Text(
                      'تعليم الكل كمقروء',
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        color: t.pri,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12.h),
              for (var i = 0; i < demo.notifications.length; i++)
                Padding(
                  padding: EdgeInsets.only(bottom: 9.h),
                  child: GestureDetector(
                    onTap: () => ref
                        .read(demoControllerProvider.notifier)
                        .readNotification(i),
                    child: Container(
                      padding: EdgeInsets.all(14.w),
                      decoration: BoxDecoration(
                        color: demo.notifications[i].unread ? t.soft : t.card,
                        border: Border.all(
                          color: demo.notifications[i].unread
                              ? Colors.transparent
                              : t.line,
                        ),
                        borderRadius: BorderRadius.circular(18.r),
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 46.w,
                            height: 46.w,
                            decoration: BoxDecoration(
                              color: t.card,
                              borderRadius: BorderRadius.circular(15.r),
                            ),
                            child: Icon(
                              _notifIcon(demo.notifications[i].icon),
                              size: 22.w,
                              color: t.pri,
                            ),
                          ),
                          SizedBox(width: 13.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  demo.notifications[i].title,
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: demo.notifications[i].unread
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: t.ink,
                                    height: 1.65,
                                  ),
                                ),
                                SizedBox(height: 4.h),
                                Text(
                                  demo.notifications[i].time,
                                  style: TextStyle(
                                    fontSize: 11.5.sp,
                                    color: t.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (demo.notifications[i].unread)
                            Container(
                              width: 9.w,
                              height: 9.w,
                              margin: EdgeInsetsDirectional.only(start: 8.w),
                              decoration: BoxDecoration(
                                color: t.danger,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static IconData _notifIcon(String key) => switch (key) {
    'gavel' => Lu.gavel,
    'flame' => Lu.flame,
    'clock' => Lu.clock,
    _ => Lu.circleCheck,
  };
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.unread,
    required this.onAvatar,
    required this.onBell,
  });

  final String name;
  final int unread;
  final VoidCallback onAvatar;
  final VoidCallback onBell;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(top: 3.h, bottom: 2.h),
      child: Row(
        children: <Widget>[
          GestureDetector(
            onTap: onAvatar,
            child: Container(
              width: 42.w,
              height: 42.w,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: t.pri, shape: BoxShape.circle),
              child: Text(
                'ح',
                style: TextStyle(
                  fontSize: 17.sp,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'السلام عليكم',
                  style: TextStyle(fontSize: 13.sp, color: t.muted),
                ),
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: onBell,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: 42.w,
                  height: 42.w,
                  alignment: Alignment.center,
                  child: Icon(Lu.bell, size: 26.w, color: t.ink),
                ),
                if (unread > 0)
                  PositionedDirectional(
                    top: 2.h,
                    start: 2.w,
                    child: Container(
                      constraints: BoxConstraints(minWidth: 21.w),
                      height: 21.w,
                      padding: EdgeInsets.symmetric(horizontal: 5.w),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: t.danger,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: t.bg, width: 2),
                      ),
                      child: Text(
                        '$unread',
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.group,
    required this.streak,
    required this.pointsToday,
    required this.onSwitch,
    required this.onFinish,
    required this.onUndo,
    required this.onBid,
    required this.onFinishBid,
    required this.onFreeze,
    required this.onRead,
  });

  final DemoGroup group;
  final int streak;
  final int pointsToday;
  final VoidCallback onSwitch;
  final VoidCallback onFinish;
  final VoidCallback onUndo;
  final VoidCallback onBid;
  final VoidCallback onFinishBid;
  final VoidCallback onFreeze;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final total = group.pages + group.bid;
    final end = group.to + group.bid;

    return Padding(
      padding: EdgeInsets.only(top: 12.h),
      child: HeroCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Flexible(
                  child: GestureDetector(
                    onTap: onSwitch,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 7.h,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Lu.users, size: 15.w, color: Colors.white),
                          SizedBox(width: 6.w),
                          Flexible(
                            child: Text(
                              '${group.name} · ${group.members} أعضاء',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          SizedBox(width: 4.w),
                          Icon(Lu.chevronDown, size: 14.w, color: Colors.white),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: onFreeze,
                  child: Container(
                    width: 40.w,
                    height: 40.w,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.13),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFBAE6FD).withValues(alpha: 0.65),
                      ),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        Center(
                          child: Icon(
                            Lu.snowflake,
                            size: 21.w,
                            color: const Color(0xFFDFF3FF),
                          ),
                        ),
                        PositionedDirectional(
                          bottom: -4.h,
                          start: -4.w,
                          child: Container(
                            constraints: BoxConstraints(minWidth: 19.w),
                            height: 19.w,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: const Color(0xFF7DD3FC),
                                width: 2,
                              ),
                            ),
                            child: Text(
                              '${group.freeze}',
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF0369A1),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            Text(
              'ورد اليوم',
              style: TextStyle(
                fontSize: 15.sp,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
            Text(
              '${group.from} ← $end',
              style: TextStyle(
                fontSize: 34.sp,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                height: 1.2,
              ),
            ),
            Row(
              children: <Widget>[
                Text(
                  '$total صفحات',
                  style: TextStyle(
                    fontSize: 15.sp,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                Text(
                  '  ·  ${group.surah}',
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                    color: t.gold2,
                  ),
                ),
              ],
            ),
            SizedBox(height: 12.h),
            if (group.done)
              _DoneBox(
                points: pointsToday == 0 ? group.points : group.points,
                pendingBid: group.pendingBid,
                onUndo: onUndo,
                onFinishBid: onFinishBid,
                onRead: onRead,
                onBid: onBid,
              )
            else ...<Widget>[
              KhatwaButton(
                label: group.bid > 0 ? 'أنهيت وردي ومزايدتي' : 'أنهيت وردي',
                kind: KhatwaButtonKind.gold,
                icon: Lu.circleCheck,
                height: 50,
                fontSize: 16,
                expand: true,
                onPressed: onFinish,
              ),
              SizedBox(height: 8.h),
              Row(
                children: <Widget>[
                  Expanded(
                    child: KhatwaButton(
                      label: 'اقرأ الآن',
                      icon: Lu.bookOpen,
                      height: 46,
                      background: Colors.white.withValues(alpha: 0.14),
                      foreground: Colors.white,
                      onPressed: onRead,
                    ),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: KhatwaButton(
                      label: group.bid > 0 ? 'زايدت +${group.bid}' : 'زايد',
                      icon: Lu.circlePlus,
                      height: 46,
                      background: Colors.white.withValues(alpha: 0.14),
                      foreground: Colors.white,
                      onPressed: onBid,
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: 10.h),
            Row(
              children: <Widget>[
                Icon(
                  Lu.timer,
                  size: 15.w,
                  color: Colors.white.withValues(alpha: 0.8),
                ),
                SizedBox(width: 6.w),
                Flexible(
                  child: Row(
                    children: <Widget>[
                      Text(
                        'يتبقى على نهاية اليوم ',
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                      const _Countdown(),
                      Text(
                        ' (توقيت دمشق)',
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DoneBox extends StatelessWidget {
  const _DoneBox({
    required this.points,
    required this.pendingBid,
    required this.onUndo,
    required this.onFinishBid,
    required this.onRead,
    required this.onBid,
  });

  final int points;
  final int pendingBid;
  final VoidCallback onUndo;
  final VoidCallback onFinishBid;
  final VoidCallback onRead;
  final VoidCallback onBid;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: EdgeInsets.all(12.w),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14.r),
          ),
          child: Row(
            children: <Widget>[
              Icon(Lu.badgeCheck, size: 26.w, color: t.gold2),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'تقبّل الله، أنهيت وردك',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'أخذت $points نقطة اليوم',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: const Color(0xFFCFE8DD),
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: onUndo,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 14.w,
                    vertical: 10.h,
                  ),
                  decoration: BoxDecoration(
                    color: t.goldSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(Lu.undo2, size: 16.w, color: t.goldText),
                      SizedBox(width: 5.w),
                      Text(
                        'تراجع',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: t.goldText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 8.h),
        if (pendingBid > 0)
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14.r),
              border: Border.all(
                color: t.gold2.withValues(alpha: 0.75),
                width: 1.5,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(Lu.clock, size: 16.w, color: t.gold2),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    'مزايدتك +$pendingBid لم تُنهَ بعد',
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: onFinishBid,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 16.w,
                      vertical: 9.h,
                    ),
                    decoration: BoxDecoration(
                      color: t.gold,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'أنهيت المزايدة',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF3D2C05),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Row(
            children: <Widget>[
              Expanded(
                child: KhatwaButton(
                  label: 'اقرأ الآن',
                  icon: Lu.bookOpen,
                  height: 46,
                  background: Colors.white.withValues(alpha: 0.14),
                  foreground: Colors.white,
                  onPressed: onRead,
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: KhatwaButton(
                  label: 'زايد',
                  icon: Lu.circlePlus,
                  height: 46,
                  background: Colors.white.withValues(alpha: 0.14),
                  foreground: Colors.white,
                  onPressed: onBid,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// The Syria-time countdown, ticking once a second.
class _Countdown extends StatefulWidget {
  const _Countdown();

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;
  String _text = '--:--:--';

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    // Syria is UTC+3 year-round; the server clock is the only authority.
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final left = 86400 - (now.hour * 3600 + now.minute * 60 + now.second);
    String two(int value) => value.toString().padLeft(2, '0');
    final text =
        '${two(left ~/ 3600)}:${two((left % 3600) ~/ 60)}:${two(left % 60)}';
    if (mounted) setState(() => _text = text);
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _text,
      style: TextStyle(
        fontSize: 12.5.sp,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({
    required this.group,
    required this.streak,
    required this.members,
    required this.onPending,
  });

  final DemoGroup group;
  final int streak;
  final List<DemoMember> members;
  final VoidCallback onPending;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final pending = members.where((DemoMember m) => !m.done).toList();
    return Padding(
      padding: EdgeInsets.only(top: 9.h),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _StatCard(icon: Lu.flame, value: '$streak', label: 'سلسلتك'),
          ),
          SizedBox(width: 9.w),
          Expanded(
            child: _StatCard(
              icon: Lu.usersRound,
              value: '${group.streak}',
              label: 'سلسلة المجموعة',
            ),
          ),
          SizedBox(width: 9.w),
          Expanded(
            child: GestureDetector(
              onTap: onPending,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 9.h, horizontal: 8.w),
                decoration: BoxDecoration(
                  color: t.card,
                  border: Border.all(color: t.line),
                  borderRadius: BorderRadius.circular(16.r),
                ),
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      height: 26.h,
                      child: pending.isEmpty
                          ? Icon(Lu.badgeCheck, size: 22.w, color: t.ok)
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                for (final member in pending.take(3))
                                  Container(
                                    width: 26.w,
                                    height: 26.w,
                                    margin: EdgeInsetsDirectional.only(
                                      start: member == pending.first ? 0 : -8.w,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color:
                                          Covers.avatars[member.color %
                                              Covers.avatars.length],
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: t.card,
                                        width: 2,
                                      ),
                                    ),
                                    child: Text(
                                      String.fromCharCode(
                                        member.name.runes.first,
                                      ),
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      '${pending.length}',
                      style: TextStyle(
                        fontSize: 19.sp,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      pending.isEmpty ? 'الكل أنهى' : 'لم يُنهوا بعد',
                      style: TextStyle(fontSize: 13.sp, color: t.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(vertical: 9.h, horizontal: 8.w),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(16.r),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 22.w, color: t.gold),
          Text(
            value,
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 13.sp, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.group});

  final DemoGroup group;

  static const List<String> _days = <String>[
    'الأحد',
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'اليوم',
  ];

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(top: 9.h),
      child: KhatwaCard(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 11.h),
        child: Column(
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  'هذا الأسبوع',
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  group.done ? 'أحسنت!' : 'لم تُنهِ بعد',
                  style: TextStyle(fontSize: 13.sp, color: t.muted),
                ),
              ],
            ),
            SizedBox(height: 9.h),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                for (var i = 0; i < group.week.length; i++)
                  _DayDot(label: _days[i], state: group.week[i]),
                _DayDot(
                  label: 'اليوم',
                  state: group.done
                      ? 'ok'
                      : group.freezeUsed
                      ? 'fz'
                      : 'now',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.label, required this.state});

  final String label;
  final String state;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final (Color bg, Color fg, IconData icon) = switch (state) {
      'ok' => (t.ok, Colors.white, Lu.check),
      'fz' => (const Color(0xFF4A90C2), Colors.white, Lu.snowflake),
      'bad' => (t.danger, Colors.white, Lu.x),
      'now' => (Colors.transparent, t.pri, Lu.clock),
      'none' => (t.soft, t.muted, Lu.minus),
      _ => (t.soft, t.muted, Lu.minus),
    };
    return Column(
      children: <Widget>[
        Container(
          width: 29.w,
          height: 29.w,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: state == 'now' ? Border.all(color: t.pri, width: 2) : null,
          ),
          child: Icon(icon, size: 15.w, color: fg),
        ),
        SizedBox(height: 5.h),
        Text(
          label,
          style: TextStyle(fontSize: 10.5.sp, color: t.muted),
        ),
      ],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.group,
    required this.current,
    required this.onTap,
  });

  final DemoGroup group;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.transparent,
        highlightColor: t.soft.withValues(alpha: 0.6),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 8.h),
          child: Row(
            children: <Widget>[
              CoverTile(
                color: group.color,
                icon: _icon(group.icon),
                size: 38,
                radius: 12,
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            group.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                              color: t.ink,
                            ),
                          ),
                        ),
                        if (current) ...<Widget>[
                          SizedBox(width: 4.w),
                          Tag(label: 'المختارة'),
                        ],
                      ],
                    ),
                    Text(
                      '${group.pages} صفحات يومياً · سلسلة '
                      '${group.streak} يوماً',
                      style: TextStyle(fontSize: 13.sp, color: t.muted),
                    ),
                  ],
                ),
              ),
              Tag(
                label: '${group.doneCount}/${group.members} أنهوا',
                gold: group.doneCount < group.members,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _icon(String key) => switch (key) {
    'sunrise' => Lu.sunrise,
    'house' => Lu.house,
    'moon' => Lu.moon,
    'usersRound' => Lu.usersRound,
    'bookOpen' => Lu.bookOpen,
    _ => Lu.users,
  };
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate, required this.onDiscover});

  final VoidCallback onCreate;
  final VoidCallback onDiscover;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(top: 14.h),
      child: HeroCard(
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 26.h),
        child: Column(
          children: <Widget>[
            Container(
              width: 92.w,
              height: 92.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: t.gold2.withValues(alpha: 0.65),
                  width: 1.5,
                ),
              ),
              child: Center(
                child: Container(
                  width: 68.w,
                  height: 68.w,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Lu.users, size: 34.w, color: Colors.white),
                ),
              ),
            ),
            SizedBox(height: 16.h),
            Text(
              'لسّا ما عندك مجموعة',
              style: TextStyle(
                fontSize: 22.sp,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 9.h),
            Text(
              'الورد في خطوة يكون مع رفقة تثبّتك كل يوم. ابدأ أول خطوة: '
              'أنشئ مجموعة وادعُ أصدقاءك، أو انضم برمز دعوة، أو اكتشف '
              'مجموعة عامة.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5.sp,
                color: const Color(0xFFCFE8DD),
                height: 1.85,
              ),
            ),
            SizedBox(height: 18.h),
            KhatwaButton(
              label: 'إنشاء مجموعة',
              kind: KhatwaButtonKind.gold,
              icon: Lu.users,
              height: 50,
              expand: true,
              onPressed: onCreate,
            ),
            SizedBox(height: 9.h),
            Row(
              children: <Widget>[
                Expanded(
                  child: KhatwaButton(
                    label: 'اكتشف مجموعات عامة',
                    icon: Lu.globe,
                    height: 46,
                    background: Colors.white.withValues(alpha: 0.14),
                    foreground: Colors.white,
                    onPressed: onDiscover,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A 54×54 circular stepper button, used by the bid sheet.
class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 54.w,
        height: 54.w,
        decoration: BoxDecoration(
          color: t.card,
          shape: BoxShape.circle,
          border: Border.all(color: t.line),
        ),
        child: Icon(icon, size: 24.w, color: t.pri),
      ),
    );
  }
}
