/// Adhkar card for the Today screen («الزمردية» design, owner-approved).
///
/// Replaces the «هذا الأسبوع» week container in its exact slot on Today.
/// Shows the adhkar category that fits the current time of day:
/// morning adhkar after Fajr, evening adhkar after Asr, sleep adhkar
/// at night. Tapping opens that category.
///
/// Owner rules baked in:
/// - No timing pill/label (no «وقتها الآن · بعد الفجر» or similar).
/// - Calm emerald-family colours in every state, evening included.
/// - Light and dark theme aware.
/// - Library outline icons only (Lucide, already in pubspec).
/// - Large-font responsive: text wraps, nothing truncates.
/// - After completion the card stays in place with a calm completed
///   look (gold check badge, «أتممتها اليوم، تقبل الله»), still
///   tappable to review; it never disappears or nags. When the next
///   period begins it switches to that category, fresh/uncompleted.
/// - In progress (opened, not finished) it shows «أكملت X من Y» with
///   a thin gold progress line at the card bottom.
library;

import 'package:khatwa/features/adhkar/application/adhkar_card_schedule.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

export 'package:khatwa/features/adhkar/application/adhkar_card_schedule.dart'
    show AdhkarCardState;

/// Which adhkar category the card currently points at.

/// The emerald adhkar card. Self-contained: drop it into the Today
/// screen where the week container used to be and wire [onTap] to the
/// existing adhkar category navigation.
class AdhkarTodayCard extends StatelessWidget {
  const AdhkarTodayCard({
    super.key,
    required this.onTap,
    this.state,
    this.fajr,
    this.asr,
    this.now,
    this.completedCount,
    this.totalCount,
    this.isCompleted,
    this.afterPrayerName,
  });

  /// Called with the resolved state so the caller opens the matching
  /// existing category screen (morning / evening / sleep).
  final ValueChanged<AdhkarCardState> onTap;

  /// Optional explicit state (tests, previews). When null the state is
  /// derived from [now] (defaults to the device clock) and prayer times.
  final AdhkarCardState? state;
  final DateTime? fajr;
  final DateTime? asr;
  final DateTime? now;

  /// Real completion state for the *current* category today, wired by
  /// the caller from the app's existing adhkar storage (persisted per
  /// day + category, reset daily). When the period rolls over the
  /// caller passes the new category's counts, so the card starts
  /// fresh automatically.
  ///
  /// [isCompleted] wins when set; otherwise completion is derived
  /// from [completedCount] >= [totalCount] (both provided, total > 0).
  /// With no counts the card shows its plain fresh look.
  final int? completedCount;
  final int? totalCount;
  final bool? isCompleted;

  /// Arabic prayer name for the after-prayer card subtitle.
  final String? afterPrayerName;

  static const _emerald = Color(0xFF0E5A4F);

