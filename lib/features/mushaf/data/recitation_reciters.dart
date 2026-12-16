import 'package:flutter/foundation.dart';

/// One reciter the app can play.
///
/// The list is **bundled**, not fetched: it is twelve names, and a recitation
/// must be reachable even when the catalog end is not. Each one is played from
/// the recitation service's own per-surah audio (see [RecitationSource]); the
/// app rehosts nothing.
///
/// [wordTimings] is measured, not assumed: with it the player highlights the
/// word being recited, without it the whole ayah (the reciter who carries only
/// verse timings is a real case, not a theoretical one).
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

/// The reciters the app offers, best-known first.
const List<Reciter> kReciters = <Reciter>[
  Reciter(id: 7, name: 'مشاري راشد العفاسي'),
  Reciter(id: 3, name: 'عبد الرحمن السديس'),
  Reciter(id: 2, name: 'عبد الباسط عبد الصمد', style: 'مرتل'),
  Reciter(id: 1, name: 'عبد الباسط عبد الصمد', style: 'مجوّد'),
  Reciter(id: 4, name: 'أبو بكر الشاطري'),
  Reciter(id: 5, name: 'هاني الرفاعي'),
  Reciter(id: 6, name: 'محمود خليل الحصري', style: 'مرتل'),
  Reciter(id: 12, name: 'محمود خليل الحصري', style: 'المعلّم'),
  Reciter(id: 9, name: 'محمد صديق المنشاوي', style: 'مرتل'),
  Reciter(id: 8, name: 'محمد صديق المنشاوي', style: 'مجوّد'),
  Reciter(id: 10, name: 'سعود الشريم'),
  Reciter(id: 11, name: 'عبد المحسن القاسم', wordTimings: false),
];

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
