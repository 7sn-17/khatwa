// Arabic copy and wide layout expressions run past 80 columns, and small
// widgets are rebuilt on every state change, so const-ness buys nothing here.
// ignore_for_file: lines_longer_than_80_chars, prefer_const_constructors
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:khatwa/core/media/image_cache.dart';
import 'package:khatwa/core/media/image_urls.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/presentation/update_failure_text.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/demo/demo_state.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/image_providers.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/theme_mode_controller.dart';
import 'package:khatwa/ui/widgets/design/day_night_switch.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/sheets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The sub-screen header: back button, title and one calm subtitle.
class _SubHead extends StatelessWidget {
  const _SubHead({required this.title, required this.onBack, this.subtitle});

  final String title;
  final String? subtitle;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Row(
        children: <Widget>[
          GestureDetector(
            onTap: onBack,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(title, style: KhatwaText.screenTitle(t.ink)),
                if (subtitle != null)
                  Text(subtitle!, style: KhatwaText.screenSub(t.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// الإعدادات: the compact profile strip, quick stats, appearance, and the
/// grouped rows — the prototype's `#view-settings`.
class SettingsView extends ConsumerStatefulWidget {
  /// Creates the settings screen.
  const SettingsView({
    required this.onBack,
    required this.onOpenStats,
    required this.onOpenPrivacy,
    required this.onOpenAbout,
    required this.onCreate,
    super.key,
  });

  /// Goes back.
  final VoidCallback onBack;

  /// Opens إحصائياتي.
  final VoidCallback onOpenStats;

  /// Opens الخصوصية.
  final VoidCallback onOpenPrivacy;

  /// Opens حول التطبيق.
  final VoidCallback onOpenAbout;

  /// Opens إنشاء مجموعة.
  final VoidCallback onCreate;

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  bool _checking = false;
  bool _avatarBusy = false;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    final profile = ref.watch(profileControllerProvider).value;
    final account = ref.watch(accountUserProvider);
    final version = ref.watch(installedVersionProvider).value;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final email = account?.email ?? 'hassan@example.com';
    final name = profile?.displayName ?? account?.name ?? 'حسن المحمد';
    final avatarUrl = profile?.avatarUrl;

    return ListView(
      padding: subPadding(),
      children: <Widget>[
        _SubHead(
          title: 'الإعدادات',
          subtitle: 'حسابك ونشاطك وخصوصيتك',
          onBack: widget.onBack,
        ),
        SizedBox(height: 8.h),
        Container(
          padding: EdgeInsets.all(14.w),
          decoration: BoxDecoration(
            color: t.card,
            border: Border.all(color: t.line),
            borderRadius: BorderRadius.circular(20.r),
          ),
          child: Row(
            children: <Widget>[
              GestureDetector(
                onTap: _avatarBusy ? null : () => unawaited(_pickAvatar()),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Container(
                      width: 54.w,
                      height: 54.w,
                      padding: EdgeInsets.all(2.w),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: t.gold2, width: 2),
                      ),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.pri,
                          shape: BoxShape.circle,
                        ),
                        child: _avatarBusy
                            ? SizedBox(
                                width: 20.w,
                                height: 20.w,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : KhatwaAvatar(
                                name: name,
                                size: 50,
                                imageUrl: avatarUrl,
                                backgroundColor: t.pri,
                              ),
                      ),
                    ),
                    PositionedDirectional(
                      bottom: -2.h,
                      end: -2.w,
                      child: Container(
                        width: 22.w,
                        height: 22.w,
                        decoration: BoxDecoration(
                          color: t.card,
                          shape: BoxShape.circle,
                          border: Border.all(color: t.gold2, width: 1.5),
                        ),
                        child: Icon(Lu.camera, size: 12.w, color: t.goldText),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5.sp,
                        fontWeight: FontWeight.w800,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.sp, color: t.muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 11.w, vertical: 6.h),
                decoration: BoxDecoration(
                  color: t.goldSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Lu.flame, size: 15.w, color: t.gold),
                    SizedBox(width: 5.w),
                    Text(
                      '${demo.streak} يوم',
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: t.goldText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 10.h),
        GestureDetector(
          onTap: widget.onOpenStats,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 11.h),
            decoration: BoxDecoration(
              color: t.soft,
              borderRadius: BorderRadius.circular(18.r),
            ),
            child: Row(
              children: <Widget>[
                _QuickStat(value: '${demo.pagesRead}', label: 'صفحة قرأتها'),
                _QuickStat(value: '${demo.pointsToday}', label: 'نقطة اليوم'),
                _QuickStat(value: '${demo.freezes}', label: 'تجميد متاح'),
              ],
            ),
          ),
        ),
        const SetLabel('المظهر'),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
          decoration: BoxDecoration(
            color: t.card,
            border: Border.all(color: t.line),
            borderRadius: BorderRadius.circular(18.r),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'المظهر',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      isDark ? 'الوضع الليلي' : 'الوضع النهاري',
                      style: TextStyle(fontSize: 12.5.sp, color: t.muted),
                    ),
                  ],
                ),
              ),
              DayNightSwitch(
                isDark: isDark,
                semanticLabel: 'الوضع الليلي',
                onChanged: (_) => unawaited(
                  ref
                      .read(themeModeControllerProvider.notifier)
                      .toggle(Theme.of(context).brightness),
                ),
              ),
            ],
          ),
        ),
        const SetLabel('نشاطي'),
        RowsCard(
          children: <Widget>[
            SettingRow(
              icon: Lu.trendingUp,
              tone: TileTone.gold,
              title: 'إحصائياتي',
              subtitle: 'صفحاتك وثباتك وختماتك',
              value: '${demo.pagesRead} صفحة',
              showChevron: true,
              onTap: widget.onOpenStats,
            ),
            SettingRow(
              icon: Lu.shield,
              tone: TileTone.blue,
              title: 'الخصوصية',
              subtitle: 'من يرى تقدّمك',
              value: switch (demo.privacy) {
                'everyone' => 'الجميع',
                'none' => 'لا أحد',
                _ => 'أعضاء مجموعاتي',
              },
              showChevron: true,
              onTap: widget.onOpenPrivacy,
            ),
          ],
        ),
        const SetLabel('التنبيهات'),
        RowsCard(
          children: <Widget>[
            SettingRow(
              icon: Lu.bell,
              tone: TileTone.rose,
              title: 'إشعارات الورد',
              subtitle: '6 صباحًا، وتذكير العصر، وتحذير 10 مساءً',
              trailing: Switch(value: true, onChanged: (_) {}),
            ),
          ],
        ),
        const SetLabel('التطبيق'),
        RowsCard(
          children: <Widget>[
            SettingRow(
              icon: Lu.refreshCw,
              tone: TileTone.gold,
              title: 'تحديثات التطبيق',
              subtitle: _checking
                  ? 'جارٍ التحقق…'
                  : 'اضغط للتحقق من أحدث إصدار',
              value: version?.label,
              trailing: _checking
                  ? SizedBox(
                      width: 18.w,
                      height: 18.w,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onTap: _checking ? null : () => unawaited(_check()),
            ),
            SettingRow(
              icon: Lu.info,
              title: 'حول التطبيق',
              subtitle: 'عن خطوة والتواصل مع المطوّر',
              showChevron: true,
              onTap: widget.onOpenAbout,
            ),
            SettingRow(
              icon: Lu.share2,
              title: 'مشاركة التطبيق',
              subtitle: 'ادعُ رفقتك إلى خطوة',
              onTap: () => unawaited(
                launchUrl(
                  Uri.parse(
                    'https://github.com/7sn-17/khatwa/releases/latest/'
                    'download/Khatwa.apk',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ),
          ],
        ),
        const SetLabel('الحساب'),
        RowsCard(
          children: <Widget>[
            SettingRow(
              icon: Lu.logOut,
              title: 'تسجيل الخروج',
              onTap: () async {
                final router = GoRouter.of(context);
                await ref.read(profileControllerProvider.notifier).signOut();
                unawaited(KhatwaImageCache.clear());
                router.go('/login');
              },
            ),
            SettingRow(
              icon: Lu.trash2,
              title: 'حذف الحساب',
              subtitle: 'حذف حسابك وكل بياناتك نهائيًا',
              danger: true,
              onTap: () async {
                final confirmed = await showKhatwaConfirm(
                  context,
                  title: 'حذف الحساب نهائياً؟',
                  body:
                      'سيُحذف حسابك وكل بياناتك ومجموعاتك، '
                      'ولا يمكن التراجع عن ذلك.',
                  confirmLabel: 'نعم، احذف حسابي',
                  cancelLabel: 'إلغاء',
                  icon: Lu.trash2,
                );
                if (!confirmed || !context.mounted) return;
                final router = GoRouter.of(context);
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await ref
                      .read(profileControllerProvider.notifier)
                      .deleteAccount();
                  unawaited(KhatwaImageCache.clear());
                  router.go('/login');
                } on Object {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('تعذّر حذف الحساب')),
                  );
                }
              },
            ),
          ],
        ),
        SizedBox(height: 12.h),
      ],
    );
  }

