import 'package:khatwa/l10n/app_localizations.dart';

/// The family of the Quranic naskh the app bundles for print-set Arabic.
///
/// A surah's name on a page, and the band's cartouche, are **print**, not
/// interface copy: they are set in Amiri (OFL, bundled) the way a mushaf sets
/// them, while everything the member taps stays in the app's own face.
const String kQuranicFace = 'Amiri';

/// The 114 surah names, in mushaf order, in the app's own language.
///
/// Names are the one part of the mushaf metadata that is *display*, so they
/// live with every other string in `lib/l10n/*.arb` — the app stays ready for
/// English — while the navigation numbers (start page, ayah count) live in
/// `data/mushaf_metadata.dart`. Both lists are in mushaf order, so index
/// `surah - 1` is always the same surah.
List<String> mushafSurahNames(AppLocalizations l10n) => <String>[
  l10n.firstSurahLabel,
  l10n.mushafAlbqra,
  l10n.mushafAlAmran,
  l10n.mushafAlnsa,
  l10n.mushafAlmayda,
  l10n.mushafAlanaam,
  l10n.mushafAlaaraf,
  l10n.mushafAlanfal,
  l10n.mushafAltwba,
  l10n.mushafYwns,
  l10n.mushafHwd,
  l10n.mushafYwsf,
  l10n.mushafAlrad,
  l10n.mushafAbrahym,
  l10n.mushafAlhjr,
  l10n.mushafAlnhl,
  l10n.mushafAlasra,
  l10n.mushafAlkhf,
  l10n.mushafMrym,
  l10n.mushafTh,
  l10n.mushafAlanbya,
  l10n.mushafAlhj,
  l10n.mushafAlmwmnwn,
  l10n.mushafAlnwr,
  l10n.mushafAlfrqan,
  l10n.mushafAlshara,
  l10n.mushafAlnml,
  l10n.mushafAlqss,
  l10n.mushafAlankbwt,
  l10n.mushafAlrwm,
  l10n.mushafLqman,
  l10n.mushafAlsjda,
  l10n.mushafAlahzab,
  l10n.mushafSba,
  l10n.mushafFatr,
  l10n.mushafYs,
  l10n.mushafAlsafat,
  l10n.mushafS,
  l10n.mushafAlzmr,
  l10n.mushafGhafr,
  l10n.mushafFslt,
  l10n.mushafAlshwra,
  l10n.mushafAlzkhrf,
  l10n.mushafAldkhan,
  l10n.mushafAljathya,
  l10n.mushafAlahqaf,
  l10n.mushafMhmd,
  l10n.mushafAlfth,
  l10n.mushafAlhjrat,
  l10n.mushafQ,
  l10n.mushafAldharyat,
  l10n.mushafAltwr,
  l10n.mushafAlnjm,
  l10n.mushafAlqmr,
  l10n.mushafAlrhmn,
  l10n.mushafAlwaqaa,
  l10n.mushafAlhdyd,
  l10n.mushafAlmjadla,
  l10n.mushafAlhshr,
  l10n.mushafAlmmthna,
  l10n.mushafAlsf,
  l10n.friday,
  l10n.mushafAlmnafqwn,
  l10n.mushafAltghabn,
  l10n.mushafAltlaq,
  l10n.mushafAlthrym,
  l10n.mushafAlmlk,
  l10n.mushafAlqlm,
  l10n.mushafAlhaqa,
  l10n.mushafAlmaarj,
  l10n.mushafNwh,
  l10n.mushafAljn,
  l10n.mushafAlmzml,
  l10n.mushafAlmdthr,
  l10n.mushafAlqyama,
  l10n.mushafAlansan,
  l10n.mushafAlmrslat,
  l10n.mushafAlnba,
  l10n.mushafAlnazaat,
  l10n.mushafAbs,
  l10n.mushafAltkwyr,
  l10n.mushafAlanftar,
  l10n.mushafAlmtffyn,
  l10n.mushafAlanshqaq,
  l10n.mushafAlbrwj,
  l10n.mushafAltarq,
  l10n.mushafAlaala,
  l10n.mushafAlghashya,
  l10n.mushafAlfjr,
  l10n.mushafAlbld,
  l10n.mushafAlshms,
  l10n.mushafAllyl,
  l10n.mushafAldha,
  l10n.mushafAlshrh,
  l10n.mushafAltyn,
  l10n.mushafAlalq,
  l10n.mushafAlqdr,
  l10n.mushafAlbyna,
  l10n.mushafAlzlzla,
  l10n.mushafAlaadyat,
  l10n.mushafAlqaraa,
  l10n.mushafAltkathr,
  l10n.mushafAlasr,
  l10n.mushafAlhmza,
  l10n.mushafAlfyl,
  l10n.mushafQrysh,
  l10n.mushafAlmaawn,
  l10n.mushafAlkwthr,
  l10n.mushafAlkafrwn,
  l10n.mushafAlnsr,
  l10n.mushafAlmsd,
  l10n.mushafAlakhlas,
  l10n.mushafAlflq,
  l10n.lastSurahLabel,
];

/// The Arabic-Indic digits, as a printed mushaf writes them.
const String _arabicNumerals = '٠١٢٣٤٥٦٧٨٩';

/// [value] in the digits of a printed page (`604` → `٦٠٤`).
///
/// Used **only inside the mushaf's own page** — the page number and the juz in
/// its frame — because that is print, not interface. Every other number in the
/// app (a reference, a count, a page in the chrome) keeps the Latin digits the
/// rest of the app uses.
String arabicDigits(int value) {
  final buffer = StringBuffer();
  for (final rune in value.toString().runes) {
    final digit = rune - 0x30;
    buffer.write(
      digit >= 0 && digit <= 9
          ? _arabicNumerals[digit]
          : String.fromCharCode(rune),
    );
  }
  return buffer.toString();
}
