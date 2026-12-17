import 'package:flutter/foundation.dart';

/// One reciter the app can play.
///
/// The list is **bundled**, not fetched: a recitation must be reachable even
/// when the catalog end is not. Each one is played from the recitation
/// service's own per-surah audio (see `RecitationSource`); the app rehosts
/// nothing.
///
/// [wordTimings] is **measured, not assumed** (owner, 2026-12-16c: “as many as
/// the source properly supports, verified per reciter”). Every entry below was
/// checked against the source itself, chapter by chapter: the reciters in
/// [kWordReciters] carry a window for **every word** of every surah, so the
/// highlight follows the voice word by word, and the ones in [kAyahReciters]
/// carry the ayah's own window only, so the whole ayah is marked while it is
/// recited — never an invented word. Names are the source's own catalogue
/// spellings, corrected only where it plainly misspells a name.
@immutable
class Reciter {
  /// Creates a reciter.
  const Reciter({
    required this.id,
    required this.name,
    this.style,
    this.wordTimings = true,
  });

  /// The recitation id the source addresses this reciter by.
  final int id;

  /// The reciter's name, in Arabic, as it is spoken.
  final String name;

  /// The reading's style — «مرتل», «مجوّد», «المعلّم» — or null.
  final String? style;

  /// Whether the source carries word-by-word timings for this reciter.
  final bool wordTimings;

  /// The name with its style, for a list or a bar.
  String get label => style == null ? name : '$name · $style';

  /// Whether two entries are the same reciter.
  @override
  bool operator ==(Object other) => other is Reciter && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The reciters whose recitation the source timestamps **word by word**.
///
/// The best experience the app can offer: the page's mark moves with the
/// spoken word. Fifteen of them, measured — every one carries a window for
/// every word of every surah.
const List<Reciter> kWordReciters = <Reciter>[
  Reciter(id: 7, name: 'مشاري راشد العفاسي'),
  Reciter(id: 3, name: 'عبد الرحمن السديس'),
  Reciter(id: 2, name: 'عبد الباسط عبد الصمد', style: 'مرتل'),
  Reciter(id: 1, name: 'عبد الباسط عبد الصمد', style: 'مجوّد'),
  Reciter(id: 4, name: 'أبو بكر الشاطري'),
  Reciter(id: 5, name: 'هاني الرفاعي'),
  Reciter(id: 6, name: 'محمود خليل الحصري', style: 'مرتل'),
  Reciter(id: 12, name: 'محمود خليل الحصري', style: 'المعلّم'),
  Reciter(id: 9, name: 'محمد صديق المنشاوي', style: 'مرتل'),
  Reciter(id: 10, name: 'سعود الشريم'),
  Reciter(id: 97, name: 'ياسر الدوسري'),
  Reciter(id: 161, name: 'خليفة الطنيجي'),
  Reciter(id: 170, name: 'خالد الجليل'),
  Reciter(id: 172, name: 'هادي توري'),
  Reciter(id: 168, name: 'محمد صديق المنشاوي', style: 'تعليم الأطفال'),
];

/// The reciters the source timestamps **ayah by ayah**.
///
/// The mark then holds the whole ayah while the voice is inside it, which is
/// the honest answer — a word is never invented from a pace. Every one of them
/// carries the ayah's own window for every surah.
const List<Reciter> kAyahReciters = <Reciter>[
  Reciter(id: 11, name: 'عبد المحسن القاسم', wordTimings: false),
  Reciter(id: 13, name: 'سعد الغامدي', wordTimings: false),
  Reciter(id: 14, name: 'فارس عباد', wordTimings: false),
  Reciter(id: 17, name: 'سهل ياسين', wordTimings: false),
  Reciter(id: 18, name: 'صلاح بوخاطر', wordTimings: false),
  Reciter(id: 19, name: 'أحمد بن علي العجمي', wordTimings: false),
  Reciter(id: 43, name: 'صلاح البدير', wordTimings: false),
  Reciter(id: 44, name: 'عزيز عليلى', wordTimings: false),
  Reciter(id: 88, name: 'مصطفى إسماعيل', wordTimings: false),
  Reciter(id: 91, name: 'محمد الطبلاوي', wordTimings: false),
  Reciter(id: 104, name: 'ناصر القطامي', wordTimings: false),
  Reciter(id: 124, name: 'عبد الله المطرود', wordTimings: false),
  Reciter(id: 126, name: 'أحمد نعينع', wordTimings: false),
  Reciter(id: 127, name: 'أكرم العلاقمي', wordTimings: false),
  Reciter(id: 128, name: 'علي حجاج السويسي', wordTimings: false),
  Reciter(id: 129, name: 'محمود علي البنا', wordTimings: false),
  Reciter(id: 158, name: 'عبد الله علي جابر', wordTimings: false),
  Reciter(id: 159, name: 'ماهر المعيقلي', wordTimings: false),
  Reciter(id: 160, name: 'بندر بليلة', wordTimings: false),
  Reciter(id: 162, name: 'عبد الله عواد الجهني', wordTimings: false),
  Reciter(id: 163, name: 'عبد الله بصفر', wordTimings: false),
  Reciter(id: 169, name: 'محمد جبريل', wordTimings: false),
];

/// Every reciter the app offers, the word-by-word ones first.
const List<Reciter> kReciters = <Reciter>[...kWordReciters, ...kAyahReciters];

/// The reciter the player starts on when the member has chosen none.
const int kDefaultReciterId = 7;

/// The reciter with [id], or the default when the id is unknown.
///
/// A stored choice that no longer exists must never leave the player with no
/// reciter at all.
Reciter reciterById(int? id) {
  for (final reciter in kReciters) {
    if (reciter.id == id) return reciter;
  }
  return kReciters.firstWhere((reciter) => reciter.id == kDefaultReciterId);
}

/// The reciters whose [Reciter.name] or style contains [query].
///
/// An empty query answers with the whole list, so the sheet shows everything
/// until the member starts typing.
List<Reciter> searchReciters(String query) {
  final needle = query.trim();
  if (needle.isEmpty) return kReciters;
  final normalised = _normalise(needle);
  return <Reciter>[
    for (final reciter in kReciters)
      if (_normalise(reciter.label).contains(normalised)) reciter,
  ];
}

String _normalise(String value) => value
    .replaceAll('أ', 'ا')
    .replaceAll('إ', 'ا')
    .replaceAll('آ', 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(' ', '');
