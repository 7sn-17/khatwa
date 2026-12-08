# quran_data (vendored, not our code)

Local Quran data for Khatwa's mushaf reader:

- the Uthmani `qcfData` glyph strings (one glyph per word),
- the 604-page surah/ayah ranges,
- the surah metadata (Arabic name, ayah count).

Copied from [`qcf_quran`](https://github.com/m4hmoud-atef/qcf_quran) 0.0.5
(MIT — see `LICENSE`). Only its data files are kept; its rendering widgets and
its WOFF fonts are **not** used, because Flutter cannot render WOFF on Android.
The page fonts are TTF QCF fonts fetched by `tool/fetch_mushaf_assets.sh`.

The Quran text is Tanzil/Uthmani, used verbatim. The QCF fonts belong to the
King Fahd Complex and are never modified (PRD Appendix A.7).