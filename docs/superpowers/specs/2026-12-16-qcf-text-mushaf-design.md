# Khatwa — QCF text mushaf (replacing the PNG pages)

Date: 2026-12-16
Status: **proposed — awaiting owner approval**
Owner decisions locked in this document are marked **[owner]**; engineering
calls are marked **[call]**; anything still open is marked **[OPEN]**.

## 1. Intent and why

The reader today shows 604 downloaded PNG page images (~70 MB,
`maknon/Quran/pages-hafs/{page}.png`). A PNG page is opaque: no text to select,
copy, search, share as words, highlight per ayah, or sync audio to.

Replace the inner page viewer with the **original QCF method** — the one this app
was built on before Stage E: one font per printed page plus a per-word glyph
stream, so the page keeps the printed line and page breaks exactly. Everything
else about the reader stays.

## 2. Goals / non-goals / anti-goals

**Goals.** Every one of the 604 pages renders in the true Madinah script, exactly
as printed (15 lines; pages 1–2 are the two decorated 8-line openings), fullscreen
and borderless; text that can be selected, copied, shared, searched, and
highlighted per ayah; ayah-level and word-level recitation; tafsir; a page and
ayah bookmark. The reader's existing chrome and behaviour are preserved.

**Non-goals.** No change to the wird/points/streak logic. No new server tables,
jobs or realtime channels (the mushaf stays 100% local). No iOS work. No second
reader.

**Anti-goals.** A wrong or substitute font (tofu) ever being visible; a reflowed
page; a decorative diamond/square/line motif anywhere; any weak-internet wording;
a screen that waits on the full download before it can be read.

## 3. Constraints (from `AGENTS.md`)

- Trunk-based; a short-lived branch → PR → `main`; the owner approves merges.
- No Flutter/Android SDK in this checkout: CI is the only place `analyze`/`test`
  run; the SQL harness runs locally.
- The UI layer never touches Supabase; the mushaf feature stays free-tier and
  offline-first.
- Dependencies: added/upgraded only with a stated reason and a green Lockfile run;
  native additions need owner approval (they end OTA patching for that host).
- The single entry point `openMushafReader` stays the only way into a page.

## 4. Approaches considered

| | Approach | Verdict |
|---|---|---|
| **A** | Keep PNG pages, add a text layer beside them | Rejected — two sources of truth, no exact selection, doubles storage |
| **B** | QCF text with the fonts **bundled** in the APK | Rejected — ~203 MB of assets in every APK *and* every future APK/update |
| **C** | QCF text; layout **bundled** (it is tiny); **fonts downloaded** per page, silently, kept compressed on device | **Chosen** |

Within C, the print: **[owner]** QCF **V2 (1421H)** — the print the app originally
used and the one the Complex still sells; layout read as `code_v2`/`line_v2`.
Storage: **[owner]** compressed on device, inflated in memory per page — see §7.3
for the measured correction.

Delivery: **[owner]** the font pack is many small chunks served from free mirrors;
silent background download; resume after kill/restart/offline; SHA-256 per chunk;
atomic install after verification; priority wird → current page + neighbours →
the rest; no weak-internet indication. Stage order: **[call]** two stages (below).

## 5. What was verified (evidence, not assumption)

