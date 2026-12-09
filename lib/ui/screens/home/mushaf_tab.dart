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

/// One surah in the browse list.
class _Surah {
  const _Surah(this.name, this.number, this.page, this.place, this.ayahs);

  final String name;
  final int number;
  final int page;
  final String place;
  final int ayahs;
}

/// المصحف: the continue card, the ajza entry, tools, and the surah browser —
/// the prototype's `#view-mushaf`. The reader itself is the real local mushaf.
class MushafTab extends ConsumerStatefulWidget {
  /// Creates the Mushaf tab.
  const MushafTab({super.key});

  @override
  ConsumerState<MushafTab> createState() => _MushafTabState();
}

class _MushafTabState extends ConsumerState<MushafTab> {
  static const List<_Surah> _surahs = <_Surah>[
    _Surah('الفاتحة', 1, 1, 'مكية', 7),
    _Surah('البقرة', 2, 2, 'مدنية', 286),
    _Surah('آل عمران', 3, 50, 'مدنية', 200),
    _Surah('النساء', 4, 77, 'مدنية', 176),
    _Surah('الكهف', 18, 293, 'مكية', 110),
    _Surah('مريم', 19, 305, 'مكية', 98),
    _Surah('يس', 36, 440, 'مكية', 83),
    _Surah('الملك', 67, 562, 'مكية', 30),
    _Surah('الإخلاص', 112, 604, 'مكية', 4),
  ];