  Future<void> _pickAvatar() async {
    final t = KhatwaTokens.of(context);
    final hasPhoto =
        (ref.read(profileControllerProvider).value?.avatarUrl ?? '').isNotEmpty;
    final action = await showKhatwaSheet<String>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'صورة الحساب',
            style: TextStyle(
              fontSize: 19.sp,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          SizedBox(height: 5.h),
          Text(
            'تظهر صورتك لرفقتك في المجموعات والترتيب. تُقصّ تلقائيًا على الوجه.',
            style: KhatwaText.body(t.muted),
          ),
          SizedBox(height: 12.h),
          SettingRow(
            icon: Lu.camera,
            tone: TileTone.gold,
            title: hasPhoto ? 'تغيير الصورة' : 'اختيار من المعرض',
            subtitle: 'JPG أو PNG — تُرفع مرة واحدة وتُحفظ على جهازك',
            showChevron: true,
            onTap: () => Navigator.of(sheetContext).pop('pick'),
          ),
          if (hasPhoto)
            SettingRow(
              icon: Lu.trash2,
              title: 'إزالة الصورة',
              subtitle: 'يظهر حرفك الأول بدلًا منها',
              danger: true,
              onTap: () => Navigator.of(sheetContext).pop('remove'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;

    if (action == 'remove') {
      try {
        await ref.read(profileControllerProvider.notifier).setAvatar(null);
        if (mounted) _message('أُزيلت الصورة');
      } on Object {
        if (mounted) _message('تعذّر حفظ التغيير، جرّب مرة أخرى');
      }
      return;
    }

    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 90,
    );
    if (picked == null || !mounted) return;
    setState(() => _avatarBusy = true);
    try {
      final bytes = await picked.readAsBytes();
      final upload = await ref
          .read(imageKitServiceProvider)
          .upload(
            bytes: bytes,
            fileName: 'avatar-${DateTime.now().millisecondsSinceEpoch}.jpg',
          );
      // Seed the disk cache with the bytes we already have, so the new photo
      // appears instantly instead of downloading again.
      final cached = ImageUrls.avatar(upload.url);
      if (cached != null) await KhatwaImageCache.seed(cached, bytes);
      await ref.read(profileControllerProvider.notifier).setAvatar(upload.url);
      if (mounted) _message('تم تحديث صورتك');
    } on Object {
      if (mounted) {
        _message('تعذّر رفع الصورة، تحقّق من الاتصال وجرّب مرة أخرى');
      }
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(updateControllerProvider.notifier).check(force: true);
      await ref.read(patchControllerProvider.notifier).checkNow();
      if (!mounted) return;
      final update = ref.read(updateControllerProvider);
      final patch = ref.read(patchControllerProvider);
      if (patch.failureKind != null) {
        _message(updateFailureText(l10n, patch.failureKind!));
        return;
      }
      if (update.errorKind != null) {
        _message(updateFailureText(l10n, update.errorKind!));
        return;
      }
      if (!update.hasUpdate) _message('أنت على أحدث إصدار');
    } on Object {
      _message(updateFailureText(l10n, UpdateFailureKind.unknown));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

class _QuickStat extends StatelessWidget {
  const _QuickStat({required this.value, required this.label});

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
            style: TextStyle(fontSize: 11.sp, color: t.muted),
          ),
        ],
      ),
    );
  }
}