| Thing | Finding |
|---|---|
| Page grid | **604 pages; 15 lines each; pages 1–2 are 8 lines** (swept all 604 files; 0 errors). 9,046 lines total |
| Word data | 83,665 words/markers; **0 missing glyphs**; every page ends on a verse end (âyet-berkenar) |
| Layout source | Quran.com API v4, **no key**: `words=true`, `word_fields=…code_v2,line_v2,v2_page,text_uthmani,char_type_name,position`; group by **each word's own** `v2_page`/`line_v2` (the naive per-verse grouping mis-assigns ~56 straddling ayahs) |
| Non-word lines | 114 surah-header lines + 112 basmala lines = 226; a header can sit on the **last line of one page** and its basmala on the **first line of the next** (page 76:15 header, page 77:1 basmala) |
| Glyph agreement | Quran.com `code_v2` == the third-party layout datasets == the historical `third_party/quran_data` glyphs, byte-for-byte for 2:1 (`U+FC41 U+FC42`) and 2:2 (`U+FC43…`) |
| Fonts | 604 × `QCF2{page:03d}.ttf`, `github.com/m4hmoud-atef/flutter-quran-app` (formerly `Epic-Apps-Hub/…`), pinned `ee04103b170c0d638eb72a0b1314829d7dc347c0`, folder `assets/fonts/QCF2BSMLfonts/` |
| Mirror tiers (measured) | jsDelivr `200 font/ttf`, **serves gzip** (page 2: 101 KB on the wire); GitHub raw `206`, `accept-ranges: bytes` (**resumable**), no gzip; Statically `301→200`, ranges ok |
| Format | Flutter `FontLoader` accepts **TTF/OTF only**; WOFF2 renders tofu. KFGQPC licence forbids subsetting/converting |
| Font size (measured, 57 evenly-spread pages) | raw **≈203 MB**; **gzip ≈130 MB**; **Brotli ≈93 MB**. gzip ratio median 0.658 (page 2 is an outlier at 0.28) |
| Dart runtime | Dart 3.14 `dart:io` has **no** zstd/brotli codec; pure-Dart decoders exist (`brotli_fast`, `archive` zstd, …) |
| Tafsir | QuranEnc, no key, CORS open; **bundling permitted** (unmodified + publisher + QuranEnc + version). الميسر ≈2.4 MB text, المختصر ≈1.8 MB |
| Audio | mp3quran v4 gives **word-level timings with no key** (verified for 11 reciters); needs native plugins |
| Licence posture | QUL and the third-party layout repos say "all rights reserved" → **we generate our own layout pack** from the public API and attribute KFGQPC; fonts are shipped/downloaded **as-is** |

## 6. The design

### 6.1 Data model

Per page, an ordered list of **lines** (1..15, or 1..8 on pages 1–2). Each line has
a `type`:

- `text` — ordered words; each word = `{ location: "s:a:w", glyphs: "<code_v2>",
  text: "<uthmani>" }`; verse-end markers are their own entry;
- `surah-header` — `surah: N` (name resolved from the existing 114 l10n names);
- `basmala` — rendered with the basmala glyph font, not typed in a UI font.

Every page also carries a high-water flag so the reader can tell a page whose last
line is a header/basmala from one whose text fills all 15.

### 6.2 What is bundled vs downloaded

- **Bundled in the APK:** the layout pack — one JSON per page (~3 MB raw, ~0.8 MB
  gzip) plus a manifest (`pack version`, per-file SHA-256, byte sizes). Small
  enough that the *text* never waits on a download; only a **font** can be
  pending.
- **Downloaded, per page:** one font chunk (~344 KB raw). Never bundled.

The pack is produced by a repo tool, `tool/build_qcf_pack.mjs` (Node, no deps
beyond built-ins), which fetches from the public API, derives the header/basmala
lines, and writes the JSON + manifest. The derived output is validated in CI
(§9) and independently checked against the pinned third-party dataset as an oracle.

### 6.3 Font chunk delivery

- **Mirror order [owner]:** jsDelivr → Statically → GitHub raw, with `qurancdn` and
  `fonts.quran.ws` as 4th/5th reachability backups. Exact templates in §10.
- **Chunk = one page font.** Downloaded silently, stored **compressed** on device
  (see §7.3), and inflated in memory only when that page is rendered.
- **Queue is derived from disk** — "every page font not on the phone yet" — so a
  background kill, an app restart or a reboot resumes exactly where it stopped.
  No queue file that can go stale. This is the existing `MushafDownloader`
  philosophy, evolved.
- **Resume:** a partial chunk resumes with an HTTP `Range` on tiers that support
  it (raw); a tier that ignores `Range` (jsDelivr) simply refetches that one small
  chunk. Either way the *pack* is never restarted.
- **Priority [owner]:** the wird's own pages first, then the page on screen and its
  neighbours, then the rest. The on-screen page is fetched **outside** the
  concurrency limit so it always pre-empts the sweep.
- **Integrity:** SHA-256 of the raw TTF, per page, from the bundled manifest; a
  mismatch or a short file is discarded and refetched. Verified **before** install.
- **Atomic install:** write `N.part` → verify → rename into place.
- **Backoff:** exponential with jitter, capped, reset on the first success —
  reusing the current discipline. A failure is silent.
