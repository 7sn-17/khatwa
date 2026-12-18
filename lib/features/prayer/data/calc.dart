/// Pure-Dart astronomical prayer-time calculation engine.
///
/// Standard solar-position equations (Meeus / PrayTimes formulation):
/// Julian day -> sun declination + equation of time -> hour angles.
/// No network, no plugins. Verified against Aladhan references in
/// test/calc_test.dart (Makkah, Cairo exact; Istanbul within 1 minute;
/// Maarrat Misrin owner-verified).
library;

import 'dart:math' as math;

enum Prayer { fajr, sunrise, dhuhr, asr, maghrib, isha }

extension PrayerAr on Prayer {
  String get arabic => switch (this) {
    Prayer.fajr => 'الفجر',
    Prayer.sunrise => 'الشروق',
    Prayer.dhuhr => 'الظهر',
    Prayer.asr => 'العصر',
    Prayer.maghrib => 'المغرب',
    Prayer.isha => 'العشاء',
  };
}

/// The five obligatory prayers (tracking / adhan), in order.
const List<Prayer> obligatoryPrayers = [
  Prayer.fajr,
  Prayer.dhuhr,
  Prayer.asr,
  Prayer.maghrib,
  Prayer.isha,
];

enum AsrMadhab { majority, hanafi }

extension AsrMadhabAr on AsrMadhab {
  String get arabic => this == AsrMadhab.majority ? 'الجمهور' : 'الحنفي';
  int get shadowFactor => this == AsrMadhab.majority ? 1 : 2;
}

enum HighLatitudeRule { angleBased, oneSeventh, middleOfNight }

extension HighLatitudeRuleAr on HighLatitudeRule {
  String get arabic => switch (this) {
    HighLatitudeRule.angleBased => 'حسب الزاوية',
    HighLatitudeRule.oneSeventh => 'سُبع الليل',
    HighLatitudeRule.middleOfNight => 'منتصف الليل',
  };
}

/// A calculation method: Fajr/Isha twilight angles, or a fixed Isha
/// interval after Maghrib, optional Maghrib angle (Tehran), and official
/// precaution-minute offsets baked into the method (editable by the user
/// on top via per-prayer adjustments).
class CalculationMethod {
  const CalculationMethod({
    required this.id,
    required this.arabicName,
    required this.fajrAngle,
    this.ishaAngle,
    this.ishaIntervalMinutes,
    this.ishaIntervalRamadanMinutes,
    this.maghribAngle,
    this.offsets = const {},
  }) : assert(
         ishaAngle != null || ishaIntervalMinutes != null,
         'Provide an Isha angle or a fixed Isha interval.',
       );

  final String id;
  final String arabicName;
  final double fajrAngle;
  final double? ishaAngle;
  final int? ishaIntervalMinutes;
  final int? ishaIntervalRamadanMinutes;
  final double? maghribAngle;

  /// Official precaution minutes per prayer (e.g. Diyanet tune offsets).
  final Map<Prayer, int> offsets;
}

class Methods {
  Methods._();

