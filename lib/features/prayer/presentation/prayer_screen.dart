import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:khatwa/features/prayer/presentation/qibla_screen.dart';
import 'package:khatwa/features/prayer/presentation/settings_screens.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Prayer feature shell: المواقيت | صلاتي | تدبّر with floating liquid-glass
/// bar. Opens from the «عُدّة» gateway; back arrow returns there.
class PrayerScreen extends StatefulWidget {
  const PrayerScreen({super.key, required this.controller});
  final PrayerController controller;

  @override
  State<PrayerScreen> createState() => _PrayerScreenState();
}

class _PrayerScreenState extends State<PrayerScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        return Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: switch (_tab) {
                  0 => _TimesTab(controller: c),
                  1 => _TrackingTab(controller: c),
                  _ => _TadabburTab(controller: c),
                },
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: MediaQuery.paddingOf(context).bottom + 14,
                child: _GlassBar(
                  index: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// iOS-style liquid glass, tasteful: moderate blur/translucency, specular
/// top edge, sliding pill exactly aligned, no squash, no glow.
class _GlassBar extends StatelessWidget {
  const _GlassBar({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  static const List<(IconData, String)> _items = [
    (LucideIcons.clock, 'المواقيت'),
    (LucideIcons.check, 'صلاتي'),
    (LucideIcons.bookOpen, 'تدبّر'),
  ];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.35);
    final barHeight = 64 * scale;
    return Container(
      height: barHeight,
      // Translucent + specular edge + shadow gives the liquid-glass look
      // without a BackdropFilter: the app draws no blur layers anywhere (a
      // blurred animating scrim is what painted black rectangles on some
      // GPUs, and it costs a saveLayer every frame).
      decoration: BoxDecoration(
        color: dark
            ? PrayerColors.cardDark.withValues(alpha: 0.94)
            : Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.14)
              : PrayerColors.emerald.withValues(alpha: 0.12),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.10),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth / 3;
            return Stack(
              children: [
                // Specular top edge.
                Positioned(
                  top: 0,
                  left: 24,
                  right: 24,
                  height: 1,
                  child: Container(
                    color: Colors.white.withValues(alpha: dark ? 0.18 : 0.8),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  // RTL: first tab is rightmost.
                  right: index * w + 5,
                  top: 5,
                  width: w - 10,
                  height: barHeight - 10,
                  child: Container(
                    decoration: BoxDecoration(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.14)
                          : PrayerColors.emerald.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(27),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++)
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(32),
                          onTap: () => onChanged(i),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _items[i].$1,
                                size: 22,
                                color: i == index
                                    ? (dark
                                          ? PrayerColors.gold
                                          : PrayerColors.emerald)
                                    : Theme.of(context).colorScheme.onSurface
                                          .withValues(alpha: 0.55),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _items[i].$2,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: i == index
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i == index
                                      ? (dark
                                            ? PrayerColors.inkDark
                                            : PrayerColors.emeraldDeep)
                                      : Theme.of(context).colorScheme.onSurface
                                            .withValues(alpha: 0.55),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

IconData prayerIcon(Prayer p) => switch (p) {
  Prayer.fajr => LucideIcons.cloudMoon,
  Prayer.sunrise => LucideIcons.sunrise,
  Prayer.dhuhr => LucideIcons.sun,
  Prayer.asr => LucideIcons.cloudSun,
  Prayer.maghrib => LucideIcons.sunset,
  Prayer.isha => LucideIcons.moonStar,
};

class _Header extends StatelessWidget {
  const _Header({required this.controller, required this.onHero});
  final PrayerController controller;
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final fg = onHero ? Colors.white : Theme.of(context).colorScheme.onSurface;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        child: Row(
          children: [
            IconButton(
              icon: Icon(LucideIcons.arrowRight, color: fg),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Text(
                'مواقيت الصلاة',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
            IconButton(
              icon: Icon(LucideIcons.compass, color: fg),
              tooltip: 'القبلة',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      PrayerTheme(child: QiblaScreen(controller: controller)),
                ),
              ),
            ),
            IconButton(
              icon: Icon(LucideIcons.settings, color: fg),
              tooltip: 'الإعدادات',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PrayerTheme(
                    child: PrayerSettingsScreen(controller: controller),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimesTab extends StatelessWidget {
  const _TimesTab({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final next = c.next;
    final today = c.today;
    final hijri = hijriFromGregorian(c.now);
    final total = next.time.difference(next.periodStart).inSeconds;
    final elapsed = c.now.difference(next.periodStart).inSeconds;
    final progress = total <= 0 ? 0.0 : (elapsed / total).clamp(0.0, 1.0);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Hero with gradient blend into the background.
        Stack(
          children: [
            SizedBox(
              height: 300,
              width: double.infinity,
              child: Image.asset(
                c.heroAsset,
                fit: BoxFit.cover,
                // Gradient fallback if the asset is missing: never crash.
                errorBuilder: (_, _, _) => const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        PrayerColors.emeraldBright,
                        PrayerColors.emeraldDeep,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.45, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.28),
                      Colors.transparent,
                      bg,
                    ],
                  ),
                ),
              ),
            ),
            Column(
              children: [
                _Header(controller: c, onHero: true),
                const SizedBox(height: 26),
                Text(
                  'الصلاة القادمة',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  next.prayer.arabic,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  formatTimeAr(next.time),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'بعد ${formatCountdown(next.time.difference(c.now))}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 64),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      backgroundColor: Colors.white.withValues(alpha: 0.35),
                      valueColor: const AlwaysStoppedAnimation(
                        PrayerColors.gold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 54),
              ],
            ),
          ],
        ),
        // Floating times card overlapping the hero edge.
        Transform.translate(
          offset: const Offset(0, -44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.08)
                      : PrayerColors.emerald.withValues(alpha: 0.10),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.mapPin,
                          size: 16,
                          color: PrayerColors.emerald,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            c.settings.locationLabel,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${hijri.day} ${hijriMonthNames[hijri.month - 1]} '
                          '${hijri.year} هـ',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurface
                                .withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final p in Prayer.values)
                      _PrayerRow(
                        prayer: p,
                        time: today[p],
                        isNext:
                            p == next.prayer && next.time.day == today.date.day,
                        bellOn: c.settings.bellEnabled[p] ?? false,
                        onBell: (v) => c.setBell(p, v),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 70), // clear the floating glass bar
      ],
    );
  }
}

class _PrayerRow extends StatelessWidget {
  const _PrayerRow({
    required this.prayer,
    required this.time,
    required this.isNext,
    required this.bellOn,
    required this.onBell,
  });
  final Prayer prayer;
  final DateTime time;
  final bool isNext;
  final bool bellOn;
  final ValueChanged<bool> onBell;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? PrayerColors.gold : PrayerColors.emerald;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: isNext
            ? accent.withValues(alpha: dark ? 0.16 : 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            prayerIcon(prayer),
            size: 21,
            color: isNext
                ? accent
                : Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.6),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              prayer.arabic,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: isNext ? FontWeight.w800 : FontWeight.w500,
                color: isNext ? accent : null,
              ),
            ),
          ),
          Text(
            formatTimeAr(time),
            style: TextStyle(
              fontSize: 16,
              fontWeight: isNext ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              bellOn ? LucideIcons.bell : LucideIcons.bellOff,
              size: 19,
              color: bellOn
                  ? accent
                  : Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: 0.35),
            ),
            onPressed: () => onBell(!bellOn),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// صلاتي — tracking
// ---------------------------------------------------------------------------

const _weekdayNames = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
]; // DateTime.weekday 1..7

class _TrackingTab extends StatelessWidget {
  const _TrackingTab({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? PrayerColors.gold : PrayerColors.emerald;
    final today = DateTime(c.now.year, c.now.month, c.now.day);
    // Week starting Saturday (السبت .. الجمعة).
    final daysSinceSaturday = (today.weekday + 1) % 7;
    final saturday = today.subtract(Duration(days: daysSinceSaturday));
    final prayed = c.prayedOn(today);
    final times = c.today;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(controller: c, onHero: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: prayed.length / 5,
                          strokeWidth: 7,
                          backgroundColor: accent.withValues(alpha: 0.15),
                          valueColor: AlwaysStoppedAnimation(accent),
                        ),
                        Center(
                          child: Text(
                            '${prayed.length}/5',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'صلّيت ${prayed.length} من 5',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(LucideIcons.flame, size: 16, color: accent),
                          const SizedBox(width: 4),
                          Text(
                            'سلسلة ${c.streak} يوم',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface
                                  .withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              for (final p in obligatoryPrayers)
                Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: ListTile(
                    leading: Icon(prayerIcon(p), color: accent),
                    title: Text(
                      p.arabic,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(formatTimeAr(times[p])),
                    trailing: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => c.togglePrayed(p),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: prayed.containsKey(p)
                              ? accent
                              : Colors.transparent,
                          border: Border.all(
                            color: prayed.containsKey(p)
                                ? accent
                                : Theme.of(context).colorScheme.onSurface
                                      .withValues(alpha: 0.3),
                            width: 1.6,
                          ),
                        ),
                        child: prayed.containsKey(p)
                            ? const Icon(
                                LucideIcons.check,
                                size: 20,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              // Week row: السبت .. الجمعة with dates.
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final d = saturday.add(Duration(days: i));
                          final isToday = d == today;
                          final count = c.prayedOn(d).length;
                          return Column(
                            children: [
                              Text(
                                _weekdayNames[d.weekday - 1],
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isToday
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: isToday ? accent : null,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: count >= 5
                                      ? accent
                                      : accent.withValues(
                                          alpha: count == 0 ? 0.06 : 0.25,
                                        ),
                                  border: isToday
                                      ? Border.all(color: accent, width: 1.6)
                                      : null,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${d.day}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: count >= 5 ? Colors.white : null,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 96),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// تدبّر
// ---------------------------------------------------------------------------

class _Ayah {
  const _Ayah(this.text, this.reference, this.prompt);
  final String text;
  final String reference;
  final String prompt;
}

/// Curated offline set, kept deliberately small and exact: the reflections
/// travel with the feature and need no connection.
const _ayahs = [
  _Ayah(
    '﴿إِنَّ الصَّلَاةَ تَنْهَىٰ عَنِ الْفَحْشَاءِ وَالْمُنكَرِ﴾',
    'العنكبوت ٤٥',
    'اشو الشي اللي صلاتك عم تنهاك عنه هالأيام؟',
  ),
  _Ayah(
    '﴿وَقُل رَّبِّ زِدْنِي عِلْمًا﴾',
    'طه ١١٤',
    'اشو العلم اللي بدك تطلبه من ربك اليوم؟',
  ),
  _Ayah(
    '﴿إِنَّ مَعَ الْعُسْرِ يُسْرًا﴾',
    'الشرح ٦',
    'وين اليسر المخبى جوات عسرك الحالي؟',
  ),
  _Ayah(
    '﴿فَاذْكُرُونِي أَذْكُرْكُمْ وَاشْكُرُوا لِي وَلَا تَكْفُرُونِ﴾',
    'البقرة ١٥٢',
    'اشو النعمة اللي بدك تشكر ربك عليها هلق؟',
  ),
  _Ayah(
    '﴿وَهُوَ مَعَكُمْ أَيْنَ مَا كُنتُمْ﴾',
    'الحديد ٤',
    'كيف بيغير يومك إنك متذكر معية الله بكل لحظة؟',
  ),
  _Ayah(
    '﴿أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ﴾',
    'الرعد ٢٨',
    'اشو الذكر اللي بيطمن قلبك أكثر شي؟',
  ),
  _Ayah(
    '﴿وَقُلِ اعْمَلُوا فَسَيَرَى اللَّهُ عَمَلَكُمْ﴾',
    'التوبة ١٠٥',
    'اشو العمل الصغير اللي رح تبدأ فيه اليوم؟',
  ),
];

class _TadabburTab extends StatefulWidget {
  const _TadabburTab({required this.controller});
  final PrayerController controller;

  @override
  State<_TadabburTab> createState() => _TadabburTabState();
}

class _TadabburTabState extends State<_TadabburTab> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? PrayerColors.gold : PrayerColors.emerald;
    final ayah = _ayahs[_index % _ayahs.length];
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(controller: widget.controller, onHero: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 30, 22, 24),
              child: Column(
                children: [
                  Icon(LucideIcons.bookOpen, color: accent, size: 26),
                  const SizedBox(height: 18),
                  Text(
                    ayah.text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 24,
                      height: 1.9,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    ayah.reference,
                    style: TextStyle(color: accent, fontSize: 14),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    ayah.prompt,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.6,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: FilledButton.icon(
            onPressed: () => setState(() => _index++),
            icon: const Icon(LucideIcons.sparkles, size: 18),
            label: const Text('آية أخرى'),
            style: FilledButton.styleFrom(
              backgroundColor: dark
                  ? PrayerColors.cardDarkAlt
                  : PrayerColors.emerald,
              foregroundColor: dark ? PrayerColors.gold : Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
            ),
          ),
        ),
        const SizedBox(height: 96),
      ],
    );
  }
}
