# Khatwa — QCF text mushaf (replacing the PNG pages)

Date: 2026-12-16 · rev 3 (**approved** — decisions locked, three additions)
Status: **approved — implemented**
Owner decisions are **[owner]**; engineering calls **[call]**. Nothing is open.

Rev 3 locked: the الصفحات grid is **page tiles**; font RAM is bounded by a
**raster-cache fallback** (never the unbounded ceiling); storage is **Brotli** via
pure-Dart `brotli_fast`; **both tafsirs** (الميسر default, المختصر second); **ayah-
text search** added to بحث; and three owner requirements — the Settings
**«تحميل القرآن»** completion item, a **background download service with a
progress-bar notification**, and the existing silence/priority/atomicity rules.

**Consequence of the background service:** a true foreground service is native, so
**Stage 1 is no longer pure Dart** — its first release is a new OTA host (full APK),
not a patch.

## 1. Intent and why

The reader shows 604 downloaded PNG page images (~70 MB,
`maknon/Quran/pages-hafs/{page}.png`). A PNG page is opaque: no text to select,
copy, search, share as words, highlight per ayah, or sync audio to.

Replace the inner page viewer with the **original QCF method** — one font per
printed page plus a per-word glyph stream — so the page keeps the printed line and
page breaks exactly. Everything else about the reader stays.

## 2. Goals / non-goals / anti-goals

**Goals.** All 604 pages render in the true Madinah script, exactly as printed
(15 lines; pages 1–2 are the two decorated 8-line openings), fullscreen and
borderless; text that can be selected, copied, shared, searched and highlighted
per ayah; ayah-level and word-level recitation; tafsir; page and ayah bookmarks.
The reader's chrome and behaviour are preserved.

**Non-goals.** No change to wird/points/streak logic. No new server tables, jobs or
realtime channels. No iOS work. No second reader.

**Anti-goals.** A wrong/substitute font (tofu) ever visible; a reflowed page; a
diamond/square/line motif anywhere; any weak-internet wording; a screen that waits
on the full download; an out-of-memory crash on a low-RAM phone.

## 3. Constraints (`AGENTS.md`)

Trunk-based, branch → PR → `main`, owner approves merges. No Flutter/Android SDK
here — CI runs the checks, the SQL harness runs locally. One entry point,
`openMushafReader`. Dependencies need a stated reason + a green Lockfile run;
native additions end OTA patching and need owner approval.

## 4. Approaches considered

| | Approach | Verdict |
|---|---|---|
| **A** | Keep PNG pages, add a text layer beside them | Rejected — two sources of truth, no exact selection, doubles storage |
| **B** | QCF text with the fonts **bundled** in the APK | Rejected — ~208 MB of assets in every APK and every update |
| **C** | QCF text; layout **bundled** (tiny); **fonts downloaded** per page, stored compressed, inflated in memory | **Chosen** |

Print **[owner]**: QCF **V2 (1421H)**, layout read as `code_v2`/`line_v2`. Storage
**[owner]**: compressed on device, inflated per page — measured **≈114.5 MiB** at
Brotli quality 11 (§7.1). Delivery **[owner]**: many small chunks from free
mirrors, silent background download, resume after kill/restart/offline, SHA-256 per
chunk, atomic install, priority wird → current page + neighbours → rest, and the
reader's own loading state rather than a blank page. Stage order **[call]**: two
stages (§11).

## 5. What was verified (evidence)

