import 'package:flutter/foundation.dart';
import 'package:khatwa/features/prayer/data/calc.dart';

/// What a tapped prayer notification asks the app to show.
enum PrayerLaunchKind { adhan, open }

/// A prayer-notification tap, handed from the notification callback (which has
/// no `BuildContext`) to the app-level gate that can open the right screen.
@immutable
class PrayerLaunch {
  const PrayerLaunch({
    required this.kind,
    this.prayer,
    this.voiceId,
    this.fullScreen = false,
  });

  final PrayerLaunchKind kind;
  final Prayer? prayer;
  final String? voiceId;
  final bool fullScreen;
}

/// The one pending launch request. A cold start and a tap while the app is
/// already open both write here; the gate consumes it.
final ValueNotifier<PrayerLaunch?> prayerLaunch = ValueNotifier<PrayerLaunch?>(
  null,
);