- **No weak-internet indication** anywhere, in any state. A page whose font is not
  there yet shows the existing pending state and appears by itself; the one
  connection sentence stays reserved for "no internet at all", as today.

### 6.4 Rendering the page

- One fixed column: 15 lines (8 on pages 1–2). Each `text` line is a justified Row
  of word spans in **that page's font**; `surah-header` and `basmala` lines are
  centred. The font size is computed from the available width **and** height so all
  15 lines always fit on any phone; the page ignores the system text scale
  (`TextScaler.noScaling`) — only the reader's own zoom scales it.
- **Never a wrong font:** if the page font is not loaded, the pending state is
  shown — never a fallback face.
- Fonts are loaded lazily through `FontLoader` over the inflated bytes, with a
  **bounded LRU of loaded families** (evict distant pages) and neighbour preload,
  so fast scrubbing across hundreds of pages neither flashes nor blows up memory.
- **Fullscreen and borderless:** no frame, no border, no decorative motif. Paper
  cream in light mode, deep green-black in dark; ink natural black / ivory.
- **Surah header band:** the approved design — a slim beige band with a thin
  double-line frame and a symmetric interlaced-knot ornament with a small circle
  at each end, a cream cartouche in the centre, the surah name inside it in the
  header glyph font; at night the same geometry in gold on deep green with a white
  name. The ornament ends never stretch; only the cartouche's empty space flexes.
  One reusable widget, used for every surah start, on any line, at any width.
- **Basmala:** the original basmala glyph, centred on its own line, wherever the
  printed page has it (never typed in the UI font).
- **Night mode** is the theme's own colours, not a colour filter; the PNG
  `ColorFilter` path (`mushaf_night.dart`) is retired.
- Paging, the scrubber, the three directions, go-to and zoom keep their current
  behaviour and gestures.

### 6.5 Selection and the floating options bar

- A single tap toggles the chrome / fullscreen and **never selects**.
- A **double tap on an ayah** selects the whole ayah (never word-by-word).
- Two handles extend/shrink the selection ayah by ayah, across lines and (at the
  page edge) across pages; handles grow slightly while dragging and snap to ayah
  boundaries. A double tap elsewhere moves the selection immediately; a tap on
  empty page area, or the bar's close affordance, clears it.
- A compact, rounded, soft-shadowed bar sits above the selection (flips below when
  space is short), showing a count for a range, with: استماع، تفسير، نسخ، مشاركة،
  علامة. Cream/emerald in light mode; deep green in dark. **No diamond/square/line
  motifs.** Copy uses the plain Unicode text (never glyph codes), with the
  reference, diacritics intact.

### 6.6 Tafsir

QuranEnc (الميسر and/or المختصر), **bundled offline** with attribution, publisher
and version shown; a `TafsirSource` registry so a second source is a data + entry
change, never a redesign. A calm sheet: the ayah in the mushaf font, its
reference, a plain divider, then the tafsir in IBM Plex Sans Arabic; previous/next
ayah; copy/share; grouped-ayah entries handled by range. The source picker appears
only when more than one source exists.

### 6.7 Sharing

- **Ayah card:** height adapts to the ayah length (a short ayah gives a short card);
  the ayah in the mushaf font; the reference in a thin UI font; paper/deep-green
  ground; a tiny app icon in one corner and «خطوة» + **«خطوة صغيرة.. تبني عادة
  عظيمة»** in the other. The retired slogan must not appear. Rendered to a
  high-resolution PNG through a `RepaintBoundary` after the fonts are ready; the
  in-app preview and the exported image share one layout.
- **Page image:** the existing share button shares the page exactly as shown —
  header band, basmala, all lines in QCF script, no chrome, no selection, no
  highlight — rendered from the same text layout, waiting for font readiness.

### 6.8 Bookmarks

An ayah bookmark draws a slim emerald ribbon in the margin beside its line (never
over the text, correct on any page/line); the existing page bookmark keeps its
place. The list, jump (briefly highlighting the target ayah), and delete stay in
sync. **No new server schema** — bookmarks remain device state.

### 6.9 Search

Only if an entry point already exists in the reader/menu; results show
surah/ayah + snippet and jump to the page with the ayah highlighted. If no entry
point exists, the data layer exposes the plain text and we add nothing.

