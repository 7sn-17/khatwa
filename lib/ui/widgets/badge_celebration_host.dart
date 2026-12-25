import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/logic/providers/ranking_provider.dart';
import 'package:khatwa/ui/widgets/design/badge_celebration.dart';
import 'package:khatwa/ui/widgets/design/badges.dart';
import 'package:material_ui/material_ui.dart';

var _presentingBadges = false;

/// Presents the server's pending badge celebrations one at a time, then marks
/// each shown on the server so it never repeats. Fail-soft: a badge popup must
/// never block the app.
Future<void> presentBadgeCelebrations(
  BuildContext context,
  WidgetRef ref,
) async {
  if (_presentingBadges || !context.mounted) return;
  _presentingBadges = true;
  try {
    while (context.mounted) {
      final List<BadgeCelebrationData> waiting;
      try {
        ref.invalidate(badgeCelebrationsProvider);
        waiting = await ref.read(badgeCelebrationsProvider.future);
      } on Object {
        return;
      }
      if (waiting.isEmpty) return;
      final item = waiting.first;
      final badge = KhatwaBadges.tryById(item.badgeId);
      if (badge != null && context.mounted) {
        await BadgeCelebration.show(context, badge: badge, reason: item.reason);
      }
      if (!context.mounted) return;
      try {
        await ref.read(rankingRepositoryProvider).markCelebrationShown(item.id);
      } on Object {
        // Losing the mark repeats the popup once next time; stop this loop so
        // the same item cannot pop again and again while offline.
        return;
      }
      ref
        ..invalidate(badgeCelebrationsProvider)
        ..invalidate(badgeStatsProvider);
    }
  } finally {
    _presentingBadges = false;
  }
}

/// Kept for callers that only have a [WidgetRef] inside the shell.
void scheduleBadgeCelebrations(BuildContext context, WidgetRef ref) {
  unawaited(presentBadgeCelebrations(context, ref));
}