| Thing | Finding |
|---|---|
| Page grid | 604 pages; **15 lines each; pages 1–2 are 8 lines** — swept all 604 layout files, 0 errors; 9,046 lines total |
| Word data | 83,665 words/markers; 0 missing glyphs; every page ends on a verse end (âyet-berkenar, e.g. page 48 = 2:282 alone across 15 lines) |
| Layout source | Quran.com API v4, **no key**: `words=true`, `word_fields=…code_v2,line_v2,v2_page,text_uthmani,char_type_name,position`; group by **each word's own** `v2_page`/`line_v2` (naive per-verse grouping mis-assigns ~56 straddling ayahs) |
| Non-word lines | 114 surah-header + 112 basmala = 226, **derived from `line_v2` gaps** — treated as derived, and validated like everything else (§9). A header can sit on the last line of one page and its basmala on the first line of the next (page 76:15 header, page 77:1 basmala) |
| Glyph agreement | `code_v2` == the third-party layout datasets == the historical `third_party/quran_data`, byte-for-byte (2:1 = `U+FC41 U+FC42`; 2:2 = `U+FC43…`) — a two-ayah sample; the independent oracle is the re-vendored dataset (§9) |
| Fonts | 604 × `QCF2{page:03d}.ttf`, `github.com/m4hmoud-atef/flutter-quran-app` (was `Epic-Apps-Hub/…`), pinned `ee04103b170c0d638eb72a0b1314829d7dc347c0`, `assets/fonts/QCF2BSMLfonts/`. **Repo tree summed: 198.5 MiB = 208 MB** (604 files; median 334 KB, page 1 = 604 KB, max 864 KB) |
| Helper fonts | The pinned commit has **no `QCF_BSML.TTF`**; it carries `assets/fonts/arsura.ttf` (~1 MB, the surah-name face). The basmala glyph font is `QCF_BSML.TTF` from `quran/quran.com-images` (`res/fonts/QCF_BSML.TTF`, 303 KB, on jsDelivr + raw). Exact URLs in §10 |
| Mirror behaviour | jsDelivr `200 font/ttf`, **gzip on the wire** (page 2: 358 KB → 101 KB), and it **does** answer `206` with `accept-ranges: bytes` — but over the *compressed* representation, which is why a `.part` must never cross encodings or tiers (§6.3). GitHub raw: `206`, ranges over identity bytes |
| Format | `FontLoader` accepts **TTF/OTF only** (Flutter's own docs); WOFF2 renders tofu |
| Font size (measured) | raw **199 MiB (208 MB)** (tree sum) · gzip **≈130 MB** · **Brotli q11 ≈114.5 MiB** (72-page even sample, ratio 0.560). WOFF2 is ~93 MB but needs a WOFF2 decoder + glyph transform — not used |
| Font lifecycle | `FontLoader` has **no unload** (flutter#78997, #71826 — open): a family stays resident for the process → §6.4 |
| Dart runtime | Dart 3.14 `dart:io` has **no** zstd/brotli codec; pure-Dart decoders exist (`brotli_fast`, `archive` zstd) |
| Tafsir | QuranEnc, no key, CORS open; republication **permitted** (unmodified + publisher + QuranEnc + version, and update to the latest issued version). الميسر ≈2.4 MB text, المختصر ≈1.8 MB (derived from a full fetch) |
| Audio | mp3quran v4 gives **word-level timings with no key** (11 reciters verified); needs native plugins |
| Licence | QUL and the third-party layout repos say "all rights reserved" → **we generate our own layout pack** and attribute KFGQPC. Fonts are downloaded **as-is** (no subset/conversion) — a deliberate posture, not a legal determination |

## 6. The design

### 6.1 Data model

Per page, an ordered list of lines (1..15, or 1..8 on pages 1–2). Each line:
`text` (ordered words, each `{location:"s:a:w", glyphs:"<code_v2>",
text:"<uthmani>"}`, verse-end markers as their own entries) · `surah-header`
(`surah: N`) · `basmala`. A per-page high-water flag distinguishes "last line is a
header/basmala" from "text fills all 15".

### 6.2 Bundled vs downloaded

- **Bundled in the APK:** the layout pack — one JSON per page (~3 MB raw, ~0.8 MB
  gzip) + a manifest (pack version, per-file SHA-256, byte sizes) — so the *text*
  never waits on a download; only a **font** can be pending. **Committed** to the
  repo and validated offline in CI (not regenerated in CI, which would be 604
  flaky network calls).
- **Downloaded, per page:** one font chunk (~344 KB raw). Never bundled.
- Produced by `tool/build_qcf_pack.mjs` (Node, built-ins only).

### 6.3 Font chunk delivery

- **Mirror order [owner]:** jsDelivr → Statically → GitHub raw, with `qurancdn` and
  `fonts.quran.ws` as 4th/5th reachability backups (§10).
- **Chunk = one page font.** Downloaded silently; stored compressed; inflated in
  memory only when that page is rendered.
- **Whole-chunk fetch, verified, installed atomically [call].** Each chunk is
  fetched in full (no cross-tier `Range` resume — a `.part` started against one
  encoding/tier must never be continued against another, because the byte offsets
  differ and the corrupt file would only be caught after a full download). Write
  `N.part` → verify → rename. A chunk that fails is simply queued again later.
- **Resume is at the pack level:** the queue is derived from disk — "every page
  font not on the phone yet" — so a kill, a restart or a reboot continues exactly
  where it stopped. This is the existing `MushafDownloader` philosophy, evolved;
  no queue file that can go stale.
- **Encoding normalisation:** a chunk is downloaded (preferring the tier's gzip for
  bandwidth), then **inflated → SHA-256 verified on the raw TTF → re-compressed
  with our chosen codec → stored**. Deterministic across tiers and codecs.
- **Priority [owner]:** the wird's pages, then the page on screen and its
  neighbours, then the rest. The on-screen page is fetched **outside** the
  concurrency limit so it pre-empts the sweep.
- **Integrity:** SHA-256 per page from the bundled manifest; a mismatch or a short
  file is discarded and refetched.
- **Backoff:** exponential with jitter, capped, reset on first success — the
  current discipline. A failure is silent.
- **Inflation runs off the UI thread** (a background isolate) so a page turn never
  janks; the inflated bytes are handed to `FontLoader`.
- **A background service keeps the download alive [owner].** The sweep runs in a
  **foreground service** with a progress-bar notification («تحميل القرآن» + a
  percentage), so it continues after the member leaves the app, across the screen
  going off, on a weak link, and after the process is killed or the phone reboots
  (the disk-derived queue resumes). Small chunks, exponential backoff, atomic
  per-chunk install — no case breaks it. On Android 14+ the service declares the
  `dataSync` foreground type and `POST_NOTIFICATIONS`; it stops itself when the
  queue is empty and is never a persistent background presence afterwards. This is
  a **native** addition (§11).
- **No weak-internet indication** anywhere. A page whose font is not there yet
  shows the reader's own loading state (§6.4.2), and the one connection sentence
  stays reserved for "no internet at all", as today.

### 6.4 Rendering the page — and the font-memory reality

**`FontLoader` has no unload.** A family registered for a page stays resident for
the whole process, so "evict distant pages" is impossible. The design therefore
**bounds what it loads, not what it keeps**:

- A page font is loaded **only when that page is actually rendered** — the page on
  screen and its immediate neighbours (built ahead of a turn), plus a page being
  shared as an image. Fast scrubbing jumps straight to the target, so the pages it
  flies over are never built and never load.
- **Bounded by a raster fallback [owner].** Fonts are *stored* permanently on disk
  (downloaded once, kept across updates, never re-downloaded — they grow app
  storage exactly as the PNG pages do today). **RAM residency** is the separate
  concern. The loader keeps at most **N distinct page fonts resident in a session**
  (N conservative, e.g. 24). Past N it stops registering new families and renders
  the page from a **decoded raster** — laid out once and captured to an image that
  is exactly the frame, so the member sees no difference and a wrong font is never
  shown. Invisible to the reader, proven by a many-pages test (§9). If a future
  Flutter exposes an unload, it replaces the fallback. **The unbounded ceiling is
  never accepted.**
- **Never a wrong font:** if the page font is not loaded, the reader's loading
  state shows (§6.4.2) — never a fallback face, never a blank page.

#### 6.4.2 The page loading state [owner]

A page that is not ready **never shows blank** — members read a blank page as
"the app is broken". The page area holds a centred loading state in Khatwa
identity: a `KhatwaSpinner` above **«جاري تحميل الصفحة»**, on the page's own
ground (cream light / deep green dark, the header colour), filling the page area so
nothing jumps when the page arrives. When the chunk is slow or stalled (a request
timed out, or the sweep is backing off), a **small weak-signal icon** appears beside
the text so the member understands the connection is the cause, not the app. The
page replaces the state with the app's existing 150 ms fade.

The indicator lives **inside the reader's page-loading state only**. It is not a
toast, a banner or a setting; no weak-internet wording appears anywhere else, and
the existing "no internet at all" behaviour (one honest sentence + retry) is
unchanged. New strings: `mushafPageLoading` (and its slow/weak variant), Arabic +
English.
- **Layout:** one fixed column of 15 lines (8 on pages 1–2). Each `text` line is a
  justified Row of **word spans** — the glyph stream carries no spaces, so spacing
  between words is explicit, not text wrapping. `surah-header` and `basmala` lines
  are centred. Font size is computed from the available width **and** height so all
  15 lines fit on any phone; the page ignores the system text scale
  (`TextScaler.noScaling`) — only the reader's zoom scales it.
- **Fullscreen and borderless:** no frame, no border, no decorative motif. Paper
  cream in light mode, deep green-black in dark; ink natural black / ivory.
- **Surah header band:** the approved design — a slim beige band, thin double-line
  frame, symmetric interlaced-knot ornament with a small circle at each end, a
  cream cartouche in the centre, the surah name inside it. At night the same
  geometry in gold on deep green with a white name. Ornament ends never stretch;
  only the cartouche flexes. One reusable widget, for every surah start, on any
  line, at any width.
- **The header name is the mushaf's own** (`surah-header` line → the `arsura` face),
  **not** the app's `l10n` name — moot when Arabic, and it keeps English builds out
  of an Arabic glyph font. The tab and menus keep using the `l10n` names as UI
  strings. This also reconciles "nothing of ours is drawn on the page".
- **Basmala:** the original basmala glyph (`QCF_BSML`), centred on its own line.
- **Night mode** is the theme's own colours, not a colour filter; the PNG
  `ColorFilter` path (`mushaf_night.dart`) is retired.
- **RTL:** the pager stays pinned LTR (as today, so the three directions keep
  matching their descriptions) while each line is laid out RTL with an explicit
  `Directionality`; justification is per-word. The two are independent and stated
  here so a builder does not conflate them.
- **Gestures:** the reader's zoomable page currently owns every gesture (a scale
  recogniser swallows drags). Selection is added **without** fighting it:
  double-tap is interpreted by one arbiter — at fit scale it selects the ayah under
  the finger; zoomed, it toggles fit ↔ 2.4× (today's behaviour). A single finger
  drag at fit scale still turns the page; two fingers always zoom; a drag while a
  selection exists moves a handle only when it starts on a handle. One arbiter, one
  table, documented in the widget.

#### 6.4.1 The 604-cell grid — **page tiles [owner]**

The Mushaf tab's **الصفحات** section becomes 604 **page tiles**: each cell shows the
page number and the surah name(s) on that page, drawn in IBM Plex Sans Arabic in
Khatwa's own tile style (the design tokens, light/dark, large-font safe, RTL). No
font is loaded and no image is shipped, so the grid costs nothing in RAM, download
or APK size; tapping still opens the page. The other two sections (السور، الأجزاء)
are unchanged. The old PNG thumbnail widget (`_PageThumb`/`_PagesGrid`'s
`Image.file` cells) is deleted with the PNG system.

### 6.5 Selection and the floating options bar

Single tap toggles the chrome / fullscreen and **never selects**. A **double tap on
an ayah** selects the whole ayah. Two handles extend/shrink ayah by ayah, across
lines and, at the page edge, across pages; handles grow while dragging and snap to
ayah boundaries. A double tap elsewhere moves the selection; a tap on empty page
area or the bar's close clears it. A compact, rounded, soft-shadowed bar sits above
the selection (flips below when space is short), showing a count for a range, with
استماع · تفسير · نسخ · مشاركة · علامة. Cream/emerald in light mode, deep green in
dark. **No diamond/square/line motifs.** Copy uses the plain Unicode text (never
glyph codes), with the reference and diacritics intact.

### 6.6 Tafsir

QuranEnc, **bundled offline**, **both sources [owner]**: التفسير الميسر (default,
publisher مجمع الملك فهد لطباعة المصحف الشريف, إصدار ١.٠.٠) and المختصر في تفسير
القرآن الكريم (second, publisher مركز تفسير للدراسات القرآنية — QuranEnc publishes
no version number for it, so its edition is the **date of the snapshot**, never an
invented number). Each states its publisher, QuranEnc and its edition in the
sheet's quiet footer and in About's sources area.

A `TafsirSource` registry (`data/tafsir_source.dart` +
`assets/tafsir/manifest.json`) drives the picker, the footer and About, so a third
book is a data + entry change. **Ibn Kathir, al-Tabari, al-Sa'di and the rest are
deliberately not bundled**: they come later as **on-demand downloads** behind the
same registry, which is why the registry is data from the start.

QuranEnc's terms require updating to the latest issued version; a bundled snapshot
refreshes with an APK or a patch, which is accepted. The picker appears because
more than one source now exists — a two-item choice on the sheet, defaulting to
الميسر. Sheet: each selected ayah gets its reference, the ayah, a plain divider,
then its tafsir in IBM Plex Sans Arabic; a range is one block per ayah, in order;
copy/share take the whole sheet. An ayah the mushaf splits across two printed
pages is keyed by its **location**, so its tafsir is complete — and the ayah the
sheet draws is gathered across both pages too.

### 6.7 Sharing

- **Ayah card:** height adapts to the ayah length; the ayah in the mushaf font; the
  reference in a thin UI font; paper/deep-green ground; a tiny app icon in one
  corner and «خطوة» + **«خطوة صغيرة.. تبني عادة عظيمة»** in the other (the retired
  slogan must not appear). Rendered to a high-resolution PNG through a
  `RepaintBoundary` after the fonts are ready; the preview and the export share one
  layout.
- **Page image:** the existing share button shares the page exactly as shown —
  header band, basmala, all lines in QCF script, no chrome, no selection — from the
  same text layout, waiting for font readiness.

### 6.8 Bookmarks

An ayah bookmark draws a slim emerald ribbon in the margin beside its line (never
over the text, correct on any page/line); the page bookmark keeps its place. List,
jump (briefly highlighting the target ayah) and delete stay in sync. No new server
schema.

### 6.9 Search — **ayah text search [owner]**

The Mushaf tab's بحث is extended: it keeps finding surah names and page numbers
(typing an integer 1–604 still jumps to that page) **and** searches the Quran's plain
Uthmani text, diacritic-insensitive, in a space that contains a space (two words)
when the query is a single letter — the repo's existing rule of never searching a
lone character. Results show surah/ayah + a short snippet, capped at the first
results, and tapping jumps to the page with that ayah **selected** (the same
selection state §6.5 uses) so the member sees where they landed. The index is the
bundled `text` field of the layout pack; no server, no new table.

### 6.10 Audio (Stage 2, native → full APK) — **built, source corrected**

**The source changed, and this is the one engineering call of Stage 2.** §5's
note said mp3quran; measuring it settled the opposite. mp3quran publishes
reciters and per-surah MP3s and **no timings at all**, so a highlight from it
would be invented. The Quran Foundation's own recitation API
(`api.qurancdn.com/api/qdc/audio/reciters/{id}/audio_files?chapter=N&segments=true`,
no key, CORS open, long-cached) carries, per surah: one continuous file, every
ayah's window, and — for most reciters — **every word's window**. That is the
only free source that makes word-by-word true, so the design follows the data.
Audio streams from the source's own CDN (range requests verified, `206`).

Play from the selection; word-level highlight where word windows exist,
ayah-level otherwise (never a guessed duration); the page follows the recitation
across the break; background playback with a media notification and lock-screen
controls. Stack: `just_audio` + `just_audio_background` (its own transitive
`audio_service`/`audio_session`; `wakelock_plus` was **not** added — the
background service is what keeps a screen-off listen alive, and a wake lock
would be a fourth plugin for nothing). What is cached per surah is the **timings
document only** (memory and disk), never the audio, which is rehosted nowhere and
attributed in About. **Native additions → a full APK and a new OTA baseline.**

### 6.11 Migration and PNG deletion

Position, bookmarks, wird and settings are untouched. **[call] Per-page swap:**
when page N's font is verified, page N's PNG (if present) is deleted — storage
never doubles and no whole-set gate is needed. Until then a page with a PNG still
shows it if its font is not ready, so an upgrade never shows a blank mushaf; fresh
installs download no PNG. (This is stricter than "keep PNGs until the pack is
verified complete": the risk of a verified font later failing is nil, whereas
holding ~70 MB for a full sweep is real.) When the last PNG is gone, the PNG system
is deleted: `mushaf_page_store.dart`'s PNG logic, the Maknoon URL, `png_check.dart`
if unused, `_MushafPageImage`, and every page-image reference.

### 6.12 A test APK without publishing

Any manual `workflow_dispatch` run **publishes a GitHub Release** today, and an OTA
patch reaches users on next launch — neither is a safe test. **[call]** add a
`test_build` input to `ci.yml`: build, sign, run the OTA gate, upload the artifact,
and **skip** publishing and catalog mirroring. The owner tests the artifact; only
then do we publish.

### 6.13 Settings → القراءة: «تحميل القرآن» [owner]

The current downloaded-pages counter is replaced by one item, **«تحميل القرآن»**, that
shows **completion out of 100** — the installed page fonts over the 604 (by chunk
count, which is what the member understands: "47%"). Tapping it **starts or
continues** the download (starting the background service if it is not running);
when complete it reads «مكتمل» and tapping it opens nothing new. While the sweep is
running the same number moves as chunks land. This is the only place the pack's
state appears (the old "pages / MB" row is removed); it never says anything about
the connection.

## 7. Sizes (measured)

| Item | Size | Where |
|---|---|---|
| Layout pack | ~3 MB raw / ~0.8 MB gzip | **bundled** (≈1 MB of APK) |
| Tafsir (if bundled) | ~2.4 MB (الميسر) / ~1.8 MB (المختصر) text | **bundled** |
| Fonts, full set | raw **199 MiB (208 MB)** · gzip **≈130 MB** · **Brotli ≈114.5 MiB** | **downloaded**, stored compressed |

**APK delta:** layout (+tafsir if bundled) ≈ **1 MB, or ≈3–5 MB with tafsir** —
the fonts add nothing to the APK. **On device:** the sweep downloads pages the
member has not read; a member who reads a juz' stores a few MB. If the whole 604 is
ever swept, the footprint is the font figure above — the honest statement, and why
the priority order matters.

### 7.1 Storage codec — **Brotli [owner]**
Store each page font as **Brotli** via pure-Dart `brotli_fast` (no native code,
OTA-safe): **≈114.5 MiB** for the full set, measured at quality 11 over a 72-page
even sample — versus ≈130 MB for gzip and 199 MiB (208 MB) raw. The ~93 MB figure
is WOFF2, which transforms the glyphs before compressing; using it would need a
WOFF2 decoder and a second codec, so the pack stores the TTF compressed as-is —
"compressed on device, inflated per page", at a measured ≈114.5 MiB. jsDelivr
serves the font already compressed, so the wire transfer is small too (the cost is
one quality-11 encode per chunk, in a background isolate). SHA-256 is verified on
the **raw TTF after inflation**, then the bytes are re-compressed and stored; the
codec is one constant. The downloaded set is **permanent** — it survives app
updates and is never re-fetched in normal use.

## 8. Files added / changed / deleted

**Added:** `data/qcf_pack.dart` · `data/qcf_pack_store.dart` · `data/qcf_data.dart`
· `data/qcf_font_loader.dart` · `presentation/qcf_page_view.dart` ·
`presentation/surah_header_band.dart` · `presentation/ayah_selection.dart` ·
`presentation/tafsir_sheet.dart` + `data/tafsir/` ·
`presentation/share_ayah_card.dart` · `audio/…` (Stage 2) · tests mirroring each ·
`tool/build_qcf_pack.mjs` · a pack validation suite · a QCF font test fixture.

**Changed:** `mushaf_reader_screen.dart` (viewer + selection), `mushaf_tab_screen.dart`
(grid + thumbnails), `mushaf_sheets.dart`, `open_mushaf_reader.dart`,
`mushaf_providers.dart`, `mushaf_metadata.dart`, `pubspec.yaml` (pinned deps only),
`ci.yml` (`test_build`), Android manifest (Stage 2), the sources/attribution area,
`docs/mushaf-reader.md`, `tasks.md`/`POST_AUDIT_ROADMAP.md`, and `AGENTS.md`.

**`AGENTS.md` sweep (a single bullet is not enough):** the *Mushaf* section ("the
printed page images", "the app's own download", "nothing of the Quran is bundled"),
*Design system → Fonts* ("a mushaf page is a printed image, drawn with no font at
all"), *Updates*, and *Files* all describe the PNG system and must be rewritten
together with this change.

**Deleted (after the per-page migration):** the Maknoon URL and its fetching /
rendering, downloaded-PNG handling, `png_check.dart` if unused, PNG-only tests and
fixtures, `mushaf_night.dart`'s filter path and `_MushafPageImage`.

## 9. Verification plan

- **Pack tool test:** 604 pages; pages 1–2 = 8 lines, pages 3–604 = 15; 6,236
  ayahs once and in order; every page on verse boundaries; 83,665 words; every word
  has non-empty glyphs; the 226 header/basmala lines match the independent oracle
  (the re-vendored `third_party/quran_data` at a pinned commit — the live API is
  not independent of itself).
- **Unit:** manifest/checksum; selection extend/shrink/move/clear + cross-page;
  timing lookup; tafsir grouped ranges; share-card sizing; page-share raster.
- **Widget:** header band across widths/modes with the longest names; bar placement
  and colours; single tap toggles without selecting; double tap selects; double tap
  elsewhere moves; the gesture arbiter (tap vs double-tap vs pinch vs page turn).
- **Golden/screenshot (where tooling allows, with a real QCF font fixture):** pages
  1, 2, 255, 293, 604 light + dark; header close-up; selection + bar; tafsir sheet;
  share card.
- **Performance/memory:** fast scrub across hundreds of pages; distinct rendered
  pages vs resident fonts; cold start with an empty store (expect the wird's page
  to be pending until its font lands — the same shape as today).
- **CI/local:** `./tool/preflight.sh`, `flutter analyze`, `flutter test`,
  `./tool/sql_tests_isolated.sh`, the release build.
- **Stage 2:** a tool verifying every shipped reciter's audio + timing endpoints;
  dropping failures.
- **Final report must state:** measured pack/on-device sizes, the reciter list and
  timing coverage, the tafsir source and version, the APK delta, and every native
  change that forces a full APK.

## 10. Exact font sources [owner asked to confirm]

Pinned commit `ee04103b170c0d638eb72a0b1314829d7dc347c0`. Page fonts,
`assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`:

1. `https://cdn.jsdelivr.net/gh/m4hmoud-atef/flutter-quran-app@{commit}/assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`
2. `https://cdn.statically.io/gh/m4hmoud-atef/flutter-quran-app/{commit}/assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`
3. `https://raw.githubusercontent.com/m4hmoud-atef/flutter-quran-app/{commit}/assets/fonts/QCF2BSMLfonts/QCF2{page:03d}.ttf`
4. backup `https://static.qurancdn.com/fonts/quran/hafs/v2/ttf/p{page}.ttf`
5. backup `https://fonts.quran.ws/assets/fonts/qpc-hafs-v2/QCF2{page:03d}.ttf`

**Surah-name face:** `assets/fonts/arsura.ttf` at the same pinned commit.
**Basmala glyph font:** `QCF_BSML.TTF` from `quran/quran.com-images`
(`res/fonts/QCF_BSML.TTF`), on jsDelivr and raw. These two are the small, fixed
helpers the pack does not carry.

## 11. Staging

**Stage 1 — the text mushaf (native: new OTA host).** Layout bundled, fonts
downloaded through the **native background service**, viewer swapped, every existing
feature kept; then selection + bar, copy/share, tafsir (both sources), bookmarks,
ayah-text search, the page-tile grid, and the Settings «تحميل القرآن» item.
Delivered to the owner as a **test APK**, not a patch. Because the foreground
service is native, this APK is a **new OTA host**.

**Stage 2 — recitation (native).** mp3quran timings, word highlight, background
playback, repeat; then the PNG system is deleted.

## 12. Decisions (all resolved — kept for the record)

Page-tile grid · raster-cache font fallback · Brotli (`brotli_fast`) · both tafsirs
(الميسر default) · ayah-text search · two stages · dependencies approved (`crypto`,
`brotli_fast`, the foreground-service plugin, and the Stage-2 audio stack) · KFGQPC
attribution in About · **Stage 1 is not blocked on a written grant** (proceed with the
as-is + attribution posture).

## 13. What is left to the builder

The pack tool and its validation; the store/downloader evolution; the font loader
and page viewer (with the gesture arbiter); the header band; the grid replacement;
selection + bar; tafsir; share; bookmarks; Stage-2 audio; the per-page migration and
the PNG deletion; the CI `test_build` path; and every doc in §8.

## 14. Built (2026-12-16)

Everything in §13 landed except **tafsir**, and one engineering call changed:

- **Pack** — `tool/build_qcf_pack.mjs` generates and validates
  `assets/qcf/` (604 pages, 6,236 ayahs, 83,665 words, 226 header/basmala
  lines); the independent oracle agrees on all 604 pages. The pack is bundled
  (4.05 MB); the 604 page fonts are downloaded.
- **Fonts** — Brotli store (`brotli_fast`), SHA-256 per chunk against a bundled
  manifest, atomic install, a mirror chain at a pinned upstream commit, and a
  silent sweep (wird → on-screen page and neighbours → rest) whose queue is
  derived from the disk.
- **The sweep's service** — `QcfDownloadService`, a native Android foreground
  service with a progress notification (§6.11's consequence), fail-soft, mirrored
  from the downloader by `QcfServiceNotifier`.
- **The reader** — the page drawn from the pack (15/8 lines, surah band,
  basmala), the loading state, night as the theme's colours, and the PNG system
  deleted with a one-time storage reclamation.
- **Selection and its bar** — ayah-level, handles that snap, cream/emerald in
  light and deep green in dark.
- **Bookmarks** — a page bookmark and an ayah bookmark with a margin ribbon.
- **Search** — the pack *is* the index (§6.9); a hit opens with the ayah selected.
- **The grid** — 604 page tiles (§6.4.1).
- **Sharing** — the page captured from its own boundary; the ayah painted as a
  card (§6.7).
- **Font RAM [call, rewritten]** — the design's *raster-cache fallback* is not
  possible: rasterising a page still needs its font loaded, and Flutter has no
  font unload (flutter#78997). The bounded rule the owner chose instead (option
  **a**, 2026-12-16) is what is built: a family is loaded **only for a page that
  is actually rendered** — the page on screen and its neighbours — and the
  ceiling is that of the pages rendered in a session, taken honestly rather than
  hidden. `QcfFontLoader` is the one place that loads, and nothing but
  `QcfPageView` calls it.

- **Tafsir** — `tool/build_tafsir_pack.mjs` fetches both books from QuranEnc
  (`arabic_moyassar`, `arabic_mokhtasar`), refuses an empty entry, markup, an
  ayah the printed pack does not carry, or a corpus that is not the whole 6,236
  ayahs, and writes `assets/tafsir/<id>/<sura>.json` + the registry. The corpus
  is **4.31 MiB on disk**, bundled (§7's ≈3–5 MB with tafsir). About reads the
  same registry, so the publisher and edition are stated once. `tafsir_pack_test`
  re-proves the committed corpus in CI.
- **What §6.6 asked for and what was built differ in three small ways**, all
  recorded rather than hidden: (1) the sheet has **no previous/next ayah** — the
  selection belongs to the page behind the sheet, and stepping through ayahs in
  the sheet would either move that selection or lie about which ayah is shown;
  (2) the ayah in the sheet is drawn in its **page font only when that font is
  already loaded**, else in IBM Plex Sans Arabic from the pack's plain text,
  because a glyph painted in a font that is not its own is meaningless and
  waiting on a download to show a tafsir is worse; (3) the bar's actions were
  re-ordered to §6.5's own order — «تفسير» · «نسخ» · «مشاركة» · «علامة» ·
  «إغلاق» — and the bar became a `Wrap`, so five actions never overflow.
- **Deferred on purpose:** Ibn Kathir, al-Tabari, al-Sa'di and the rest are
  **not** bundled (owner, 2026-12-16). The registry is data precisely so they can
  arrive as on-demand downloads without reworking the sheet, About or the store.

## 15. Stage 2 built, and the fixes the owner's device test asked for (2026-12-16b)

- **Selection was broken, and the cause was one missing key.** The page measured
  every word's rectangle against its own `Stack`, and the `Stack` never carried
  the key the measuring used — so every rectangle was empty, `_wordAt` always
  answered nothing, no handle appeared, and the bar never came up. The key is
  back, and the interaction is now what the owner asked for: **a tap on an ayah
  selects it** (not a double tap), a tap on the margins clears or toggles the
  chrome, and a double tap is the zoom again — detected by the page itself, since
  registering Flutter's recogniser delays every single tap by its timeout.
  `qcf_page_selection_test.dart` holds all of it against the real pack.
- **The page wears a frame.** Margin, hairline, a top strip («سورة …» right,
  «الجزء …» left), a bottom strip (the page's own number in the digits of print),
  and the script between them, at one script size computed against a **full**
  page's fifteen lines. The two eight-line openings are therefore a centred block
  instead of eight lines stretched over the height — the voids the owner saw.
- **The surah band is the owner's own artwork**, both images (819 x 92), used
  verbatim with the name in the empty cartouche (0.170-0.830 of the width). The
  drawn band and its knot painter are gone.
- **The basmala is the print's own mark**, `assets/images/Basmala.png` from the
  same pinned commit as the page fonts, grey-and-alpha so the page's ink tints it.
  Re-typed Arabic on a printed page was the wrong answer.
- **Recitation** (§6.10) with twelve reciters, per-surah continuous audio,
  word-level highlight from the source's own windows, the ayah fallback, a bar of
  its own, the page following the voice, background playback, and the timings
  document cached so a surah listened to once replays offline.
- **Deferred on purpose:** repeat-with-counts and a speed control (neither was
  asked for in this round), and the per-ayah **download** of audio for offline
  listening (the timings are cached; the audio still streams).

## 16. Round 2 on device: what the owner's second pass asked for (2026-12-16c)

Ten fixes, and the shape they settled into:

- **The frame is gone; the page fills the screen.** The margins and the hairline
  read as a shrunken page, so the script now runs edge to edge with only two thin
  strips: the surah on the right and the juz on the left above it, the page's
  number below it. One script size, computed against a full page's fifteen lines,
  keeps the two eight-line openings a centred block instead of eight lines
  stretched over the height.
- **The surah's name is print.** Amiri (OFL) is bundled for it — in the strip and
  inside the approved band's cartouche. A Quranic naskh, not the interface face.
- **Selection drags are anchored and smooth.** The far end is taken once, at the
  start of the gesture, and never re-derived; the picker weighs the line before
  the word; and the selection is its own listenable, so a drag redraws a wash and
  two handles rather than the eighty text runs a page is made of.
- **The ayah card is the image.** No inner rule, no letterbox, everything centred.
- **The reciter list is the source's, verified per reciter** — thirty-seven, of
  which fifteen carry a window for every word. المنشاوي's *mujawwad* entry is
  dropped: its audio 404s at the source itself.
- **The tafsir sheet is a reading surface**, with the ayah in the Quranic face on
  its own ground, and the corpus's rights line moved to About for good.
- **The player is a floating card** the member places anywhere, with the reciter
  on a named button.
- **«تحميل القراء»**: a reciter's audio, downloadable whole, one at a time, with
  sizes from the source's own catalog, per-surah progress, pause/cancel and a
  delete that asks first — and playback that prefers the phone.
- **The Quran download answers its press**, in the row and in the shade: working
  «إيقاف مؤقت»/«متابعة» and «إلغاء» wired back to the sweep's own queue.