### 6.10 Audio (Stage 2, native → full APK)

mp3quran v4: reciters, per-surah MP3, **ayah and word timings**, no key. Play from
the selection; word-level highlight where the reciter has word timings, ayah-level
otherwise (never a guessed duration); auto-advance the page; repeat ayah/range
with counts; background playback with a media notification and lock-screen
controls. Stack: `just_audio` + `just_audio_background` (+ `audio_session`,
`wakelock_plus`). Audio and timings cached per surah (LRU bounded), never
rehosted, attributed. **This adds native plugins → a full APK, not an OTA patch.**

### 6.11 Migration and PNG deletion

The position, bookmarks, wird and settings are untouched. Until a device's font
for a page exists, that page may fall back to its already-downloaded PNG (only if
present), so a migration never shows a blank mushaf; fresh installs download no
PNG. Once the pack is verified on a device, the PNG system is deleted: the page
files, `mushaf_page_store.dart`'s PNG logic, the Maknoon URL, `png_check.dart` if
it becomes unused, and every page-image reference. Never delete a user's PNGs
before the replacement is verified.

### 6.12 A test APK without publishing

Today any manual `workflow_dispatch` run **publishes a GitHub Release**, which the
in-app updater hands to every user at once — and an OTA patch reaches users on the
next launch, so neither is a safe test. **[call]** add a `test_build` input to
`ci.yml`: it builds and signs the APK, runs the OTA gate and uploads the artifact,
but **skips** "Publish to GitHub Releases" and the catalog mirroring. The owner
tests the artifact from the run; only then do we publish.

## 7. Sizes (measured, not estimated from marketing figures)

### 7.1 Layout pack
~3 MB raw / ~0.8 MB gzip — **bundled**, so the APK grows by roughly 1 MB.

### 7.2 Fonts, full set
| | raw | gzip | Brotli |
|---|---|---|---|
| 604 page fonts | ≈203 MB | **≈130 MB** | **≈93 MB** |

### 7.3 Storage codec — **correction, and the one open sub-decision** [OPEN]
The owner's instruction is "stored gzipped (~93 MB)". **The 93 MB figure is
wrong for gzip** — it is the *Brotli/WOFF2* size. My own earlier message
conflated the two; the measured numbers are above.

- **gzip** (`dart:io`, zero new dependencies): **≈130 MB** on device.
- **Brotli** (pure-Dart `brotli_fast`, no native code, OTA-safe): **≈93 MB** — the
  figure asked for, and what jsDelivr already serves, so the wire transfer is
  smaller too.

Both store compressed and inflate in memory per page, as the owner specified;
Brotli is the same architecture with one different codec. **This document assumes
Brotli unless the owner says otherwise**, because it is the only way to reach the
size the owner asked for. Either way the codec is one constant.

### 7.4 On-device footprint in practice
The sweep downloads pages the member has not read; a member who reads a juz'
stores a handful of megabytes. **If the whole 604 is ever swept, the full set is
the footprint above** — the honest statement, and the reason the priority order
matters.

## 8. Files added / changed / deleted

**Added (feature, following the existing layering):**
`data/qcf_pack.dart` (manifest, URLs, verification) ·
`data/qcf_pack_store.dart` (permanent store, compressed chunks, resume, atomic
install) · `data/qcf_data.dart` (page → lines → words + manifest loader) ·
`data/qcf_font_loader.dart` (lazy `FontLoader`, LRU, neighbour preload) ·
`presentation/qcf_page_view.dart` · `presentation/surah_header_band.dart` ·
`presentation/ayah_selection.dart` · `presentation/tafsir_sheet.dart` +
`data/tafsir/` · `presentation/share_ayah_card.dart` · `audio/…` (Stage 2) ·
tests mirroring each · `tool/build_qcf_pack.mjs` + a pack validation suite.

**Changed:** `mushaf_reader_screen.dart` (inner viewer swapped, selection wired),
`mushaf_tab_screen.dart` (thumbnails), `mushaf_sheets.dart`,
`open_mushaf_reader.dart`, `mushaf_providers.dart`, `mushaf_metadata.dart`
(verified against the layout), `pubspec.yaml` (pinned deps only), `ci.yml`
(`test_build`), Android manifest (Stage 2 audio only), the sources/attribution
area, `docs/mushaf-reader.md`, `tasks.md`/`POST_AUDIT_ROADMAP.md`, `AGENTS.md`.