  static const mwl = CalculationMethod(
    id: 'mwl',
    arabicName: 'رابطة العالم الإسلامي',
    fajrAngle: 18,
    ishaAngle: 17,
  );
  static const egyptian = CalculationMethod(
    id: 'egyptian',
    arabicName: 'الهيئة المصرية العامة للمساحة',
    fajrAngle: 19.5,
    ishaAngle: 17.5,
  );
  static const ummAlQura = CalculationMethod(
    id: 'umm_al_qura',
    arabicName: 'أم القرى — مكة المكرمة',
    fajrAngle: 18.5,
    ishaIntervalMinutes: 90,
    ishaIntervalRamadanMinutes: 120,
  );
  static const isna = CalculationMethod(
    id: 'isna',
    arabicName: 'أمريكا الشمالية ISNA',
    fajrAngle: 15,
    ishaAngle: 15,
  );
  static const karachi = CalculationMethod(
    id: 'karachi',
    arabicName: 'جامعة العلوم الإسلامية — كراتشي',
    fajrAngle: 18,
    ishaAngle: 18,
  );
  static const dubai = CalculationMethod(
    id: 'dubai',
    arabicName: 'الإمارات — دبي',
    fajrAngle: 18.2,
    ishaAngle: 18.2,
    offsets: {
      Prayer.sunrise: -3,
      Prayer.dhuhr: 3,
      Prayer.asr: 3,
      Prayer.maghrib: 3,
    },
  );
  static const qatar = CalculationMethod(
    id: 'qatar',
    arabicName: 'قطر',
    fajrAngle: 18,
    ishaIntervalMinutes: 90,
  );
  static const kuwait = CalculationMethod(
    id: 'kuwait',
    arabicName: 'الكويت',
    fajrAngle: 18,
    ishaAngle: 17.5,
  );
  static const gulf = CalculationMethod(
    id: 'gulf',
    arabicName: 'الخليج — البحرين وعُمان',
    fajrAngle: 19.5,
    ishaIntervalMinutes: 90,
  );
  static const jordan = CalculationMethod(
    id: 'jordan',
    arabicName: 'الأردن وفلسطين',
    fajrAngle: 18,
    ishaAngle: 18,
    offsets: {
      Prayer.fajr: 1,
      Prayer.sunrise: -1,
      Prayer.dhuhr: 1,
      Prayer.maghrib: 1,
    },
  );
  static const morocco = CalculationMethod(
    id: 'morocco',
    arabicName: 'المغرب',
    fajrAngle: 19,
    ishaAngle: 17,
    offsets: {
      Prayer.fajr: 1,
      Prayer.sunrise: -2,
      Prayer.dhuhr: 2,
      Prayer.asr: 2,
      Prayer.maghrib: 2,
      Prayer.isha: 2,
    },
  );
  static const algeria = CalculationMethod(
    id: 'algeria',
    arabicName: 'الجزائر',
    fajrAngle: 18,
    ishaAngle: 17,
  );
  static const tunisia = CalculationMethod(
    id: 'tunisia',
    arabicName: 'تونس',
    fajrAngle: 18,
    ishaAngle: 18,
  );
  // Diyanet official tune offsets (as published via Aladhan method 13):
  // sunrise -7, dhuhr +5, asr +4, maghrib +6.
  static const diyanet = CalculationMethod(
    id: 'diyanet',
    arabicName: 'تركيا — الشؤون الدينية',
    fajrAngle: 18,
    ishaAngle: 17,
    offsets: {
      Prayer.sunrise: -7,
      Prayer.dhuhr: 5,
      Prayer.asr: 4,
      Prayer.maghrib: 6,
    },
  );
  static const kemenag = CalculationMethod(
    id: 'kemenag',
    arabicName: 'إندونيسيا',
    fajrAngle: 20,
    ishaAngle: 18,
  );
  static const jakim = CalculationMethod(
    id: 'jakim',
    arabicName: 'ماليزيا JAKIM',
    fajrAngle: 20,
    ishaAngle: 18,
  );
  static const france = CalculationMethod(
    id: 'france',
    arabicName: 'فرنسا',
    fajrAngle: 12,
    ishaAngle: 12,
  );
  static const singapore = CalculationMethod(
    id: 'singapore',
    arabicName: 'سنغافورة',
    fajrAngle: 20,
    ishaAngle: 18,
  );
  static const russia = CalculationMethod(
    id: 'russia',
    arabicName: 'روسيا',
    fajrAngle: 16,
    ishaAngle: 15,
  );
  static const portugal = CalculationMethod(
    id: 'portugal',
    arabicName: 'البرتغال',
    fajrAngle: 18,
    ishaIntervalMinutes: 77,
  );
  static const tehran = CalculationMethod(
    id: 'tehran',
    arabicName: 'طهران',
    fajrAngle: 17.7,
    ishaAngle: 14,
    maghribAngle: 4.5,
  );

  static const List<CalculationMethod> all = [
    mwl,
    egyptian,
    ummAlQura,
    isna,
    karachi,
    dubai,
    qatar,
    kuwait,
    gulf,
    jordan,
    morocco,
    algeria,
    tunisia,
    diyanet,
    kemenag,
    jakim,
    france,
    singapore,
    russia,
    portugal,
    tehran,
  ];

  static CalculationMethod byId(String id) =>
      all.firstWhere((m) => m.id == id, orElse: () => mwl);

  /// Custom angles chosen by the user.
  static CalculationMethod custom(double fajrAngle, double ishaAngle) =>
      CalculationMethod(
        id: 'custom',
        arabicName: 'زوايا مخصصة',
        fajrAngle: fajrAngle,
        ishaAngle: ishaAngle,
      );

  /// Correct default method per country (ISO 3166-1 alpha-2).
  /// Syria/Lebanon = MWL (owner-verified against his trusted app).
  static CalculationMethod forCountry(String? isoCode) {
    switch (isoCode?.toUpperCase()) {
      case 'SY':
      case 'LB':
      case 'IQ':
      case 'MR':
      case 'SO':
      case 'DJ':
      case 'KM':
        return mwl;
      case 'EG':
      case 'LY':
      case 'SD':
        return egyptian;
      case 'SA':
      case 'YE':
        return ummAlQura;
      case 'AE':
        return dubai;
      case 'QA':
        return qatar;
      case 'KW':
        return kuwait;
      case 'BH':
      case 'OM':
        return gulf;
      case 'JO':
      case 'PS':
        return jordan;
      case 'MA':
        return morocco;
      case 'DZ':
        return algeria;
      case 'TN':
        return tunisia;
      case 'TR':
        return diyanet;
      case 'ID':
        return kemenag;
      case 'MY':
        return jakim;
      case 'US':
      case 'CA':
      case 'MX':
        return isna;
      case 'PK':
      case 'IN':
      case 'BD':
      case 'AF':
        return karachi;
      case 'FR':
        return france;
      case 'SG':
        return singapore;
      case 'RU':
        return russia;
      case 'PT':
        return portugal;
      case 'IR':
        return tehran;
      default:
        return mwl; // Europe and everywhere else.
    }
  }
}