  final TextEditingController _search = TextEditingController();
  bool _grid = true;
  String _filter = 'الكل';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  int _juzOf(int page) => (page / 604 * 30).ceil().clamp(1, 30);

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    final group = demo.selected;
    final page = demo.lastReadPage;
    final pct = (page / 604 * 100).round();
    final visible = _surahs.where((_Surah surah) {
      final matchesFilter = _filter == 'الكل' || surah.place == _filter;
      final query = _search.text.trim();
      final matchesQuery =
          query.isEmpty ||
          surah.name.contains(query) ||
          '$page' == query ||
          '${surah.page}'.contains(query);
      return matchesFilter && matchesQuery;
    }).toList();

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: viewPadding(),
        children: <Widget>[
          Padding(
            padding: EdgeInsets.only(bottom: 8.h),
            child: Text(
              'المصحف',
              style: TextStyle(
                fontSize: 24.sp,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
          ),
          HeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    SizedBox(
                      width: 74.w,
                      height: 74.w,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          SizedBox(
                            width: 74.w,
                            height: 74.w,
                            child: CircularProgressIndicator(
                              value: page / 604,
                              strokeWidth: 8.w,
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.22,
                              ),
                              color: t.gold2,
                              strokeCap: StrokeCap.round,
                            ),
                          ),
                          Text(
                            '$pct%',
                            style: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 14.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'تابع من حيث وقفت',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              color: const Color(0xFFCFE8DD),
                            ),
                          ),
                          Text(
                            demo.lastReadSurah,
                            style: TextStyle(
                              fontSize: 24.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            'الصفحة $page • الجزء ${_juzOf(page)}',
                            style: TextStyle(
                              fontSize: 13.sp,
                              color: const Color(0xFFCFE8DD),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 15.h),
                Row(
                  children: <Widget>[
                    Expanded(
                      flex: 13,
                      child: KhatwaButton(
                        label: 'متابعة القراءة',
                        kind: KhatwaButtonKind.gold,
                        icon: Lu.bookOpen,
                        height: 50,
                        onPressed: () => context.push('/read/$page'),
                      ),
                    ),
                    SizedBox(width: 9.w),
                    Expanded(
                      flex: 10,
                      child: KhatwaButton(
                        label: 'ورد اليوم',
                        icon: Lu.flame,
                        height: 50,
                        background: Colors.white.withValues(alpha: 0.14),
                        foreground: Colors.white,
                        onPressed: group == null
                            ? null
                            : () => context.push('/read/${group.from}'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: 12.h),
          _AjzaButton(juz: _juzOf(page), onTap: () => _openJuz(context, page)),
          SizedBox(height: 10.h),
          Row(
            children: <Widget>[
              Expanded(
                child: _ToolButton(
                  icon: Lu.bookmark,
                  label: 'العلامات',
                  onTap: () => _openBookmarks(context, page),
                ),
              ),
              SizedBox(width: 9.w),
              Expanded(
                child: _ToolButton(
                  icon: Lu.clock,
                  label: 'آخر قراءة',
                  onTap: () => context.push('/read/$page'),
                ),
              ),
              SizedBox(width: 9.w),
              Expanded(
                child: _ToolButton(
                  icon: Lu.search,
                  label: 'صفحة محددة',
                  onTap: () => _gotoPage(context),
                ),
              ),
            ],
          ),
          SizedBox(height: 22.h),
          Row(
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'السور',
                    style: TextStyle(
                      fontSize: 19.sp,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                  Text(
                    '${visible.length} سور',
                    style: TextStyle(fontSize: 12.sp, color: t.muted),
                  ),
                ],
              ),
              const Spacer(),
              Container(
                padding: EdgeInsets.all(4.w),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  children: <Widget>[
                    _ViewToggle(
                      icon: Lu.layoutGrid,
                      active: _grid,
                      onTap: () => setState(() => _grid = true),
                    ),
                    _ViewToggle(
                      icon: Lu.list,
                      active: !_grid,
                      onTap: () => setState(() => _grid = false),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 14.5.sp, color: t.ink),
            decoration: InputDecoration(
              hintText: 'ابحث عن سورة أو رقم صفحة…',
              prefixIcon: Icon(Lu.search, size: 18.w, color: t.muted),
            ),
          ),
          SizedBox(height: 12.h),
          Row(
            children: <Widget>[
              for (final option in <String>['الكل', 'مكية', 'مدنية'])
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 8.w),
                  child: KhatwaChip(
                    label: option,
                    selected: _filter == option,
                    onTap: () => setState(() => _filter = option),
                  ),
                ),
            ],
          ),
          SizedBox(height: 14.h),
          if (_grid)
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10.w,
              mainAxisSpacing: 10.w,
              childAspectRatio: 0.95,
              children: <Widget>[
                for (final surah in visible)
                  _SurahCard(
                    surah: surah,
                    juz: _juzOf(surah.page),
                    onTap: () => _open(surah, demo),
                  ),
              ],
            )
          else
            KhatwaCard(
              padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 2.h),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < visible.length; i++) ...<Widget>[
                    _SurahRow(
                      surah: visible[i],
                      juz: _juzOf(visible[i].page),
                      onTap: () => _open(visible[i], demo),
                    ),
                    if (i != visible.length - 1)
                      Divider(height: 1, color: t.line),
                  ],
                ],
              ),
            ),
          SizedBox(height: 12.h),
        ],
      ),
    );
  }

  void _open(_Surah surah, DemoState demo) {
    ref
        .read(demoControllerProvider.notifier)
        .setLastRead('سورة ${surah.name}', surah.page);
    unawaited(context.push('/read/${surah.page}'));
  }

  Future<void> _openJuz(BuildContext context, int current) {
    final t = KhatwaTokens.of(context);
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.bookOpen, size: 20.w, color: t.pri),
              SizedBox(width: 8.w),
              Text(
                'الأجزاء',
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
            'اختر جزءاً لفتح أول صفحة منه.',
            style: KhatwaText.body(t.muted),
          ),
          SizedBox(height: 14.h),
          GridView.count(
            crossAxisCount: 5,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 8.w,
            mainAxisSpacing: 8.w,
            childAspectRatio: 1.05,
            children: <Widget>[
              for (var juz = 1; juz <= 30; juz++)
                GestureDetector(
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      context.push(
                        '/read/${((juz - 1) * 604 / 30).floor() + 1}',
                      ),
                    );
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: juz == current
                          ? const LinearGradient(
                              colors: <Color>[
                                Color(0xFFE7C26E),
                                Color(0xFFC08A2E),
                              ],
                            )
                          : null,
                      color: juz == current ? null : t.card,
                      border: Border.all(
                        color: juz == current ? Colors.transparent : t.line,
                      ),
                      borderRadius: BorderRadius.circular(16.r),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          '$juz',
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w800,
                            color: juz == current
                                ? const Color(0xFF3D2C05)
                                : t.ink,
                          ),
                        ),
                        Text(
                          'صفحة ${((juz - 1) * 604 / 30).floor() + 1}',
                          style: TextStyle(
                            fontSize: 10.5.sp,
                            color: juz == current
                                ? const Color(0x8A3D2C05)
                                : t.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openBookmarks(BuildContext context, int page) {
    final t = KhatwaTokens.of(context);
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.bookmark, size: 20.w, color: t.gold),
              SizedBox(width: 8.w),
              Text(
                'العلامات',
                style: TextStyle(
                  fontSize: 19.sp,
                  fontWeight: FontWeight.w800,
                  color: t.ink,
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          _BookmarkRow(
            title: 'سورة الكهف',
            page: 293,
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(context.push('/read/293'));
            },
          ),
          Divider(height: 1, color: t.line),
          _BookmarkRow(
            title: 'سورة الملك',
            page: 562,
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(context.push('/read/562'));
            },
          ),
        ],
      ),
    );
  }

  Future<void> _gotoPage(BuildContext context) async {
    final controller = TextEditingController();
    final page = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        final t = KhatwaTokens.of(dialogContext);
        return AlertDialog(
          title: const Text('الانتقال إلى صفحة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'اكتب رقم الصفحة من 1 إلى 604.',
                style: KhatwaText.body(t.muted),
              ),
              SizedBox(height: 12.h),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                autofocus: true,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17.sp, letterSpacing: 3),
                decoration: const InputDecoration(hintText: '293'),
                onSubmitted: (value) =>
                    Navigator.of(dialogContext).pop(int.tryParse(value)),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext)
                      .pop(int.tryParse(controller.text)),
              child: const Text('افتح الصفحة'),
            ),
          ],
        );
      },
    );
    if (page == null || page < 1 || page > 604) return;
    if (!context.mounted) return;
    unawaited(context.push('/read/$page'));
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46.w,
        height: 42.h,
        decoration: BoxDecoration(
          color: active ? t.card : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
          boxShadow: active
              ? <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Icon(icon, size: 20.w, color: active ? t.pri : t.muted),
      ),
    );
  }
}

