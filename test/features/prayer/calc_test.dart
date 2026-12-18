import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';

String hm(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

void expectTimes(
  PrayerTimes t,
  Map<Prayer, String> expected, {
  int toleranceMinutes = 0,
}) {
  expected.forEach((p, want) {
    final parts = want.split(':');
    final wantMinutes = int.parse(parts[0]) * 60 + int.parse(parts[1]);
    final gotMinutes = t[p].hour * 60 + t[p].minute;
    expect(
      (gotMinutes - wantMinutes).abs(),
      lessThanOrEqualTo(toleranceMinutes),
      reason: '${p.name}: got ${hm(t[p])}, want $want',
    );
  });
}

void main() {
  final date = DateTime(2026, 12, 18);

  test('Makkah Umm al-Qura 2026-12-18 exact vs Aladhan', () {
    final t = calculatePrayerTimes(
      date: date,
      latitude: 21.4225,
      longitude: 39.8262,
      utcOffsetHours: 3,
      method: Methods.ummAlQura,
    );
    expectTimes(t, {
      Prayer.fajr: '5:31',
      Prayer.sunrise: '6:52',
      Prayer.dhuhr: '12:17',
      Prayer.asr: '15:21',
      Prayer.maghrib: '17:42',
      Prayer.isha: '19:12',
    });
  });

  test('Cairo Egyptian 2026-12-18 exact vs Aladhan', () {
    final t = calculatePrayerTimes(
      date: date,
      latitude: 30.0444,
      longitude: 31.2357,
      utcOffsetHours: 2,
      method: Methods.egyptian,
    );
    expectTimes(t, {
      Prayer.fajr: '5:12',
      Prayer.sunrise: '6:45',
      Prayer.dhuhr: '11:52',
      Prayer.asr: '14:40',
      Prayer.maghrib: '16:58',
      Prayer.isha: '18:21',
    });
  });

  test('Istanbul Diyanet 2026-12-18 within 1 minute of Aladhan', () {
    final t = calculatePrayerTimes(
      date: date,
      latitude: 41.0082,
      longitude: 28.9784,
      utcOffsetHours: 3,
      method: Methods.diyanet,
    );
    expectTimes(t, {
      Prayer.fajr: '6:44',
      Prayer.sunrise: '8:17',
      Prayer.dhuhr: '13:06',
      Prayer.asr: '15:24',
      Prayer.maghrib: '17:45',
      Prayer.isha: '19:11',
    }, toleranceMinutes: 1);
  });

  test('Maarrat Misrin MWL + precaution = owner-verified times', () {
    final t = calculatePrayerTimes(
      date: date,
      latitude: 35.976,
      longitude: 36.676,
      utcOffsetHours: 3,
      method: Methods.mwl,
      adjustments: const {Prayer.dhuhr: 1, Prayer.maghrib: 2},
    );
    expectTimes(t, {
      Prayer.fajr: '6:06',
      Prayer.sunrise: '7:38',
      Prayer.dhuhr: '12:31',
      Prayer.asr: '15:04',
      Prayer.maghrib: '17:23',
      Prayer.isha: '18:48',
    });
  });

  test('Hanafi Asr is later than majority Asr', () {
    PrayerTimes calc(AsrMadhab m) => calculatePrayerTimes(
      date: date,
      latitude: 35.976,
      longitude: 36.676,
      utcOffsetHours: 3,
      method: Methods.mwl,
      madhab: m,
    );
    expect(
      calc(
        AsrMadhab.hanafi,
      )[Prayer.asr].isAfter(calc(AsrMadhab.majority)[Prayer.asr]),
      isTrue,
    );
  });

  test('Umm al-Qura Ramadan Isha = Maghrib + 120', () {
    final t = calculatePrayerTimes(
      date: date,
      latitude: 21.4225,
      longitude: 39.8262,
      utcOffsetHours: 3,
      method: Methods.ummAlQura,
      isRamadan: true,
    );
    expect(t[Prayer.isha].difference(t[Prayer.maghrib]).inMinutes, 120);
  });

  test('high latitude summer never crashes, times ordered', () {
    final t = calculatePrayerTimes(
      date: DateTime(2026, 6, 21),
      latitude: 64.1466, // Reykjavik
      longitude: -21.9426,
      utcOffsetHours: 0,
      method: Methods.mwl,
    );
    for (final p in Prayer.values) {
      expect(t[p].year, 2026, reason: p.name);
    }
    expect(t[Prayer.fajr].isBefore(t[Prayer.sunrise]), isTrue);
    expect(t[Prayer.isha].isAfter(t[Prayer.maghrib]), isTrue);
  });

  test('country auto-selection', () {
    expect(Methods.forCountry('SY'), Methods.mwl);
    expect(Methods.forCountry('LB'), Methods.mwl);
    expect(Methods.forCountry('EG'), Methods.egyptian);
    expect(Methods.forCountry('SA'), Methods.ummAlQura);
    expect(Methods.forCountry('AE'), Methods.dubai);
    expect(Methods.forCountry('QA'), Methods.qatar);
    expect(Methods.forCountry('KW'), Methods.kuwait);
    expect(Methods.forCountry('OM'), Methods.gulf);
    expect(Methods.forCountry('JO'), Methods.jordan);
    expect(Methods.forCountry('PS'), Methods.jordan);
    expect(Methods.forCountry('MA'), Methods.morocco);
    expect(Methods.forCountry('TR'), Methods.diyanet);
    expect(Methods.forCountry('ID'), Methods.kemenag);
    expect(Methods.forCountry('MY'), Methods.jakim);
    expect(Methods.forCountry('US'), Methods.isna);
    expect(Methods.forCountry('PK'), Methods.karachi);
    expect(Methods.forCountry('DE'), Methods.mwl);
    expect(Methods.forCountry(null), Methods.mwl);
  });

  test('qibla from Maarrat Misrin ~168 degrees', () {
    final q = qiblaFrom(35.976, 36.676);
    expect(q.bearingDegrees, inInclusiveRange(165, 171));
    expect(q.distanceKm, inInclusiveRange(1550, 1750));
  });

  test('hijri conversion sanity (2026-12-18)', () {
    final h = hijriFromGregorian(date);
    expect(h.year, 1448);
    expect(h.month, inInclusiveRange(1, 12));
    expect(h.day, inInclusiveRange(1, 30));
  });
}