class PrayerTimes {
  const PrayerTimes(this.date, this.times);
  final DateTime date; // local calendar date the times belong to
  final Map<Prayer, DateTime> times;

  DateTime operator [](Prayer p) => times[p]!;

  /// Next prayer strictly after [now] within this day, or null.
  Prayer? nextAfter(DateTime now) {
    for (final p in Prayer.values) {
      if (times[p]!.isAfter(now)) return p;
    }
    return null;
  }
}

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;
double _fix360(double a) => a - 360 * (a / 360).floorToDouble();
double _fix24(double a) => a - 24 * (a / 24).floorToDouble();

double _julianDay(int year, int month, int day) {
  var y = year;
  var m = month;
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = y ~/ 100;
  final b = 2 - a + a ~/ 4;
  return (365.25 * (y + 4716)).floorToDouble() +
      (30.6001 * (m + 1)).floorToDouble() +
      day +
      b -
      1524.5;
}

/// Sun declination (degrees) and equation of time (hours) at [jd].
({double declination, double equationOfTime}) _sunPosition(double jd) {
  final d = jd - 2451545.0;
  final g = _rad(_fix360(357.529 + 0.98560028 * d));
  final q = _fix360(280.459 + 0.98564736 * d);
  final l = _rad(_fix360(q + 1.915 * math.sin(g) + 0.020 * math.sin(2 * g)));
  final e = _rad(23.439 - 0.00000036 * d);
  var ra = _deg(math.atan2(math.cos(e) * math.sin(l), math.cos(l))) / 15;
  ra = _fix24(ra);
  final decl = _deg(math.asin(math.sin(e) * math.sin(l)));
  var eqt = q / 15 - ra;
  if (eqt > 12) eqt -= 24;
  if (eqt < -12) eqt += 24;
  return (declination: decl, equationOfTime: eqt);
}

/// Calculates prayer times for one local date.
///
/// [utcOffsetHours] is the local offset from UTC for that date. The caller
/// resolves the DST-correct value with the `timezone` package for the selected
/// city's IANA zone (see `time_zone.dart` and `PrayerController.offsetFor`).
/// [adjustments] are user per-prayer minute offsets added on top of the
/// method's official precaution offsets. [isRamadan] switches Umm al-Qura
/// Isha to 120 minutes after Maghrib.
PrayerTimes calculatePrayerTimes({
  required DateTime date,
  required double latitude,
  required double longitude,
  required double utcOffsetHours,
  required CalculationMethod method,
  AsrMadhab madhab = AsrMadhab.majority,
  Map<Prayer, int> adjustments = const {},
  HighLatitudeRule highLatitudeRule = HighLatitudeRule.angleBased,
  bool isRamadan = false,
}) {
  final jd = _julianDay(date.year, date.month, date.day) - longitude / 360;

  double midDay(double t) =>
      _fix24(12 - _sunPosition(jd + t / 24).equationOfTime);

  double? angleTime(double angle, double t, int direction) {
    final decl = _sunPosition(jd + t / 24).declination;
    final cosH =
        (-math.sin(_rad(angle)) -
            math.sin(_rad(decl)) * math.sin(_rad(latitude))) /
        (math.cos(_rad(decl)) * math.cos(_rad(latitude)));
    if (cosH < -1 || cosH > 1) return null; // sun never reaches angle
    final h = _deg(math.acos(cosH)) / 15;
    return midDay(t) + direction * h;
  }

  double? asrTime(double t) {
    final decl = _sunPosition(jd + t / 24).declination;
    final angle = -_deg(
      math.atan(
        1 / (madhab.shadowFactor + math.tan(_rad((latitude - decl).abs()))),
      ),
    );
    return angleTime(angle, t, 1);
  }

  // Initial guesses, refined by iteration (PrayTimes approach).
  var fajr = 5.0;
  var sunrise = 6.0;
  var dhuhr = 12.0;
  var asr = 13.0;
  var maghrib = 18.0;
  var isha = 18.0;
  double? fajrRaw;
  double? ishaRaw;
  for (var i = 0; i < 3; i++) {
    fajrRaw = angleTime(method.fajrAngle, fajr, -1);
    if (fajrRaw != null) fajr = fajrRaw;
    sunrise = angleTime(0.833, sunrise, -1) ?? sunrise;
    dhuhr = midDay(dhuhr);
    asr = asrTime(asr) ?? asr;
    maghrib = angleTime(method.maghribAngle ?? 0.833, maghrib, 1) ?? maghrib;
    if (method.ishaIntervalMinutes != null) {
      final interval = (isRamadan && method.ishaIntervalRamadanMinutes != null)
          ? method.ishaIntervalRamadanMinutes!
          : method.ishaIntervalMinutes!;
      isha = maghrib + interval / 60;
      ishaRaw = isha;
    } else {
      ishaRaw = angleTime(method.ishaAngle!, isha, 1);
      if (ishaRaw != null) isha = ishaRaw;
    }
  }

  // High-latitude fallback: portion of the night.
  final night = _fix24(sunrise - maghrib); // sunset -> sunrise duration
  double portion(double angle) => switch (highLatitudeRule) {
    HighLatitudeRule.angleBased => angle / 60 * night,
    HighLatitudeRule.oneSeventh => night / 7,
    HighLatitudeRule.middleOfNight => night / 2,
  };
  if (fajrRaw == null || _fix24(sunrise - fajr) > portion(method.fajrAngle)) {
    fajr = sunrise - portion(method.fajrAngle);
  }
  if (method.ishaIntervalMinutes == null &&
      (ishaRaw == null ||
          _fix24(isha - maghrib) > portion(method.ishaAngle!))) {
    isha = maghrib + portion(method.ishaAngle!);
  }

  final shift = utcOffsetHours - longitude / 15;
  DateTime toLocal(Prayer p, double hours) {
    final totalMinutes =
        ((hours + shift) * 60).round() +
        (method.offsets[p] ?? 0) +
        (adjustments[p] ?? 0);
    return DateTime(
      date.year,
      date.month,
      date.day,
    ).add(Duration(minutes: totalMinutes));
  }

  return PrayerTimes(DateTime(date.year, date.month, date.day), {
    Prayer.fajr: toLocal(Prayer.fajr, fajr),
    Prayer.sunrise: toLocal(Prayer.sunrise, sunrise),
    Prayer.dhuhr: toLocal(Prayer.dhuhr, dhuhr),
    Prayer.asr: toLocal(Prayer.asr, asr),
    Prayer.maghrib: toLocal(Prayer.maghrib, maghrib),
    Prayer.isha: toLocal(Prayer.isha, isha),
  });
}