class _AjzaButton extends StatelessWidget {
  const _AjzaButton({required this.juz, required this.onTap});

  final int juz;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: t.card,
          border: Border.all(color: t.line),
          borderRadius: BorderRadius.circular(22.r),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 54.w,
              height: 54.w,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: <Color>[Color(0xFF0E5A4F), Color(0xFF0A3A33)],
                ),
                borderRadius: BorderRadius.circular(17.r),
              ),
              child: Icon(Lu.layoutGrid, size: 27.w, color: Colors.white),
            ),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'الأجزاء',
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                  Text(
                    '30 جزءاً — اختر جزءاً لفتح أول صفحة منه',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: t.muted,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 11.w, vertical: 8.h),
              decoration: BoxDecoration(
                color: t.goldSoft,
                borderRadius: BorderRadius.circular(14.r),
              ),
              child: Column(
                children: <Widget>[
                  Text(
                    'جزؤك الآن',
                    style: TextStyle(fontSize: 11.sp, color: t.goldText),
                  ),
                  Text(
                    '$juz',
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w700,
                      color: t.goldText,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Lu.chevronLeft, size: 18.w, color: t.muted),
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: 72.h),
        padding: EdgeInsets.symmetric(vertical: 14.h, horizontal: 6.w),
        decoration: BoxDecoration(
          color: t.card,
          border: Border.all(color: t.line),
          borderRadius: BorderRadius.circular(18.r),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 22.w, color: t.pri),
            SizedBox(height: 6.h),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SurahCard extends StatelessWidget {
  const _SurahCard({
    required this.surah,
    required this.juz,
    required this.onTap,
  });

  final _Surah surah;
  final int juz;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(15.w),
        decoration: BoxDecoration(
          color: t.card,
          border: Border.all(color: t.line),
          borderRadius: BorderRadius.circular(20.r),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                SizedBox(
                  width: 38.w,
                  height: 38.w,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Icon(Lu.star, size: 38.w, color: t.gold),
                      Text(
                        '${surah.number}',
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: t.pri,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 4.h,
                  ),
                  decoration: BoxDecoration(
                    color: t.soft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    surah.place,
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: t.pri,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            Text(
              'سورة ${surah.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.w800,
                color: t.ink,
                height: 1.35,
              ),
            ),
            Text(
              '${surah.ayahs} آية',
              style: TextStyle(fontSize: 12.sp, color: t.muted),
            ),
            const Spacer(),
            Row(
              children: <Widget>[
                Text(
                  'الجزء $juz',
                  style: TextStyle(fontSize: 12.sp, color: t.muted),
                ),
                const Spacer(),
                Text(
                  'صفحة ${surah.page}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: t.goldText,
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

class _SurahRow extends StatelessWidget {
  const _SurahRow({
    required this.surah,
    required this.juz,
    required this.onTap,
  });

  final _Surah surah;
  final int juz;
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
          padding: EdgeInsets.symmetric(vertical: 13.h),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 42.w,
                height: 42.w,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Icon(Lu.star, size: 42.w, color: t.gold),
                    Text(
                      '${surah.number}',
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: t.pri,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 13.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'سورة ${surah.name}',
                      style: TextStyle(
                        fontSize: 16.5.sp,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      '${surah.place} • ${surah.ayahs} آية • الجزء $juz',
                      style: TextStyle(fontSize: 11.5.sp, color: t.muted),
                    ),
                  ],
                ),
              ),
              Text(
                'صفحة ${surah.page}',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: t.goldText,
                ),
              ),
              SizedBox(width: 6.w),
              Icon(Lu.chevronLeft, size: 16.w, color: t.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({
    required this.title,
    required this.page,
    required this.onTap,
  });

  final String title;
  final int page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 13.h),
        child: Row(
          children: <Widget>[
            Container(
              width: 42.w,
              height: 42.w,
              decoration: BoxDecoration(
                color: t.goldSoft,
                borderRadius: BorderRadius.circular(13.r),
              ),
              child: Icon(Lu.bookmark, size: 20.w, color: t.goldText),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  Text(
                    'الصفحة $page',
                    style: TextStyle(fontSize: 12.sp, color: t.muted),
                  ),
                ],
              ),
            ),
            Icon(Lu.chevronLeft, size: 16.w, color: t.muted),
          ],
        ),
      ),
    );
  }
}
