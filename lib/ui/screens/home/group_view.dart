// Arabic UI copy and long layout expressions exceed 80 columns by design,
// and closure parameter types are inferred from the provider types.
// ignore_for_file: lines_longer_than_80_chars, avoid_types_on_closure_parameters, cascade_invocations
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/logic/demo/demo_state.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/sheets.dart';
import 'package:material_ui/material_ui.dart';

/// مجموعة: the group detail with the wordt hero, bidders, khatmah progress, the
/// members list and the group ranking — the prototype's `#view-group`.
class GroupView extends ConsumerStatefulWidget {
  /// Creates the group screen.
  const GroupView({
    required this.groupId,
    required this.onBack,
    required this.onOpenSettings,
    super.key,
  });

  /// The group to show.
  final int groupId;

  /// Goes back.
  final VoidCallback onBack;

  /// Opens the group settings.
  final ValueChanged<int> onOpenSettings;

  @override
  ConsumerState<GroupView> createState() => _GroupViewState();
}

class _GroupViewState extends ConsumerState<GroupView> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    final controller = ref.read(demoControllerProvider.notifier);
    final group = demo.groups.firstWhere(
      (DemoGroup item) => item.id == widget.groupId,
      orElse: () => demo.groups.first,
    );
    final done = demo.members.where((DemoMember m) => m.done).length;
    final pending = demo.members.where((DemoMember m) => !m.done).length;

    return ListView(
      padding: subPadding(),
      children: <Widget>[
        Row(
          children: <Widget>[
            GestureDetector(
              onTap: widget.onBack,
              child: Container(
                width: 44.w,
                height: 44.w,
                decoration: BoxDecoration(
                  color: t.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.line),
                ),
                child: Icon(Lu.chevronRight, size: 20.w, color: t.ink),
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 24.sp,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
            ),
            _IconButton(icon: Lu.share2, onTap: () => _share(context, group)),
            SizedBox(width: 9.w),
            _IconButton(
              icon: Lu.ellipsisVertical,
              onTap: () => _menu(context, group),
            ),
          ],
        ),
        SizedBox(height: 12.h),
        Row(
          children: <Widget>[
            Expanded(
              child: _GStat(
                icon: Lu.flame,
                value: '${group.streak}',
                label: 'سلسلة المجموعة',
              ),
            ),
            SizedBox(width: 9.w),
            Expanded(
              child: _GStat(
                icon: Lu.users,
                value: '$done/${demo.members.length}',
                label: 'أنجزوا اليوم',
              ),
            ),
            SizedBox(width: 9.w),
            Expanded(
              child: _GStat(
                icon: Lu.bookOpen,
                value: '${group.khatmah}%',
                label: 'من الختمة',
              ),
            ),
          ],
        ),
        SizedBox(height: 14.h),
        SegTabs(
          labels: const <String>['الورد', 'الأعضاء', 'الترتيب'],
          icons: const <IconData>[Lu.bookOpen, Lu.users, Lu.trophy],
          index: _tab,
          onChanged: (index) => setState(() => _tab = index),
        ),
        SizedBox(height: 14.h),
        if (_tab == 0) ...<Widget>[
          HeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'ورد اليوم',
                  style: TextStyle(
                    fontSize: 15.sp,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                Text(
                  '${group.from} ← ${group.to + group.bid}',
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
                      '${group.pages + group.bid} صفحات',
                      style: TextStyle(
                        fontSize: 15.sp,
                        color: Colors.white.withValues(alpha: 0.85),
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
                  Container(
                    padding: EdgeInsets.all(12.w),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(Lu.badgeCheck, size: 24.w, color: t.gold2),
                        SizedBox(width: 10.w),
                        Expanded(
                          child: Text(
                            'تقبّل الله، أنهيت وردك',
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => controller.undo(group.id),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 14.w,
                              vertical: 9.h,
                            ),
                            decoration: BoxDecoration(
                              color: t.goldSoft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'تراجع',
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w700,
                                color: t.goldText,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  KhatwaButton(
                    label: 'أنهيت وردي',
                    kind: KhatwaButtonKind.gold,
                    icon: Lu.circleCheck,
                    height: 50,
                    fontSize: 16,
                    expand: true,
                    onPressed: () => controller.finish(group.id),
                  ),
                SizedBox(height: 9.h),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: KhatwaButton(
                        label: 'اقرأ الآن',
                        icon: Lu.bookOpen,
                        height: 46,
                        background: Colors.white.withValues(alpha: 0.14),
                        foreground: Colors.white,
                        onPressed: () => context.push('/read/${group.from}'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: 14.h),
          _BiddersCard(group: group, members: demo.members),
          SizedBox(height: 14.h),
          _KhatmahCard(group: group),
        ] else if (_tab == 1) ...<Widget>[
          Row(
            children: <Widget>[
              Text(
                'الأعضاء اليوم',
                style: TextStyle(
                  fontSize: 17.sp,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              const Spacer(),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 13.w, vertical: 6.h),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$done/${demo.members.length} أنجزوا',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: t.pri,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          KhatwaCard(
            padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 6.h),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < demo.members.length; i++) ...<Widget>[
                  _MemberRow(
                    member: demo.members[i],
                    encouraged: demo.encouraged.contains(demo.members[i].name),
                    onEncourage: () =>
                        controller.encourage(demo.members[i].name),
                  ),
                  if (i != demo.members.length - 1)
                    Divider(height: 1, color: t.line),
                ],
              ],
            ),
          ),
        ] else ...<Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.trophy, size: 20.w, color: t.gold),
              SizedBox(width: 8.w),
              Text(
                'ترتيب المجموعة اليوم',
                style: TextStyle(
                  fontSize: 17.sp,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          for (final (index, member) in _ranked(demo).indexed)
            Padding(
              padding: EdgeInsets.only(bottom: 10.h),
              child: _RankCard(member: member, place: index + 1),
            ),
          if (pending > 0)
            Text(
              '$pending لم يُنهوا وردهم بعد',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.sp, color: t.muted),
            ),
        ],
        SizedBox(height: 12.h),
      ],
    );
  }

  List<DemoMember> _ranked(DemoState demo) {
    final list = demo.members.toList()
      ..sort((DemoMember a, DemoMember b) {
        if (a.done != b.done) return a.done ? -1 : 1;
        return b.points.compareTo(a.points);
      });
    return list;
  }

  Future<void> _share(BuildContext context, DemoGroup group) {
    final t = KhatwaTokens.of(context);
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.share2, size: 20.w, color: t.pri),
              SizedBox(width: 8.w),
              Text(
                'دعوة إلى «${group.name}»',
                style: TextStyle(
                  fontSize: 19.sp,
                  fontWeight: FontWeight.w800,
                  color: t.ink,
                ),
              ),
            ],
          ),
          SizedBox(height: 6.h),
          Text('شارك كود الدعوة مع من تريد.', style: KhatwaText.body(t.muted)),
          SizedBox(height: 14.h),
          Container(
            padding: EdgeInsets.all(16.w),
            decoration: BoxDecoration(
              color: t.card,
              border: Border.all(color: t.gold2, width: 1.5),
              borderRadius: BorderRadius.circular(18.r),
            ),
            child: Text(
              group.inviteCode,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w700,
                letterSpacing: 3,
                color: t.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _menu(BuildContext context, DemoGroup group) {
    final t = KhatwaTokens.of(context);
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            group.name,
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          Text(
            group.admin ? 'أنت مشرف هذه المجموعة.' : 'أنت عضو في هذه المجموعة.',
            style: KhatwaText.body(t.muted),
          ),
          SizedBox(height: 12.h),
          if (group.admin)
            SettingRow(
              icon: Lu.settings,
              title: 'إعدادات المجموعة',
              subtitle: 'العام، الورد، الأعضاء، الإشراف',
              showChevron: true,
              onTap: () {
                Navigator.of(sheetContext).pop();
                widget.onOpenSettings(group.id);
              },
            ),
          SettingRow(
            icon: Lu.history,
            title: 'سجل المجموعة',
            subtitle: 'من دخل وخرج، وكل تعديل على المجموعة',
            showChevron: true,
            onTap: () => Navigator.of(sheetContext).pop(),
          ),
          SettingRow(
            icon: Lu.logOut,
            title: 'مغادرة المجموعة',
            subtitle: 'لن يصلك وردها بعد اليوم',
            danger: true,
            onTap: () async {
              Navigator.of(sheetContext).pop();
              final confirmed = await showKhatwaConfirm(
                context,
                title: 'مغادرة المجموعة؟',
                body:
                    'ستغادر «${group.name}» ولن يصلك وردها. '
                    'يمكنك العودة لاحقًا بكود دعوة.',
                confirmLabel: 'نعم، مغادرة',
                cancelLabel: 'إلغاء',
                icon: Lu.logOut,
              );
              if (confirmed) {
                ref.read(demoControllerProvider.notifier).leave(group.id);
                widget.onBack();
              }
            },
          ),
        ],
      ),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 42.w,
        height: 42.w,
        decoration: BoxDecoration(
          color: t.card,
          shape: BoxShape.circle,
          border: Border.all(color: t.line),
        ),
        child: Icon(icon, size: 19.w, color: t.ink),
      ),
    );
  }
}