/// Qibla bearing in degrees clockwise from true north, and great-circle
/// distance to the Kaaba (21.4225, 39.8262) in kilometres.
({double bearingDegrees, double distanceKm}) qiblaFrom(
  double latitude,
  double longitude,
) {
  const kaabaLat = 21.4225;
  const kaabaLon = 39.8262;
  final dLon = _rad(kaabaLon - longitude);
  final lat1 = _rad(latitude);
  final lat2 = _rad(kaabaLat);
  final y = math.sin(dLon);
  final x = math.cos(lat1) * math.tan(lat2) - math.sin(lat1) * math.cos(dLon);
  final bearing = _fix360(_deg(math.atan2(y, x)));
  final hav =
      math.pow(math.sin((lat2 - lat1) / 2), 2) +
      math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLon / 2), 2);
  final distance = 6371 * 2 * math.asin(math.min(1, math.sqrt(hav)));
  return (bearingDegrees: bearing, distanceKm: distance);
}

/// Tabular (Kuwaiti) Hijri date. May differ by one day from Umm al-Qura
/// sighting-based calendars; it is the feature's offline fallback and the only
/// conversion used unless a sighting-based calendar is added later.
({int year, int month, int day}) hijriFromGregorian(DateTime date) {
  var jd = _julianDay(date.year, date.month, date.day).floor() + 1;
  // Julian day number -> Islamic (tabular) conversion.
  jd = jd - 1948440 + 10632;
  final n = (jd - 1) ~/ 10631;
  jd = jd - 10631 * n + 354;
  final j =
      ((10985 - jd) ~/ 5316) * ((50 * jd) ~/ 17719) +
      (jd ~/ 5670) * ((43 * jd) ~/ 15238);
  jd =
      jd -
      ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) -
      (j ~/ 16) * ((15238 * j) ~/ 43) +
      29;
  final month = (24 * jd) ~/ 709;
  final day = jd - (709 * month) ~/ 24;
  final year = 30 * n + j - 30;
  return (year: year, month: month, day: day);
}

const List<String> hijriMonthNames = [
  'محرم',
  'صفر',
  'ربيع الأول',
  'ربيع الآخر',
  'جمادى الأولى',
  'جمادى الآخرة',
  'رجب',
  'شعبان',
  'رمضان',
  'شوال',
  'ذو القعدة',
  'ذو الحجة',
];

bool isRamadanDate(DateTime date) => hijriFromGregorian(date).month == 9;
