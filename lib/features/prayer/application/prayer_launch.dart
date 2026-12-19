import 'package:flutter/foundation.dart';

/// A prayer-notification tap, handed from the notification callback (which has
/// no `BuildContext`) to the app-level gate that opens the prayer section.
@immutable
class PrayerLaunch {
  const PrayerLaunch();
}

/// The one pending launch request. A cold start and a tap while the app is
/// already open both write here; the gate consumes it.
final ValueNotifier<PrayerLaunch?> prayerLaunch = ValueNotifier<PrayerLaunch?>(
  null,
);
