# quran_data (vendored, not our code)

Local Quran data for Khatwa's mushaf reader:

- the Uthmani `qcfData` glyph strings (one glyph per word),
- the 604-page surah/ayah ranges,
- the surah metadata (Arabic name, ayah count).

Copied from the reference project's `quran-1.2.2` package
(<https://github.com/Epic-Apps-Hub/flutter-quran-app/tree/main/quran-1.2.2>),
a modified copy of [`aqeelshamz/quran`](https://github.com/aqeelshamz/quran) —
Apache 2.0, see `LICENSE`. This is the exact data the reference renderer was
built for: its `qcfData` maps to the KFGQPC **QCF2** TTF page fonts fetched by
`tool/fetch_mushaf_assets.sh`.

> The QCF4 data set (`qcf_quran`) is deliberately not used: it inserts forced
> line breaks (`\n`) and is missing one glyph in 8 verses (10:1, 11:1, 12:1,
> 14:1, 15:1, …), so it does not match the QCF2 fonts.

The Quran text is Tanzil/Uthmani, used verbatim — <https://tanzil.net>. The QCF
fonts belong to the King Fahd Complex and are never modified (PRD Appendix A.7).