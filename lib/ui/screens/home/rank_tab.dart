// Arabic UI copy and long layout expressions exceed 80 columns by design,
// and closure parameter types are inferred from the provider types.
// ignore_for_file: lines_longer_than_80_chars, avoid_types_on_closure_parameters, cascade_invocations
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/logic/demo/demo_state.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/sheets.dart';
import 'package:material_ui/material_ui.dart';

/// الترتيب: the podium, the table and my own position — the prototype's
/// `#view-rank`. One criterion (finished first, then points, then streak).
class RankTab extends ConsumerStatefulWidget {
  /// Creates the Rank tab.
  const RankTab({super.key});

  @override
  ConsumerState<RankTab> createState() => _RankTabState();
}

class _RankTabState extends ConsumerState<RankTab> {
  String _scope = 'general';
  String _period = 'اليوم';

  List<DemoMember> _ranked(DemoState demo) {
    final list = demo.members.toList()
      ..sort((DemoMember a, DemoMember b) {
        if (a.done != b.done) return a.done ? -1 : 1;
        if (a.points != b.points) return b.points.compareTo(a.points);
        return b.streak.compareTo(a.streak);
      });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    final ranked = _ranked(demo);
    final top = ranked.take(3).toList();
    final rest = ranked.skip(3).toList();
    final myIndex = ranked.indexWhere((DemoMember m) => m.me);
    final podium = <(DemoMember?, int)>[
      (top.length > 1 ? top[1] : null, 2),
      (top.isNotEmpty ? top[0] : null, 1),
      (top.length > 2 ? top[2] : null, 3),
    ];

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: viewPadding(),
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                'الترتيب',
                style: TextStyle(
                  fontSize: 24.sp,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => _openFilter(context),
                child: Container(
                  width: 42.w,
                  height: 42.w,
                  decoration: BoxDecoration(
                    color: t.card,
                    shape: BoxShape.circle,
                    border: Border.all(color: t.line),
                  ),
                  child: Icon(Lu.slidersHorizontal, size: 20.w, color: t.ink),
                ),
              ),
            ],
          ),
          SizedBox(height: 14.h),
          Container(
            padding: EdgeInsetsDirectional.fromSTEB(14.w, 34.h, 14.w, 0),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xFFE2EFEA), Color(0xFFFFFFFF)],
              ),
              border: Border.all(color: t.line),
              borderRadius: BorderRadius.circular(24.r),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (final (member, place) in podium)
                  Expanded(
                    child: _Podium(member: member, place: place),
                  ),
              ],
            ),
          ),
          SizedBox(height: 12.h),
          RowsCard(
            children: <Widget>[
              for (var i = 0; i < rest.length; i++)
                _RankRow(member: rest[i], place: i + 4),
            ],
          ),
          if (myIndex >= 0) ...<Widget>[
            SizedBox(height: 14.h),
            HeroCard(
              radius: 18,
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
              child: Row(
                children: <Widget>[
                  MemberAvatar(
                    name: ranked[myIndex].name,
                    color: ranked[myIndex].color,
                    size: 44,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.6),
                      width: 2,
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'ترتيبك: #${myIndex + 1} من ${ranked.length}',
                          style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          _scope == 'general'
                              ? 'في الترتيب العام • $_period'
                              : 'في هذه المجموعة • $_period',
                          style: TextStyle(
                            fontSize: 11.5.sp,
                            color: const Color(0xFFCFE6DA),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${ranked[myIndex].points}',
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
          SizedBox(height: 12.h),
        ],
      ),
    );
  }

  Future<void> _openFilter(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Lu.slidersHorizontal, size: 20.w, color: t.pri),
                SizedBox(width: 8.w),
                Text(
                  'فلتر الترتيب',
                  style: TextStyle(
                    fontSize: 19.sp,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                  ),
                ),
              ],
            ),
            SizedBox(height: 6.h),
            Text(
              'اختر النطاق والفترة، ويتحدث الترتيب فورًا.',
              style: KhatwaText.body(t.muted),
            ),
            SizedBox(height: 16.h),
            Text(
              'النطاق',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
            SizedBox(height: 8.h),
            Row(
              children: <Widget>[
                Expanded(
                  child: KhatwaChip(
                    label: 'الترتيب العام',
                    icon: Lu.globe,
                    selected: _scope == 'general',
                    onTap: () => setSheetState(() => _scope = 'general'),
                  ),
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: KhatwaChip(
                    label: 'ترتيب مجموعاتي',
                    icon: Lu.users,
                    selected: _scope == 'groups',
                    onTap: () => setSheetState(() => _scope = 'groups'),
                  ),
                ),
              ],
            ),
            SizedBox(height: 16.h),
            Text(
              'الفترة',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
            SizedBox(height: 8.h),
            Row(
              children: <Widget>[
                for (final period in <String>['اليوم', 'الأسبوع', 'الشهر'])
                  Expanded(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(end: 7.w),
                      child: KhatwaChip(
                        label: period,
                        icon: Lu.clock,
                        selected: _period == period,
                        onTap: () => setSheetState(() => _period = period),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 18.h),
            KhatwaButton(
              label: 'تم',
              height: 54,
              expand: true,
              onPressed: () {
                setState(() {});
                Navigator.of(sheetContext).pop();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Podium extends StatelessWidget {
  const _Podium({required this.member, required this.place});

  final DemoMember? member;
  final int place;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    if (member == null) return const SizedBox.shrink();
    final first = place == 1;
    final height = switch (place) {
      1 => 96.h,
      2 => 68.h,
      _ => 50.h,
    };
    final gradient = switch (place) {
      1 => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFFD9AC4E), Color(0xFFC08A2E)],
      ),
      2 => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[t.card, t.card],
      ),
      _ => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFFF6E9CC), Color(0xFFF6E9CC)],
      ),
    };
    final blockInk = place == 1
        ? const Color(0xFF1B1405)
        : place == 2
        ? t.pri
        : const Color(0xFF7A5412);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: 26.h,
          child: first ? Icon(Lu.crown, size: 26.w, color: t.gold) : null,
        ),
        Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: <Widget>[
            MemberAvatar(
              name: member!.name,
              color: member!.color,
              size: first ? 62 : 54,
              border: Border.all(
                color: first ? t.gold2 : t.card,
                width: first ? 3 : 2,
              ),
            ),
            if (member!.bid > 0)
              PositionedDirectional(
                bottom: -8.h,
                child: BidBadge(pages: member!.bid, done: member!.bidDone),
              ),
          ],
        ),
        SizedBox(height: 8.h),
        Text(
          member!.me ? 'أنت' : member!.name.split(' ').first,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w700,
            color: t.ink,
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Lu.flame, size: 12.w, color: t.gold),
            Text(
              ' ${member!.streak}',
              style: TextStyle(fontSize: 11.sp, color: t.muted),
            ),
          ],
        ),
        SizedBox(height: 8.h),
        Container(
          height: height,
          width: double.infinity,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: gradient,
            border: place == 2 ? Border.all(color: t.line) : null,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                '$place',
                style: TextStyle(
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w800,
                  color: blockInk,
                ),
              ),
              if (first)
                Text(
                  '${member!.points} نقطة',
                  style: TextStyle(
                    fontSize: 10.5.sp,
                    fontWeight: FontWeight.w700,
                    color: blockInk.withValues(alpha: 0.8),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({required this.member, required this.place});

  final DemoMember member;
  final int place;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      color: member.me ? t.soft : null,
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Row(
        children: <Widget>[
          Container(
            width: 32.w,
            height: 32.w,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: t.soft, shape: BoxShape.circle),
            child: Text(
              '$place',
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w800,
                color: t.muted,
              ),
            ),
          ),
          SizedBox(width: 12.w),
          MemberAvatar(name: member.name, color: member.color, size: 40),
          SizedBox(width: 11.w),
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
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                    ),
                    if (member.role == 'مشرف') const RoleChip(),
                  ],
                ),
                Text(
                  '${member.done ? 'أنهى ورد اليوم' : 'لم يُنهِ بعد'}'
                  ' • سلسلة ${member.streak}',
                  style: TextStyle(fontSize: 11.5.sp, color: t.muted),
                ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
            decoration: BoxDecoration(
              color: t.goldSoft,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              '${member.points}',
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: t.goldText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
