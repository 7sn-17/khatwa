/// Khatwa prayer feature (مواقيت الصلاة).
///
/// The UI and the pure-Dart calculation engine came from the approved
/// `khatwa-prayer-flutter` package; this feature folder wires the real native
/// services behind them (GPS, compass, exact alarms, adhan audio, persistence)
/// and is opened from the «عُدّة» gateway.
library;

export 'application/prayer_controller.dart';
export 'application/prayer_providers.dart';
export 'data/adhan_plan.dart';
export 'data/adhan_player.dart';
export 'data/adhan_scheduler.dart';
export 'data/adhan_voices.dart';
export 'data/calc.dart';
export 'data/cities.dart';
export 'data/compass_service.dart';
export 'data/custom_voice_store.dart';
export 'data/location_service.dart';
export 'data/prayer_device.dart';
export 'data/prayer_store.dart';
export 'data/services.dart';
export 'data/time_zone.dart';
export 'data/travel_service.dart';
export 'data/voice_store.dart';
export 'data/widget_snapshot.dart';
export 'presentation/adhan_screen.dart';
export 'presentation/prayer_entry_screen.dart';
export 'presentation/prayer_entry_theme.dart';
export 'presentation/prayer_screen.dart';
export 'presentation/prayer_theme.dart';
export 'presentation/qibla_screen.dart';
export 'presentation/record_voice.dart';
export 'presentation/settings_screens.dart';
export 'presentation/widgets_gallery.dart';