class _GStat extends StatelessWidget {
  const _GStat({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 13.h),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(18.r),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 19.w, color: t.gold),
          SizedBox(height: 2.h),
          Text(
            value,
            style: TextStyle(
              fontSize: 17.sp,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 11.sp, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _BiddersCard extends StatelessWidget {
  const _BiddersCard({required this.group, required this.members});

  final DemoGroup group;
  final List<DemoMember> members;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final bidders = members.where((DemoMember m) => m.bid > 0).toList()
      ..sort((DemoMember a, DemoMember b) => b.bid.compareTo(a.bid));

    return KhatwaCard(
      padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.gavel, size: 18.w, color: t.gold),
              SizedBox(width: 8.w),
              Text(
                'مزايدو اليوم',
                style: TextStyle(
                  fontSize: 15.5.sp,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              const Spacer(),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
                decoration: BoxDecoration(
                  color: t.goldSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${bidders.length} مزايد',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: t.goldText,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 8.h),
          if (bidders.isEmpty)
            Text(
              'لا أحد زايد بعد اليوم.',
              style: TextStyle(fontSize: 13.5.sp, color: t.muted),
            )
          else
            for (final bidder in bidders)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 5.h),
                child: Row(
                  children: <Widget>[
                    MemberAvatar(
                      name: bidder.name,
                      color: bidder.color,
                      size: 36,
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Text(
                        bidder.me ? '${bidder.name} (أنت)' : bidder.name,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                    ),
                    BidBadge(pages: bidder.bid, done: bidder.bidDone),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _KhatmahCard extends StatelessWidget {
  const _KhatmahCard({required this.group});

  final DemoGroup group;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final juz = (group.to / 604 * 30).ceil().clamp(1, 30);
    final left = (604 - group.to).clamp(0, 604);
    final days = (left / group.pages).ceil();
    return KhatwaCard(
      padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 92.w,
                height: 92.w,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    SizedBox(
                      width: 92.w,
                      height: 92.w,
                      child: CircularProgressIndicator(
                        value: group.khatmah / 100,
                        strokeWidth: 9.w,
                        backgroundColor: t.soft,
                        color: t.gold,
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                    Text(
                      '${group.khatmah}%',
                      style: TextStyle(
                        fontSize: 20.sp,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'تقدّم الختمة',
                      style: TextStyle(
                        fontSize: 17.sp,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    SizedBox(height: 6.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 5.h,
                      ),
                      decoration: BoxDecoration(
                        color: t.soft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'الجزء $juz من 30',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: t.pri,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 16.h),
          Container(
            padding: EdgeInsets.symmetric(vertical: 12.h),
            decoration: BoxDecoration(
              color: t.soft,
              borderRadius: BorderRadius.circular(16.r),
            ),
            child: Row(
              children: <Widget>[
                _KhatmahStat(value: '${group.to}', label: 'الصفحة الحالية'),
                _KhatmahStat(value: '$left', label: 'صفحة متبقية'),
                _KhatmahStat(value: '$days', label: 'يوم للختمة'),
              ],
            ),
          ),
          SizedBox(height: 16.h),
          Row(
            children: <Widget>[
              for (var i = 0; i < 30; i++)
                Expanded(
                  child: Container(
                    height: 6.h,
                    margin: EdgeInsetsDirectional.only(end: i == 29 ? 0 : 3.w),
                    decoration: BoxDecoration(
                      color: i < (group.khatmah / 100 * 30).round()
                          ? t.pri
                          : t.soft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 7.h),
          Row(
            children: <Widget>[
              Text(
                'الفاتحة',
                style: TextStyle(fontSize: 11.sp, color: t.muted),
              ),
              const Spacer(),
              Text(
                'الناس',
                style: TextStyle(fontSize: 11.sp, color: t.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _KhatmahStat extends StatelessWidget {
  const _KhatmahStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Expanded(
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
              fontSize: 17.sp,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 11.5.sp, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.encouraged,
    required this.onEncourage,
  });

  final DemoMember member;
  final bool encouraged;
  final VoidCallback onEncourage;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 11.h),
      child: Row(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              MemberAvatar(name: member.name, color: member.color, size: 44),
              PositionedDirectional(
                bottom: -2.h,
                end: -2.w,
                child: Container(
                  width: 20.w,
                  height: 20.w,
                  decoration: BoxDecoration(
                    color: member.done ? t.ok : const Color(0xFF9DB0A6),
                    shape: BoxShape.circle,
                    border: Border.all(color: t.card, width: 2.5),
                  ),
                  child: Icon(
                    member.done ? Lu.check : Lu.clock,
                    size: 11.w,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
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
                        member.me ? '${member.name} (أنت)' : member.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                    ),
                    if (member.role == 'مشرف') const RoleChip(),
                    BidBadge(pages: member.bid, done: member.bidDone),
                  ],
                ),
                Text(
                  member.at,
                  style: TextStyle(fontSize: 12.sp, color: t.muted),
                ),
              ],
            ),
          ),
          if (member.done)
            Container(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 9.h),
              decoration: BoxDecoration(
                color: t.soft,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Lu.check, size: 14.w, color: t.ok),
                  SizedBox(width: 5.w),
                  Text(
                    'أنهى',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: t.ok,
                    ),
                  ),
                ],
              ),
            )
          else if (!member.me)
            GestureDetector(
              onTap: encouraged ? null : onEncourage,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 9.h),
                decoration: BoxDecoration(
                  color: encouraged ? t.soft : t.goldSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      encouraged ? Lu.check : Lu.heart,
                      size: 15.w,
                      color: encouraged ? t.ok : t.goldText,
                    ),
                    SizedBox(width: 5.w),
                    Text(
                      encouraged ? 'شجّعته' : 'شجّعه',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: encouraged ? t.ok : t.goldText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RankCard extends StatelessWidget {
  const _RankCard({required this.member, required this.place});

  final DemoMember member;
  final int place;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final first = place == 1 && member.done;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 13.h),
      decoration: BoxDecoration(
        gradient: first
            ? const LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: <Color>[Color(0xFF0F6655), Color(0xFF0A3F36)],
              )
            : null,
        color: first ? null : t.card,
        border: Border.all(color: first ? Colors.transparent : t.line),
        borderRadius: BorderRadius.circular(20.r),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 38.w,
            height: 38.w,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: first ? t.gold : t.soft,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$place',
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: first ? const Color(0xFF3D2C05) : t.muted,
              ),
            ),
          ),
          SizedBox(width: 12.w),
          MemberAvatar(
            name: member.name,
            color: member.color,
            size: first ? 52 : 44,
            border: first
                ? Border.all(color: t.gold2, width: 2.5)
                : Border.all(color: t.line),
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
                        member.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: first ? 16.5 : 14.5,
                          fontWeight: FontWeight.w700,
                          color: first ? Colors.white : t.ink,
                        ),
                      ),
                    ),
                    if (member.me)
                      Container(
                        margin: EdgeInsetsDirectional.only(start: 6.w),
                        padding: EdgeInsets.symmetric(
                          horizontal: 9.w,
                          vertical: 3.h,
                        ),
                        decoration: BoxDecoration(
                          color: first ? t.gold : t.pri,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          'أنت',
                          style: TextStyle(
                            fontSize: 10.5.sp,
                            fontWeight: FontWeight.w800,
                            color: first
                                ? const Color(0xFF3D2C05)
                                : Theme.of(context).colorScheme.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 5.h),
                Row(
                  children: <Widget>[
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        color: first
                            ? Colors.white.withValues(alpha: 0.14)
                            : t.soft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        member.done ? 'أنهى' : 'لم يُنهِ',
                        style: TextStyle(
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w700,
                          color: first ? Colors.white : t.pri,
                        ),
                      ),
                    ),
                    SizedBox(width: 6.w),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        color: first
                            ? t.gold2.withValues(alpha: 0.22)
                            : t.goldSoft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(Lu.flame, size: 12.w, color: t.gold),
                          SizedBox(width: 3.w),
                          Text(
                            '${member.streak}',
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              fontWeight: FontWeight.w700,
                              color: first ? t.gold2 : t.goldText,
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
          if (first)
            Container(
              width: 44.w,
              height: 44.w,
              decoration: BoxDecoration(
                color: t.gold2.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(Lu.crown, size: 24.w, color: t.gold2),
            )
          else
            Text(
              '${member.points}',
              style: TextStyle(
                fontSize: 17.sp,
                fontWeight: FontWeight.w800,
                color: t.goldText,
              ),
            ),
        ],
      ),
    );
  }
}