  @override
  Widget build(BuildContext context) {
    final resolved =
        state ??
        adhkarCardSlotFor(
          now: now ?? DateTime.now(),
          fajr: fajr,
          asr: asr,
        ).state;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final total = totalCount;
    final done = completedCount;
    final completed =
        isCompleted ??
        (total != null && total > 0 && done != null && done >= total);
    final inProgress =
        !completed && total != null && total > 0 && done != null && done > 0;
    final progress = (total != null && total > 0 && done != null)
        ? (done / total).clamp(0.0, 1.0)
        : null;

    final (title, freshSubtitle, stateIcon) = switch (resolved) {
      AdhkarCardState.waking => (
        'أذكار الاستيقاظ',
        'ابدأ يومك بذكر الله',
        LucideIcons.sunrise,
      ),
      AdhkarCardState.morning => (
        'أذكار الصباح',
        'ابدأ يومك بذكر الله وحصّن نفسك',
        LucideIcons.sun,
      ),
      AdhkarCardState.evening => (
        'أذكار المساء',
        'اختم نهارك بذكر الله',
        LucideIcons.sunset,
      ),
      AdhkarCardState.sleep => (
        'أذكار النوم',
        'اذكر الله قبل أن تنام',
        LucideIcons.moonStar,
      ),
      AdhkarCardState.afterPrayer => (
        'أذكار بعد الصلاة',
        afterPrayerName == null
            ? 'أكمل أذكار الصلاة'
            : 'بعد صلاة $afterPrayerName',
        LucideIcons.sparkles,
      ),
    };
    final subtitle = completed
        ? 'أتممتها اليوم، تقبل الله'
        : inProgress
        ? 'أكملت $done من $total'
        : freshSubtitle;
    final icon = completed ? LucideIcons.check : stateIcon;

    // Exact approved simulation gradients (135deg, three stops);
    // evening/night only deepen within the emerald family.
    final gradient = switch (resolved) {
      AdhkarCardState.waking => const [
        Color(0xFF1A8068),
        Color(0xFF0F5F52),
        Color(0xFF0A443A),
      ],
      AdhkarCardState.morning => const [
        Color(0xFF177A63),
        Color(0xFF0E5A4F),
        Color(0xFF0A4238),
      ],
      AdhkarCardState.afterPrayer => const [
        Color(0xFF166F5A),
        Color(0xFF0E5448),
        Color(0xFF0A3E35),
      ],
      AdhkarCardState.evening => const [
        Color(0xFF155C4B),
        Color(0xFF0E4A3F),
        Color(0xFF09382F),
      ],
      AdhkarCardState.sleep => const [
        Color(0xFF12403A),
        Color(0xFF0B302C),
        Color(0xFF07241F),
      ],
    };
    // Completed: same emerald, deepened and slightly desaturated —
    // calm "done" look, no layout change.
    final effectiveGradient = completed
        ? [
            for (final c in gradient)
              Color.lerp(c, const Color(0xFF123B34), 0.45)!,
          ]
        : gradient;

    const titleStyle = TextStyle(
      color: Colors.white,
      fontSize: 22,
      height: 1.4,
      fontWeight: FontWeight.w700,
      fontFamily: 'IBM Plex Sans Arabic',
    );
    final subtitleStyle = TextStyle(
      color: Colors.white.withValues(alpha: 0.82),
      fontSize: 14,
      height: 1.65,
      fontFamily: 'IBM Plex Sans Arabic',
    );

    final radius = BorderRadius.circular(26);

    return Semantics(
      button: true,
      label: title,
      // No drop shadow at all (owner decision): a shadow under the
      // card reads as a defect band along the bottom edge. Separation
      // in light mode comes from the subtle hairline border only.
      // Clip everything — gradient, decorative ring, progress line
      // and the InkWell ripple/highlight — to the rounded corners.
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => onTap(resolved),
            borderRadius: radius,
            customBorder: RoundedRectangleBorder(borderRadius: radius),
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: effectiveGradient,
                  stops: const [0, 0.55, 1],
                ),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.09)
                      : _emerald.withValues(alpha: 0.14),
                ),
              ),
              child: Stack(
                children: [
                  // Soft decorative ring, bottom-inline-end, as approved.
                  PositionedDirectional(
                    end: -80,
                    bottom: -110,
                    child: Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.05),
                          width: 26,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    // Vertical padding only was reduced (owner request):
                    // same 18px sides, shorter top/bottom footprint.
                    padding: EdgeInsets.fromLTRB(
                      18,
                      12,
                      18,
                      inProgress ? 18 : 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: completed
                                ? const Color(0xFFC08A2E)
                                : Colors.white.withValues(alpha: 0.14),
                            border: Border.all(
                              color: completed
                                  ? const Color(0xFFFFE1A1)
                                        .withValues(alpha: 0.55)
                                  : Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Icon(
                            icon,
                            color: completed
                                ? Colors.white
                                : const Color(0xFFFFE1A1),
                            size: 34,
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(title, style: titleStyle),
                              Text(subtitle, style: subtitleStyle),
                            ],
                          ),
                        ),
                        const SizedBox(width: 15),
                        // Completed keeps the chevron: still tappable
                        // to reopen/review, just calmer.
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.15),
                          ),
                          child: Icon(
                            // RTL: forward is toward the start side.
                            Directionality.of(context) == TextDirection.rtl
                                ? LucideIcons.chevronLeft
                                : LucideIcons.chevronRight,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Thin gold progress line, in-progress only. Sits
                  // inside the card bottom so layout never jumps.
                  if (inProgress && progress != null)
                    PositionedDirectional(
                      start: 18,
                      end: 18,
                      bottom: 10,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 4,
                          backgroundColor: Colors.white.withValues(alpha: 0.18),
                          valueColor: const AlwaysStoppedAnimation(
                            Color(0xFFC08A2E),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
