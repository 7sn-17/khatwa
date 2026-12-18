import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';

void main() {
  test('city database size and Syrian towns present', () {
    expect(allCities.length, greaterThanOrEqualTo(429));
    for (final name in [
      'معرة مصرين',
      'سراقب',
      'أريحا',
      'جسر الشغور',
      'حارم',
      'الدانا',
      'أعزاز',
      'الباب',
      'منبج',
      'دمشق',
      'حلب',
    ]) {
      expect(cityByName(name), isNotNull, reason: name);
    }
  });

  test('Arabic-normalised search folds hamza and ة', () {
    expect(searchCities('ادلب').any((c) => c.nameAr == 'إدلب'), isTrue);
    expect(searchCities('مكه').any((c) => c.nameAr == 'مكة المكرمة'), isTrue);
    expect(searchCities('مسقط').first.countryIso, 'OM');
    expect(searchCities('مسقط').first.defaultMethod, Methods.gulf);
  });

  test('selecting a city auto-selects country method (controller)', () async {
    final c = PrayerController();
    await c.init();
    expect(c.settings.city.nameAr, 'معرة مصرين');
    expect(c.settings.method, Methods.mwl);
    expect(c.settings.adjustments[Prayer.dhuhr], 1);
    await c.selectCity(cityByName('القاهرة')!);
    expect(c.settings.method, Methods.egyptian);
    expect(c.settings.adjustments, isEmpty);
    c.dispose();
  });

  test('tracking toggle + streak', () async {
    final c = PrayerController();
    await c.init();
    for (final p in obligatoryPrayers) {
      await c.togglePrayed(p);
    }
    expect(c.prayedOn(c.now).length, 5);
    expect(c.streak, 1);
    await c.togglePrayed(Prayer.fajr); // undo
    expect(c.prayedOn(c.now).length, 4);
    c.dispose();
  });
}
