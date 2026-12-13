import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/display_fix_controller.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// «إصلاح التشوهات البصرية» — the Appearance row that trades Impeller for Skia
/// on the devices where Impeller draws garbage (owner, 2026-12-13).
///
/// Turning it **on** asks first: the fix costs the app its faster renderer, so
/// a member who is not seeing black squares or smeared controls should never
/// enable it by accident. Turning it **off** asks nothing — undoing a choice
/// needs no permission.
///
/// The switch is the marker file's own state ([DisplayFix]), so it always shows
/// what the next launch will actually do. It takes effect on a restart because
/// Impeller is chosen once, when the engine is created.
class DisplayFixRow extends ConsumerWidget {
  /// Creates the row.
  const DisplayFixRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final enabled = ref.watch(displayFixProvider);
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.displayFix,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                l10n.displayFixSub,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Switch(
          value: enabled,
          onChanged: (wanted) =>
              unawaited(_change(context, ref, wanted: wanted)),
        ),
      ],
    );
  }

  /// Asks (only when enabling), writes the marker, and says what happens next.
  Future<void> _change(
    BuildContext context,
    WidgetRef ref, {
    required bool wanted,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (wanted && await confirmDisplayFix(context) != true) return;

    final saved = await ref.read(displayFixProvider.notifier).set(wanted);
    if (messenger == null) return;
    final String message;
    if (!saved) {
      // The switch did not move, so saying "done" would be a lie.
      message = l10n.displayFixSaveFailed;
    } else if (wanted) {
      message = l10n.displayFixRestartNeeded;
    } else {
      message = l10n.displayFixOffNextLaunch;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The one question «إصلاح التشوهات البصرية» asks before it turns on.
///
/// Returns true only when the member chose «تفعيل».
///
/// A dimmed tap outside, a back press and «إلغاء» all answer false, so the
/// switch can never be turned on by something that was not a decision
/// (owner, 2026-12-13).
Future<bool?> confirmDisplayFix(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final card = isDark ? KhatwaColors.darkCard : Colors.white;
  final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
  final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
  final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;

  return showDialog<bool>(
    context: context,
    // The dim lives on the route's barrier, never inside the page: a painted
    // backdrop would swallow the outside tap.
    barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
    builder: (context) => Material(
      type: MaterialType.transparency,
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          constraints: const BoxConstraints(maxWidth: 380),
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: line),
          ),
          child: KhatwaDialogBody(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      LucideIcons.circleAlert,
                      size: 22,
                      color: KhatwaColors.gold,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.displayFixDialogTitle,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.displayFixDialogBody,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.8,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 18),
                KhatwaButton(
                  label: l10n.displayFixEnable,
                  expand: true,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: SizedBox(
                    width: double.infinity,
                    child: Text(
                      l10n.displayFixCancel,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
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