/// إحصائياتي.
class StatsView extends ConsumerWidget {
  /// Creates the statistics screen.
  const StatsView({required this.onBack, super.key});

  /// Goes back.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    final pct = (demo.pagesRead % 604) / 604;

    return ListView(
      padding: subPadding(),
      children: <Widget>[
        _SubHead(
          title: 'إحصائياتي',
          subtitle: 'ثباتك وصفحاتك عبر مجموعاتك',
          onBack: onBack,
        ),
        SizedBox(height: 10.h),
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'صفحات قرأتها عبر مجموعاتك',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: const Color(0xFFCFE8DD),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    '${demo.pagesRead}',
                    style: TextStyle(
                      fontSize: 42.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(width: 6.w),
                  Text(
                    'صفحة',
                    style: TextStyle(
                      fontSize: 15.sp,
                      color: const Color(0xFFCFE8DD),
                    ),
                  ),
                ],
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 7.h,
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                  color: t.gold2,
                ),
              ),
              SizedBox(height: 7.h),
              Text(
                'تعادل ${(pct * 100).round()}% من المصحف كاملاً',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: const Color(0xFFCFE8DD),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 10.h),
        Row(
          children: <Widget>[
            Expanded(
              child: _Kpi(
                icon: Lu.star,
                value: '${demo.pointsToday}',
                label: 'نقطة اليوم',
              ),
            ),
            SizedBox(width: 9.w),
            Expanded(
              child: _Kpi(
                icon: Lu.snowflake,
                value: '${demo.freezes}',
                label: 'تجميد متاح',
              ),
            ),
            SizedBox(width: 9.w),
            Expanded(
              child: _Kpi(icon: Lu.target, value: '92%', label: 'نسبة الثبات'),
            ),
          ],
        ),
        SizedBox(height: 10.h),
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Lu.calendar, size: 18.w, color: t.pri),
                  SizedBox(width: 7.w),
                  Text(
                    'صفحاتك',
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14.h),
              SizedBox(
                height: 120.h,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 3.w),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              Container(
                                height: (36 + (i * 13) % 62).h,
                                decoration: BoxDecoration(
                                  color: i == 6 ? t.gold : t.pri,
                                  borderRadius: BorderRadius.circular(8.r),
                                ),
                              ),
                              SizedBox(height: 5.h),
                              Text(
                                '${5 + i}',
                                style: TextStyle(
                                  fontSize: 10.sp,
                                  color: t.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 10.h),
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Lu.users, size: 18.w, color: t.pri),
                  SizedBox(width: 7.w),
                  Text(
                    'مجموعاتك وختماتها',
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 6.h),
              for (final group in demo.groups)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 9.h),
                  child: Row(
                    children: <Widget>[
                      CoverTile(
                        color: group.color,
                        icon: Lu.users,
                        size: 38,
                        radius: 12,
                      ),
                      SizedBox(width: 11.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              group.name,
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w700,
                                color: t.ink,
                              ),
                            ),
                            Text(
                              '${group.pages} صفحات يومياً · '
                              'سلسلة ${group.streak}',
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                color: t.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${group.khatmah}%',
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: t.pri,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: 12.h),
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(vertical: 12.h, horizontal: 6.w),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(16.r),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 19.w, color: t.gold),
          Text(
            value,
            style: TextStyle(
              fontSize: 18.sp,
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

/// الخصوصية.
class PrivacyView extends ConsumerWidget {
  /// Creates the privacy screen.
  const PrivacyView({required this.onBack, required this.onDone, super.key});

  /// Goes back.
  final VoidCallback onBack;

  /// Leaves after deleting the account.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = KhatwaTokens.of(context);
    final demo = ref.watch(demoControllerProvider);
    const options = <(String, String, String, IconData)>[
      ('everyone', 'الجميع', 'كل مستخدمي خطوة', Lu.globe),
      ('groups', 'أعضاء مجموعاتي', 'رفقتك فقط', Lu.users),
      ('none', 'لا أحد', 'تقدّمك خاص بك', Lu.lock),
    ];

    return ListView(
      padding: subPadding(),
      children: <Widget>[
        _SubHead(
          title: 'الخصوصية',
          subtitle: 'أنت من يقرّر ما يراه الآخرون',
          onBack: onBack,
        ),
        SizedBox(height: 10.h),
        Container(
          padding: EdgeInsets.all(16.w),
          decoration: BoxDecoration(
            color: t.soft,
            borderRadius: BorderRadius.circular(20.r),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 38.w,
                height: 38.w,
                decoration: BoxDecoration(
                  color: t.card,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(Lu.shield, size: 19.w, color: t.pri),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'تقدّمك لك، وتشاركه باختيارك',
                      style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w700,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      'وردك وصفحاتك لا يراها أحد إلا من تسمح له هنا. '
                      'تغيير أي خيار يسري فورًا.',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: t.muted,
                        height: 1.8,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 12.h),
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Lu.eye, size: 18.w, color: t.pri),
                  SizedBox(width: 7.w),
                  Text(
                    'من يرى تقدّمي؟',
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12.h),
              for (final (value, title, subtitle, icon) in options)
                Padding(
                  padding: EdgeInsets.only(bottom: 9.h),
                  child: GestureDetector(
                    onTap: () => ref
                        .read(demoControllerProvider.notifier)
                        .setPrivacy(value),
                    child: Container(
                      padding: EdgeInsets.all(13.w),
                      decoration: BoxDecoration(
                        color: demo.privacy == value ? t.soft : t.card,
                        border: Border.all(
                          color: demo.privacy == value ? t.pri : t.line,
                          width: demo.privacy == value ? 1.5 : 1,
                        ),
                        borderRadius: BorderRadius.circular(17.r),
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 42.w,
                            height: 42.w,
                            decoration: BoxDecoration(
                              color: demo.privacy == value ? t.pri : t.soft,
                              borderRadius: BorderRadius.circular(13.r),
                            ),
                            child: Icon(
                              icon,
                              size: 20.w,
                              color: demo.privacy == value
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : t.pri,
                            ),
                          ),
                          SizedBox(width: 12.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  title,
                                  style: TextStyle(
                                    fontSize: 14.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: t.ink,
                                  ),
                                ),
                                Text(
                                  subtitle,
                                  style: TextStyle(
                                    fontSize: 12.sp,
                                    color: t.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            demo.privacy == value
                                ? Lu.circleCheck
                                : Lu.chevronLeft,
                            size: 20.w,
                            color: demo.privacy == value ? t.pri : t.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: 12.h),
        KhatwaCard(
          child: SettingRow(
            icon: Lu.trash2,
            title: 'حذف الحساب',
            subtitle: 'حذف حسابك وكل بياناتك نهائيًا',
            danger: true,
            showChevron: true,
            onTap: () async {
              final confirmed = await showKhatwaConfirm(
                context,
                title: 'حذف الحساب نهائياً؟',
                body:
                    'سيُحذف حسابك وكل بياناتك ومجموعاتك، '
                    'ولا يمكن التراجع عن ذلك.',
                confirmLabel: 'نعم، احذف حسابي',
                cancelLabel: 'إلغاء',
                icon: Lu.trash2,
              );
              if (!confirmed || !context.mounted) return;
              try {
                await ref
                    .read(profileControllerProvider.notifier)
                    .deleteAccount();
                unawaited(KhatwaImageCache.clear());
                if (context.mounted) context.go('/login');
              } on Object {
                onDone();
              }
            },
          ),
        ),
        SizedBox(height: 12.h),
      ],
    );
  }
}

/// حول التطبيق.
class AboutView extends StatelessWidget {
  /// Creates the about screen.
  const AboutView({required this.onBack, super.key});

  /// Goes back.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return ListView(
      padding: subPadding(),
      children: <Widget>[
        _SubHead(title: 'حول التطبيق', onBack: onBack),
        SizedBox(height: 10.h),
        HeroCard(
          padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 28.h),
          child: Column(
            children: <Widget>[
              Container(
                width: 76.w,
                height: 76.w,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(23.r),
                  border: Border.all(color: t.gold2, width: 1.5),
                ),
                child: Icon(Lu.footprints, size: 37.w, color: Colors.white),
              ),
              SizedBox(height: 14.h),
              Text(
                'خطوة',
                style: TextStyle(
                  fontSize: 30.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.3,
                ),
              ),
              Text(
                'خطوة نحو رضا الله',
                style: TextStyle(
                  fontSize: 14.5.sp,
                  fontWeight: FontWeight.w700,
                  color: t.gold2,
                ),
              ),
              SizedBox(height: 13.h),
              Text(
                'وردك القرآني اليومي، تقرأه مع رفقتك وتحافظ به على ثباتك '
                'يوماً بعد يوم.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5.sp,
                  color: const Color(0xFFCFE6DA),
                  height: 2,
                ),
              ),
            ],
          ),
        ),
        const SetLabel('عن خطوة'),
        KhatwaCard(
          padding: EdgeInsets.symmetric(horizontal: 17.w, vertical: 16.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'خطوة تطبيق ورد قرآني يومي جماعي: تنشئ مجموعة مع رفقتك '
                'أو تنضم إلى مجموعة، وتختارون عدد الصفحات التي تقرأونها '
                'كل يوم.',
                style: TextStyle(fontSize: 13.5.sp, color: t.ink, height: 2),
              ),
              SizedBox(height: 8.h),
              Text(
                'كل يوم يصلك وردك، فتقرأه وتؤكّد إتمامك، وترى تقدّم رفقتك '
                'وتشجّعهم، حتى تحافظوا معاً على الثبات وتكملوا الختمة.',
                style: TextStyle(fontSize: 13.5.sp, color: t.muted, height: 2),
              ),
            ],
          ),
        ),
        const SetLabel('ماذا يقدّم لك؟'),
        Row(
          children: <Widget>[
            Expanded(
              child: _Feature(
                icon: Lu.bookOpen,
                title: 'ورد يومي',
                body: 'صفحاتك كل يوم بحسب ما اخترته مجموعتك.',
              ),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: _Feature(
                icon: Lu.usersRound,
                title: 'رفقة تشجّعك',
                body: 'ترى من أتمّ ورده، وتشجّع من تأخّر.',
                gold: true,
              ),
            ),
          ],
        ),
        SizedBox(height: 10.h),
        Row(
          children: <Widget>[
            Expanded(
              child: _Feature(
                icon: Lu.flame,
                title: 'سلسلة الثبات',
                body: 'حافظ على أيامك المتتالية دون انقطاع.',
                gold: true,
              ),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: _Feature(
                icon: Lu.trophy,
                title: 'نقاط وترتيب',
                body: 'نقاط يومك وترتيبك بين رفقتك.',
              ),
            ),
          ],
        ),
        const SetLabel('تواصل مع المطوّر'),
        Text(
          'عندك ملاحظة أو اقتراح، أو واجهتك مشكلة؟ راسلني مباشرة.',
          style: TextStyle(fontSize: 12.5.sp, color: t.muted, height: 1.9),
        ),
        SizedBox(height: 10.h),
        RowsCard(
          children: <Widget>[
            SettingRow(
              icon: Lu.messageCircle,
              title: 'واتساب',
              subtitle: '+963 984 623 461',
              showChevron: true,
              onTap: () => launchUrl(
                Uri.parse('https://wa.me/963984623461'),
                mode: LaunchMode.externalApplication,
              ),
            ),
            SettingRow(
              icon: Lu.send,
              title: 'تلجرام',
              subtitle: '@DOVx3',
              showChevron: true,
              onTap: () => launchUrl(
                Uri.parse('https://t.me/DOVx3'),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ],
        ),
        SizedBox(height: 12.h),
      ],
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({
    required this.icon,
    required this.title,
    required this.body,
    this.gold = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(18.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38.w,
            height: 38.w,
            margin: EdgeInsets.only(bottom: 9.h),
            decoration: BoxDecoration(
              color: gold ? t.goldSoft : t.soft,
              borderRadius: BorderRadius.circular(12.r),
            ),
            child: Icon(icon, size: 19.w, color: gold ? t.goldText : t.pri),
          ),
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w800,
              color: t.ink,
            ),
          ),
          SizedBox(height: 3.h),
          Text(
            body,
            style: TextStyle(fontSize: 11.5.sp, color: t.muted, height: 1.75),
          ),
        ],
      ),
    );
  }
}