**Deleted (after verified migration):** the Maknoon PNG URL and its fetching /
rendering, downloaded-PNG handling, `png_check.dart` if unused, PNG-only
tests/fixtures, `mushaf_night.dart`'s filter path and `_MushafPageImage`.

## 9. Verification plan

- **Unit:** pack manifest + checksum; glyph validation (604 pages, pages 1–2 = 8
  lines, pages 3–604 = 15, 6,236 ayahs once and in order, every page on verse
  boundaries, 83,665 words); selection extend/shrink/move/clear and cross-page;
  timing lookup; tafsir grouped ranges; share-card sizing.
- **Widget:** header band at many widths in both modes with the longest names;
  floating-bar placement and colours; single tap toggles without selecting; double
  tap selects; double tap elsewhere moves.
- **Golden/screenshot (where tooling allows):** pages 1, 2, 255, 293, 604 in light
  and dark; header close-up; selection + bar; tafsir sheet; share card.
- **Performance:** fast scrubbing across hundreds of pages with a bounded font
  cache; cold start on an empty store.
- **CI/local:** `./tool/preflight.sh`, `flutter analyze`, `flutter test`,
  `./tool/sql_tests_isolated.sh` (unchanged by this work), and the release build.
- **Reciter check (Stage 2):** a tool that verifies every shipped reciter's audio
  and timing endpoints respond and parse, dropping any that fail.
- **Final report must state:** actual measured pack/on-device sizes, the final
  reciter list and timing coverage, the tafsir source and version, the APK size
  delta, and every native/plugin change that forces a full APK.

## 10. Exact font mirror to use [owner asked to confirm]

Pinned commit `ee04103b170c0d638eb72a0b1314829d7dc347c0`,
file `assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`:

1. `https://cdn.jsdelivr.net/gh/m4hmoud-atef/flutter-quran-app@{commit}/assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`
2. `https://cdn.statically.io/gh/m4hmoud-atef/flutter-quran-app/{commit}/assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`
3. `https://raw.githubusercontent.com/m4hmoud-atef/flutter-quran-app/{commit}/assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`
4. backup: `https://static.qurancdn.com/fonts/quran/hafs/v2/ttf/p{page}.ttf`
5. backup: `https://fonts.quran.ws/assets/fonts/qpc-hafs-v2/QCF2{page:03d}.ttf`

Both owner names resolve (`Epic-Apps-Hub` → `m4hmoud-atef`); the canonical name
above is used and the commit is pinned so a later edit upstream cannot change our
build. Basmala and surah-name glyph fonts come from the same lineage
(`QCF_BSML.TTF`).

## 11. Staging

**Stage 1 — the text mushaf (pure Dart, OTA-safe).** Layout bundled, fonts
downloaded, viewer swapped, every existing feature kept; then selection + bar,
copy/share, tafsir, bookmarks. Delivered to the owner as a **test APK**, not a
patch.

**Stage 2 — recitation (native → full APK).** mp3quran timings, word highlight,
background playback, repeat; then the PNG system is deleted.

## 12. Open items for the owner

1. **Storage codec:** Brotli ≈93 MB (assumed, reaches the number you asked for)
   vs plain gzip ≈130 MB. (§7.3)
2. **Stage order:** confirm two stages (text mushaf first) rather than one APK
   with everything. (§11)
3. **Dependency approvals:** `crypto` (SHA-256, pure Dart), the compression codec,
   and — Stage 2 — the native audio stack; each needs a Lockfile run per policy.
4. **Licence record:** the QUL/KFGQPC statement is "all rights reserved". We
   generate our own layout pack and download the fonts as-is; whether to seek a
   written grant before publishing is the owner's call.

## 13. What is left to the builder

The pack tool and its validation; the store/downloader evolution; the font loader
and the page viewer; the header band; selection + bar; tafsir; share; bookmarks;
the Stage-2 audio feature; the migration and the PNG deletion; the CI `test_build`
path; and every doc listed in §8.
