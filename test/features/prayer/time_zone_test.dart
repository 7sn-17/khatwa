import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';

void main() {
  test('London resolves summer and winter offsets correctly', () {
    expect(utcOffsetHoursForZone('Europe/London', DateTime(2026, 7, 1)), 1);
    expect(utcOffsetHoursForZone('Europe/London', DateTime(2026, 1, 15)), 0);
  });

  test('the selected city uses its IANA zone, not a stored offset', () {
    final london = cityByKey('لندن', 'GB')!;
    final settings = PrayerSettings(city: london);
    expect(utcOffsetHoursForSettings(settings, DateTime(2026, 7, 1)), 1);
    expect(utcOffsetHoursForSettings(settings, DateTime(2026, 1, 15)), 0);
    // The stored standard offset stays untouched for display/fallback.
    expect(settings.city.utcOffsetHours, 0);
  });

  test('GPS mode follows the device, not the stored city', () {
    final settings = PrayerSettings(city: cityByKey('لندن', 'GB')!)
      ..useGps = true
      ..gpsLatitude = 33.5
      ..gpsLongitude = 36.3;
    final date = DateTime(2026, 7, 1);
    expect(
      utcOffsetHoursForSettings(settings, date),
      deviceUtcOffsetHours(date),
    );
  });

  test('unknown zones fall back instead of throwing', () {
    expect(
      utcOffsetHoursForZone(
        'Nowhere/Imaginary',
        DateTime(2026, 7, 1),
        fallback: 3,
      ),
      3,
    );
  });
}
