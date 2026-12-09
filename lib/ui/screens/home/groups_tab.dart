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

/// المجموعات: discover public groups, join by code, or create one — the
/// prototype's `#view-groups`.
class GroupsTab extends ConsumerStatefulWidget {
  /// Creates the Groups tab.
  const GroupsTab({super.key});

  @override
  ConsumerState<GroupsTab> createState() => _GroupsTabState();
}

class _GroupsTabState extends ConsumerState<GroupsTab> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    final query = _search.text.trim();
    final visible = demo.publicGroups
        .where((DemoPublicGroup group) => group.name.contains(query))
        .toList();

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: viewPadding(),
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                'المجموعات',
                style: TextStyle(
                  fontSize: 24.sp,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              const Spacer(),
              _CircleButton(icon: Lu.hash, onTap: () => _joinByCode(context)),
              SizedBox(width: 9.w),
              _CircleButton(
                icon: Lu.plus,
                filled: true,
                onTap: () => _create(context),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontSize: 14.5.sp, color: t.ink),
            decoration: InputDecoration(
              hintText: 'ابحث عن مجموعة عامة…',
              prefixIcon: Icon(Lu.search, size: 18.w, color: t.muted),
            ),
          ),
          SizedBox(height: 16.h),
          if (visible.isEmpty)
            KhatwaCard(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 22.h),
              child: Text(
                'لا مجموعات بهذا الاسم — جرّب كلمة أخرى',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.sp, color: t.muted),
              ),
            )
          else
            for (final group in visible)
              Padding(
                padding: EdgeInsets.only(bottom: 12.h),
                child: _PublicCard(
                  group: group,
                  onTap: () {
                    ref.read(demoControllerProvider.notifier).join(group);
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text('انضممت إلى «${group.name}»')),
                      );
                  },
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context) {
    final nameController = TextEditingController();
    final t = KhatwaTokens.of(context);
    var pages = 5;
    var isPublic = false;
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'إنشاء مجموعة',
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.w800,
                color: t.ink,
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              'سمِّها وحدّد وردها اليومي، ثم شارك كود الدعوة.',
              style: KhatwaText.body(t.muted),
            ),
            SizedBox(height: 16.h),
            TextField(
              controller: nameController,
              autofocus: true,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'اسم المجموعة',
                hintText: 'مثال: رفقة الفجر',
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              'الورد اليومي',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
            SizedBox(height: 8.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
              decoration: BoxDecoration(
                color: t.card,
                border: Border.all(color: t.line),
                borderRadius: BorderRadius.circular(18.r),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  _StepBtn(
                    icon: Lu.minus,
                    onTap: () => setSheetState(() {
                      if (pages > 1) pages--;
                    }),
                  ),
                  Column(
                    children: <Widget>[
                      Text(
                        '$pages',
                        style: TextStyle(
                          fontSize: 24.sp,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                      Text(
                        'صفحات كل يوم',
                        style: TextStyle(fontSize: 11.sp, color: t.muted),
                      ),
                    ],
                  ),
                  _StepBtn(
                    icon: Lu.plus,
                    onTap: () => setSheetState(() {
                      if (pages < 20) pages++;
                    }),
                  ),
                ],
              ),
            ),
            SizedBox(height: 10.h),
            Row(
              children: <Widget>[
                for (final value in <int>[1, 2, 3, 5, 10])
                  Expanded(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(end: 7.w),
                      child: GestureDetector(
                        onTap: () => setSheetState(() => pages = value),
                        child: Container(
                          padding: EdgeInsets.symmetric(vertical: 10.h),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: pages == value ? t.pri : t.soft,
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                          child: Text(
                            '$value',
                            style: TextStyle(
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w700,
                              color: pages == value
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : t.pri,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 14.h),
            Row(
              children: <Widget>[
                Expanded(
                  child: KhatwaChip(
                    label: 'عامة',
                    icon: Lu.globe,
                    selected: isPublic,
                    onTap: () => setSheetState(() => isPublic = true),
                  ),
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: KhatwaChip(
                    label: 'خاصة — بالدعوة',
                    icon: Lu.lock,
                    selected: !isPublic,
                    onTap: () => setSheetState(() => isPublic = false),
                  ),
                ),
              ],
            ),
            SizedBox(height: 18.h),
            KhatwaButton(
              label: 'إنشاء المجموعة',
              icon: Lu.users,
              height: 56,
              fontSize: 16,
              expand: true,
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty) return;
                ref
                    .read(demoControllerProvider.notifier)
                    .create(name: name, pages: pages, isPublic: isPublic);
                Navigator.of(sheetContext).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _joinByCode(BuildContext context) {
    final controller = TextEditingController();
    final t = KhatwaTokens.of(context);
    return showKhatwaSheet<void>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'الانضمام بكود دعوة',
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            'أدخل الكود الذي أرسله لك مشرف المجموعة.',
            style: KhatwaText.body(t.muted),
          ),
          SizedBox(height: 14.h),
          TextField(
            controller: controller,
            autofocus: true,
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 17.sp,
              letterSpacing: 3,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
            decoration: const InputDecoration(hintText: 'KHATWA-0000'),
          ),
          SizedBox(height: 14.h),
          KhatwaButton(
            label: 'انضمام',
            height: 54,
            expand: true,
            onPressed: () {
              ref
                  .read(demoControllerProvider.notifier)
                  .create(name: 'رفقة الدعوة', pages: 5, isPublic: false);
              Navigator.of(sheetContext).pop();
            },
          ),
        ],
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 42.w,
        height: 42.w,
        decoration: BoxDecoration(
          color: filled ? t.pri : t.card,
          shape: BoxShape.circle,
          border: Border.all(color: filled ? t.pri : t.line),
        ),
        child: Icon(
          icon,
          size: 20.w,
          color: filled ? Theme.of(context).colorScheme.onPrimary : t.ink,
        ),
      ),
    );
  }
}

class _PublicCard extends StatelessWidget {
  const _PublicCard({required this.group, required this.onTap});

  final DemoPublicGroup group;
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
          borderRadius: BorderRadius.circular(20.r),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 56.w,
              height: 56.w,
              decoration: BoxDecoration(
                gradient: Covers.gradient(group.color),
                borderRadius: BorderRadius.circular(17.r),
              ),
              child: Icon(_icon(group.icon), size: 27.w, color: Colors.white),
            ),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                  Text(
                    '${group.members} عضواً · '
                    '${group.pages == 1 ? 'صفحة واحدة' : '${group.pages} صفحات'} '
                    'يومياً',
                    style: TextStyle(fontSize: 13.sp, color: t.muted),
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
              decoration: BoxDecoration(
                color: t.pri,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                'انضم',
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _icon(String key) => switch (key) {
    'moon' => Lu.moon,
    'bookOpen' => Lu.bookOpen,
    'sunrise' => Lu.sunrise,
    'usersRound' => Lu.usersRound,
    _ => Lu.users,
  };
}

class _StepBtn extends StatelessWidget {
  const _StepBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46.w,
        height: 46.w,
        decoration: BoxDecoration(color: t.soft, shape: BoxShape.circle),
        child: Icon(icon, size: 20.w, color: t.ink),
      ),
    );
  }
}