/// إنشاء مجموعة.
class CreateGroupView extends ConsumerStatefulWidget {
  /// Creates the create-group screen.
  const CreateGroupView({
    required this.onBack,
    required this.onDone,
    super.key,
  });

  /// Goes back.
  final VoidCallback onBack;

  /// Leaves after creating.
  final VoidCallback onDone;

  @override
  ConsumerState<CreateGroupView> createState() => _CreateGroupViewState();
}

class _CreateGroupViewState extends ConsumerState<CreateGroupView> {
  final TextEditingController _name = TextEditingController();
  int _pages = 5;
  bool _public = false;
  bool _invalid = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return ListView(
      padding: subPadding(),
      children: <Widget>[
        _SubHead(title: 'إنشاء مجموعة', onBack: widget.onBack),
        SizedBox(height: 10.h),
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: _name,
                maxLength: 40,
                onChanged: (_) => setState(() => _invalid = false),
                decoration: InputDecoration(
                  labelText: 'اسم المجموعة',
                  hintText: 'مثال: رفقة الفجر',
                  errorText: _invalid ? 'اكتب اسم المجموعة أولاً.' : null,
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
              Text(
                'كم صفحة يقرأ كل عضو كل يوم؟',
                style: TextStyle(fontSize: 12.5.sp, color: t.muted),
              ),
              SizedBox(height: 10.h),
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
                    GestureDetector(
                      onTap: () => setState(() {
                        if (_pages > 1) _pages--;
                      }),
                      child: Container(
                        width: 46.w,
                        height: 46.w,
                        decoration: BoxDecoration(
                          color: t.soft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Lu.minus, size: 20.w, color: t.ink),
                      ),
                    ),
                    Column(
                      children: <Widget>[
                        Text(
                          '$_pages',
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
                    GestureDetector(
                      onTap: () => setState(() {
                        if (_pages < 20) _pages++;
                      }),
                      child: Container(
                        width: 46.w,
                        height: 46.w,
                        decoration: BoxDecoration(
                          color: t.soft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Lu.plus, size: 20.w, color: t.ink),
                      ),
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
                          onTap: () => setState(() => _pages = value),
                          child: Container(
                            padding: EdgeInsets.symmetric(vertical: 10.h),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _pages == value ? t.pri : t.soft,
                              borderRadius: BorderRadius.circular(12.r),
                            ),
                            child: Text(
                              '$value',
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w700,
                                color: _pages == value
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
              SizedBox(height: 10.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 11.h),
                decoration: BoxDecoration(
                  color: t.goldSoft,
                  borderRadius: BorderRadius.circular(13.r),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Lu.bookOpen, size: 18.w, color: t.goldText),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(
                        'بهذا المعدل تُختم الختمة كاملة في نحو '
                        '${(604 / _pages).ceil()} يوماً بإذن الله.',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: t.goldText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 12.h),
        KhatwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'خصوصية المجموعة',
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              SizedBox(height: 10.h),
              Row(
                children: <Widget>[
                  Expanded(
                    child: KhatwaChip(
                      label: 'عامة',
                      icon: Lu.globe,
                      selected: _public,
                      onTap: () => setState(() => _public = true),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: KhatwaChip(
                      label: 'خاصة — بالدعوة',
                      icon: Lu.lock,
                      selected: !_public,
                      onTap: () => setState(() => _public = false),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: 16.h),
        KhatwaButton(
          label: 'إنشاء المجموعة',
          icon: Lu.users,
          height: 58,
          fontSize: 16,
          expand: true,
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) {
              setState(() => _invalid = true);
              return;
            }
            ref
                .read(demoControllerProvider.notifier)
                .create(name: name, pages: _pages, isPublic: _public);
            widget.onDone();
          },
        ),
        SizedBox(height: 12.h),
      ],
    );
  }
}
