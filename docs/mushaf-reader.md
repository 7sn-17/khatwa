# The mushaf: one text reader

The app's Quran reader draws the **printed mushaf from text**. It ships a small
bundled **layout pack** (604 page files, ~4 MB: every word's page-local glyph
code and its plain text) and downloads the **page fonts** it needs (one small
QCF v2 font per page, ~0.33 MB each, ~114 MiB Brotli for all 604). There are no
page images any more and the app draws nothing of its own on a page. Two tafsir
books are bundled with the layout (§*Tafsir*), so an explanation reads offline
too.

The design is `docs/superpowers/specs/2026-12-16-qcf-text-mushaf-design.md`; this
file is how it was built.

## One reader, one entry point

`lib/features/mushaf/presentation/open_mushaf_reader.dart` is the **only** way
into a Quran page:

```dart
openMushafReader(
  context,
  initialPage: page,
  wirdPages: <int>[...],       // optional: the wird this opening belongs to
  onFinishWird: _finishWird,   // optional: the wird flow's own finish action
  highlightLocation: '2:255',  // optional: open with this ayah selected
);
```

Every entry point calls it: **اقرأ الآن** on اليوم and on a group, the Mushaf
tab (a surah, a juz, a page tile, a search hit or a bookmark), the notification
deep link, and `/read/:page`. There is no second reader, no WebView and no image
viewer. Adding a feature that opens a page means calling this function.

`wirdPages` is what the download sweep fetches right after the page on screen,
and it is what makes «إنهاء الورد» appear in the overlay once its last page is
reached. Ayah selection during a handle drag targets whole ayah spans rather
than one exact word or verse marker: reaching the middle of an ayah is enough,
the whole ayah is selected, and the final pointer position is committed on
release. A wird session always opens on the caller's server page (the member's
current/backlog page); the account-wide saved Mushaf position is ignored for
wird openings, so a stale page from another group cannot jump inside a wide
backlog and erase it (owner, 2026-12-29). **Reaching the last page is not
finishing the wird**: the overlay's manual button finishes it there, and the
congratulation card is raised only when the member turns the page **past** it
(`WirdReading.completionDue`, owner 2026-12-13). `onFinishWird` is the calling
screen's own finish action, so finishing stays part of the wird flow and is
**never** triggered by merely reading pages from the Mushaf tab.

`highlightLocation` is how a search hit or a saved ayah opens "already there":
the reader hands the same location to every page and only the page that prints it
acts, so the member lands with the ayah selected.

## How a page is drawn

`presentation/qcf_page_view.dart` is the page.

- **15 fixed lines** (the two opening pages have 8), justified, in the page's own
  font family (`QCF_P002` …). A glyph means nothing outside its own page's font,
  so a page is never drawn in another's.
- Each line is a `FittedBox` of right-to-left `Text` runs, one per word, scaled to
  the line box — the printed layout, not a re-typed approximation.
- The script **fills the screen** (`_PageFrame`): no margin, no hairline, no
  frame (owner, 2026-12-16c). The only things outside it are a thin strip at the
  top carrying «سورة …» on the right and «الجزء …» on the left, and one at the
  bottom carrying the page's own number. Since the v4 reader handoff (2026-12-26)
  each top label carries a soft gradient underline in the active reader theme's
  accent, and the page number sits between two short accent marks. The strips
  never scale with the system font — they are page furniture, and they must never
  spill over the script. Numbers that belong to the page itself (its number, the
  juz) are written in the Arabic-Indic digits of print (`arabicDigits`); every
  interface number in the app keeps its own form.
- **The surah's name is print, not interface copy**: it is set in the Quranic
  naskh the app bundles (Amiri, OFL, `assets/fonts/amiri/`), in the strip and
  inside the band's cartouche.
- **One script size for the whole mushaf**, computed against a **full page's**
  fifteen lines whatever the page's own count. A full page fills the height
  between the strips; the two eight-line openings keep that size and become a
  **centred block** rather than eight lines stretched over the page with voids
  between them (owner's report, 2026-12-16).
- A **surah band** is the owner's approved artwork, used **verbatim**
  (`presentation/surah_header_band.dart`: the light band in light mode, the
  deep-green and gold one at night), with the surah's name inside its own empty
  cartouche — measured on the file at 0.170–0.830 of its width — and nothing else
  drawn on it. The **basmala** is the print's own mark too:
  `assets/images/basmala.png`, brought from the same repository as the page fonts,
  grey-and-alpha so the page's ink tints it (near-black by day, ivory at night,
  one file). It is never re-typed as app text.
- **Sixteen reader-only themes** (2026-12-26 + four more 2026-12-27):
  فاتح، كريمي، رملي، وردي هادئ، أخضر ناعم، زيتوني هادئ، بحري فاتح، بني ورقي،
  داكن، أزرق ليلي، أرجواني ليلي، أسود نقي، أزرق سماوي، نعناعي، فحمي دافئ،
  عنابي. Each recolours the page paper gradient, ink, header/footer
  underlines and the chrome surface tint; the choice persists in
  `mushaf_reader_theme_v1` and never changes the app-wide theme. Until the
  member picks one, the reader follows the app's light/dark mode. Switching
  needs no reload and never uses a colour filter.
- **The page is never blank while it loads.** `_QcfPageLoading` shows a spinner
  and «جاري تحميل الصفحة» on the page's own paper, and a small weak-signal icon
  once the wait is slow — so an uncached page reads as "downloading", not
  "broken". The one honest connection sentence still appears only when an
  uncached page is opened with nothing reachable.
- One `PageView.builder` over all 604 pages, pinned **left-to-right** on purpose
  (an RTL layout would flip the pager a second time and the three reading
  directions would stop matching their descriptions). Direction is `axis` +
  `reverse` only.
- Pinch to zoom, pan while zoomed, and a **tap that selects** (below). A
  single-finger drag at fit scale still turns the page; a drag that starts on a
  selection handle moves that handle and nothing else. One gesture arbiter,
  documented in the widget.
- The reader is a **route above the shell**, so while it is open the home shell's
  own `PageView` is parked and a horizontal swipe can only ever turn a Quran
  page. See `docs/shell-tabs.md` → *The gate*.

## The reader's chrome

Chrome is a temporary overlay, one decision per control, following the approved
option A (v3 handoff, 2026-12-26):

- **Calm reader surfaces** (`presentation/reader_chrome.dart`): small chrome
  elements carry a light `BackdropFilter` blur (sigma 18), **no drop shadow**,
  one thin luminous border and a restrained theme-tinted gradient. Large
  overlays (`showMushafGlassSheet`: bookmarks, go-to page, reciters, tafsir,
  reading settings) and the floating recitation card use the same shape and
  border on a flat theme-tinted surface with **no BackdropFilter**, keeping
  opening and ticking smooth. Dialogs/barriers still draw none.
- **Top row**: close circle, title capsule («سورة …» + «صفحة N من 604»), and a
  tools capsule (bookmark, share, three-dot) with exactly **6dp** between the
  title and tools capsules. The bookmark tap saves/clears the page and a long
  press opens the saved list; the three-dot button glows emerald when a panel is
  open.
- **Floating progress pill at the bottom**: settings icon, emerald scrubber
  (1–604, no tick marks), and the current page number chip that updates live
  while dragging, not only on release. Touching the scrubber cancels the
  auto-hide timer and releasing restarts it. «إنهاء الورد» remains a gold
  button above the pill only in a wird, only at its last page. The reader uses
  `resizeToAvoidBottomInset: false`; the go-to panel lifts above the keyboard
  and stays visible while typing. The reader enters through a short fade/rise
  route (no scale layer, 240ms) and saves the page at settle and on app pause.
- **Three-dot glass panel** — every item functional: مظهر القارئ (shows the
  current theme), الانتقال إلى صفحة (glass picker with editable «X من 604»
  field, matching surah/juz, 1–604 slider, انتقال/إلغاء), العلامات (bookmarks
  sheet; page and ayah taps navigate), التفسير (tafsir sheet for the page's
  ayahs), التلاوة (starts/stops the existing recitation player on this page),
  نسخ الصفحة (copies the page's plain Quran text with a confirmation), and
  إعدادات القراءة (existing reading settings). There is no «حجم خط الآيات» item.
- **Theme picker panel**: sixteen preview circles with «ع» in each theme's
  ink, label «للمصحف فقط», selected circle carries a gold ring; taps persist
  immediately and keep the panel open to compare themes.
- **Page-turn performance (radical rebuild, 2026-12-31)**: the pager is a
  normal `PageView` with Flutter's own `PageScrollPhysics`; there is no
  `NeverScrollableScrollPhysics`, no manual `jumpTo` on the drag path and no
  custom threshold/velocity equation. One-finger drag belongs to the pager
  alone; pinch zoom and two-finger pan live in a separate layer whose
  `ScaleGestureRecognizer` rejects single-pointer acceptance, and double-tap
  zoom stays on the page's paper tap. A forward quarter-page drag with a natural
  backward rebound on lift can never turn to the previous page (native physics
  snaps to the current page or the next one).
  Each page is **one recorded `ui.Picture`** prepared once (paper, strips, QCF
  lines, surah band, basmala) plus word rectangles computed during that same
  preparation — no per-word `Text` widgets, `FittedBox`es, `GlobalKey`s, or
  post-frame `localToGlobal` measurements. The page body paints the cached
  picture with one `CustomPaint`; selection, bookmark ribbons and the
  recitation wash remain light overlays. A reference-counted LRU (capacity 5)
  owns the pictures and disposes them when no widget references them.
  At settle the two immediate neighbours are prepared fully — pack data, font,
  picture and one throw-away rasterisation via `warmQcfPagePicture` — with a
  shared in-flight build per page/theme/size, and no work for pages two away.
  Work starts only after settle (60 ms idle timer after the initial 320 ms
  route entrance), is cancelled on any drag, and is trimmed on
  `didHaveMemoryPressure`. The viewport cache is 0.25 of a page so both
  immediate neighbours are built at rest while the page after them is not
  built on the first millimetres of a slow drag; the chrome subtree stays
  mounted and is hidden by `IgnorePointer` + `Opacity(0)` (never unmounted or
  rebuilt on drag start, and no `BackdropFilter` paints while moving).
  Constrained widget-test benchmark on the real page/font pipeline (first 12
  frames = 192 ms of a slow drag, runner wall time): before the cache/chrome
  fix `avg 4.51 ms`, `p90 9.02 ms`, `max 16.60 ms` (spike on frames 2–3);
  after the fix `avg 3.66 ms`, `p90 6.88 ms`, `max 12.75 ms` (old spike
  frame 16.60 ms → 12.75 ms max; first frame 5.40 ms → 6.11 ms). Real GPU frame times still require an
  owner device profile. During a drag there is no `setState` on the reader,
  no save/sync/timer tick, no downloader/font/render work; new pages built by
  the viewport during a drag show only the lightweight loading state and defer
  preparation until the drag ends. The glass chrome is a separate
  `ValueListenableBuilder` layer hidden by a `ValueNotifier` during the drag, so
  hiding/showing it rebuilds neither the reader nor the page and no
  `BackdropFilter` is painted over a moving page. Page commits, dwell timers,
  reading position and neighbour preparation all happen at settle or on app
  pause.
  **Font-memory evidence:** `QcfFontLoader` tracks cumulative `loadedBytes`;
  Flutter still has no font unload, so reading N pages accumulates at least
  N+2 families (the two prepared neighbours) at the font manifest's measured
  average 344 KB raw per page (604 fonts = 198.48 MiB raw; average 138.5 word
  `Text` widgets per page before this change vs one picture after). The change
  removes the former extra ±2 font preloads and all per-word widget layout;
  long-session engine font memory is measured on device, not claimed as freed.

## Selection and the floating bar

- **Two taps on an ayah** select that ayah and raise the bar. One tap was too
  eager while reading (owner, 2026-12-17): a page is turned, and the chrome
  raised, far more often than an ayah is marked.
- **One tap** dismisses an open selection; with nothing selected it toggles the
  chrome. It answers after the double-tap window (260 ms), because on a word it
  may still become a selection — the page detects the pair itself rather than
  registering Flutter's recogniser, which would take every tap, and a zoomed
  page's drag, out of the page's own gesture handling.
- **Two taps on the page's own paper** (no word under the finger) are the reader's
  fit ↔ 2.4× toggle; a selection is cleared on the way, so a zoom never leaves a
  stray mark.
- Two **handles** extend and shrink the selection **ayah by ayah**; they grow
  while being dragged, a handle dragged past the page edge keeps extending
  instead of letting go, and each handle carries a **finger-sized touch area**
  around its small visible circle, so it is easy to catch and easy to move.
  A drag targets whole ayah spans on a line — reaching the middle of an ayah
  (even over the spaces between its words or its verse marker) is enough to
  select the whole ayah — and the final pointer position is committed when the
  finger is lifted (owner, 2026-12-29).
- **A drag is anchored** (owner's report, 2026-12-16c). The end that is not being
  dragged is taken **once**, when the gesture begins, and is never re-derived
  from the selection as it changes — that is what used to let both ends move at
  once. Crossing the anchor flips the range without moving it. The picker weighs
  the **line** before the word, so a finger dragged down the page lands on the
  ayah under it rather than on whatever is nearest in a straight line.
- **The selection is its own listenable** (`_selectionNotifier`): a drag redraws
  a wash and two handles, never the eighty text runs the page is made of, which
  is what makes the gesture smooth.
- The selection is an `AyahSelection` — whole ayah locations, never characters.
  A page is glyph codes, so the readable text is the pack's plain `text` field
  and never what is painted. `presentation/ayah_selection.dart` holds the model,
  the palette and the bar.
- The bar is **cream with an emerald accent in light mode and deep green in
  dark** — never an emerald ground in light (owner, 2026-12-16) — and carries
  «تفسير» · «نسخ» · «مشاركة» · «علامة» · «إغلاق». No diamond, square or line
  motif. It is a `Wrap`, so a narrow phone or a large system font moves the
  actions onto a second line instead of clipping them.
- Every drawn word's rectangle is **measured** from the render tree, with both
  corners converted as points, because the words sit inside a `FittedBox` that
  scales at paint time. The words are measured against the page's own `Stack`,
  which carries the key they are converted into — without it every rectangle is
  empty and nothing can be selected at all (which is exactly what shipped once;
  `test/features/mushaf/qcf_page_selection_test.dart` now holds it down against
  the real pack).
- **Copy uses the plain Unicode text**, with the reference, never the glyph
  codes.

## Bookmarks

Two kinds, both device-local (shared preferences, no server schema, no sync):

- a **page bookmark** (the top bar) — "come back to this page";
- an **ayah bookmark** (the bar's «علامة», which marks every selected ayah and
  clears them again when all are already saved) — "come back to this verse".

A bookmarked ayah's line carries a **slim emerald ribbon in the page's own
margin**, never over a word. The bookmarks sheet (`mushaf_sheets.dart`) is the
same frosted glass as the reader chrome, with distinct page and ayah sections,
round leading glyphs, pill counts and clear glass rows. Both the Mushaf tab and
the reader pass an ayah tap handler: a saved ayah opens its page and selects
the ayah (including same-page seed updates), resets zoom and raises the
selection bar; the tab entry resolves the ayah's page through the QCF index
before opening the reader. Each ayah row has its own delete.

## Sharing

- **The page**: captured from the page's own `RepaintBoundary` — the paper, the
  surah band, the basmala and the lines, and **never** the chrome or the
  selection bar — at `pixelRatio: 3`, so the shared image is the page the member
  is looking at. Nothing is appended around it: the shared image is the full
  clean page alone — no footer, margin, watermark or QR badge. The export
  verifies the PNG is whole and says one honest sentence when it is not; the
  share payload is the PNG alone (no caption or subject).
- **An ayah**: `presentation/share_ayah_card.dart` renders a card — the selected
  ayahs in their own page font (verse-end medallions included), their reference,
  one gold hairline, the smaller unified QR badge (classic 29×29 square blocks
  with a vertical emerald gradient, solid rounded finders, large centred app
  icon, no border or wave), and the tagline. It is painted with a `PictureRecorder`, not captured
  from a widget, so the export cannot depend on what happens to be on screen and
  its geometry can be tested. **The card is the image** (owner, 2026-12-16c):
  the paper runs edge to edge with no inner rule and no letterboxing, and the
  whole composition is centred — so a short ayah keeps a card of its own
  proportions instead of being pushed to the top of a void. The share payload is
  the PNG alone.

## Tafsir

The bar's «تفسير» opens the selection's explanation in a sheet that slides over
the page. The books are **bundled**, so an explanation is read with no
connection at all — like the printed page itself.

- **Two books, both unmodified** (`assets/tafsir/`, generated by
  `tool/build_tafsir_pack.mjs` from QuranEnc):

  | id | book | publisher | edition |
  |---|---|---|---|
  | `moyassar` (default) | التفسير الميسر | مجمع الملك فهد لطباعة المصحف الشريف | إصدار ١.٠.٠ |
  | `mukhtasar` | المختصر في تفسير القرآن الكريم | مركز تفسير للدراسات القرآنية | نسخة 2026-12-16 |

  QuranEnc publishes no version number for المختصر, so its **edition is the date
  its snapshot was taken** rather than an invented number. Both name their
  publisher, their edition and `QuranEnc.com` — in the sheet's quiet footer and
  in the former About sources section (now moved to the website) — which is what
  the source's terms require. The
  text is stored exactly as published; the builder refuses an empty entry, one
  carrying markup, one the printed pack does not carry, and a corpus that is not
  the whole 6,236 ayahs.
- **The registry is data** (`data/tafsir_source.dart` +
  `assets/tafsir/manifest.json`): the picker, the footer and About all read it,
  so a third book is a folder, its files and one manifest entry — no app change.
  Ibn Kathir, al-Tabari, al-Sa'di and the rest are **not** bundled; they arrive
  later as on-demand downloads behind the same registry.
- **Keyed by location, never by page.** `TafsirStore.ayah(source, surah, ayah)`
  is a lookup on `surah:ayah`, so an ayah the printed mushaf splits across two
  pages still reads as one, complete explanation.
- **The sheet** (`presentation/tafsir_sheet.dart`, approved v4 2026-12-26) is
  a content-sized reader sheet (flat theme surface, no blur; max 78% height)
  over the dimmed mushaf: ONE ayah
  at a time in the Quranic face (Amiri) on a clean flat card with a small gold
  number medallion, and its tafsir typeset justified with comfortable line
  height and key phrases highlighted emerald (faith/action) and gold (mercy/
  reward). The header carries «التفسير» + the surah name at the start and a
  scalable source-selector capsule (short labels from the manifest, e.g.
  الميسّر/المختصر) beside copy/share at the top; no repeated reference pills or
  per-ayah labels. Selected/page ayahs navigate with small numbered dots and two
  arrows in RTL order (no big prev/next buttons). Copy/share act on the shown
  ayah + its tafsir + source, with the selected book named as such (الميسّر /
  المختصر). Switching books re-reads the same position. Large system fonts wrap
  rather than overflow.
- **The ayah inside the sheet is the Quranic face** (Amiri) in the pack's own
  fully vocalised text — the same words, never re-typed by us — because a sheet
  is a reading surface, not the printed page: a glyph is meaningful only in its
  own page font, and a page font that happens not to be loaded must never leave
  the ayah unreadable. (The page itself still draws its own glyph stream.)
- **The publisher, the edition and the corpus's terms are not in the sheet.**
  They live in the website copy (formerly About → «المصادر والتراخيص»):
  a member reading an explanation does not need a rights line between them and
  the text. The **copied and shared** text keeps them, because a passage that
  leaves the app must carry its source.
- Nothing here touches the server — no table, no job, no realtime channel.

## Recitation

The bar's «استماع» plays the selected ayah and carries on from it. All of it
follows the voice: each surah is played as **one continuous file**, seeked to the
ayah the member asked for, and the highlight is read from that same document's
word timings — so the mark and the voice cannot drift apart, and ayah after ayah
flows with no gap.

- **Forty-four reciters**, bundled as a list
  (`data/recitation_reciters.dart`), never fetched — and **verified per reciter**
  against the source itself, chapter by chapter, because the owner asked for «as
  many as the source properly supports» (2026-12-16c). The picker groups them by
  what the highlight will do and carries a search field.
- **Word timings, with an honest fallback.** `kWordReciters` (twenty-two)
  carry a window for **every word** of every surah, so the mark moves with the
  spoken word: العفاسي · السديس · عبد الباسط (مرتل، مجوّد) · الشاطري · الرفاعي ·
  الحصري (مرتل، المعلّم) · المنشاوي (مرتل، تعليم الأطفال) · الشريم · الدوسري ·
  الطنيجي · خالد الجليل · هادي توري · إسلام صبحي (١٠٩ سور) · منصور السالمي ·
  محمد اللحيدان · محمد أيوب · محمد المحيسني · رعد محمد الكردي · بدر التركي.
  The last seven come from MP3Quran v4
  (`ReciterSource.mp3quran`), which carries word timings per surah; عبد الرحمن
  مسعد is not offered because no free source carries verified timings for him.
  `kAyahReciters` (twenty-two) carry the ayah's window only — القاسم · الغامدي ·
  فارس عباد · سهل ياسين · بوخاطر · العجمي · البدير · عزيز عليلى · مصطفى إسماعيل ·
  الطبلاوي · القطامي · المطرود · نعينع · العلاقمي · السويسي · البنا · عبد الله
  علي جابر · المعيقلي · بندر بليلة · الجهني · بصفر · محمد جبريل — so their
  recitation marks the **whole ayah**. These stream from MP3Quran with its own
  `ayah-timings` (same recording, so the selected ayah always starts exactly
  there); Aziz Alili remains on QuranCDN, whose timings were verified
  consistent with his audio. A word is never invented from an average pace.
  المنشاوي's *mujawwad* entry is deliberately absent: its audio answers 404 at
  the source itself, and the app does not offer a reciter a member cannot hear.
- **A reciter can also be downloaded whole** (owner, 2026-12-16c): Settings →
  القراءة → «تحميل القراء» (`presentation/downloads_screen.dart`, state in
  `application/recitation_downloads.dart`, bytes in
  `data/recitation_audio_store.dart`). One reciter at a time — this is a
  free-tier app, and three parallel transfers against one source is not a
  feature — surah by surah in mushaf order, skipping what is already stored (so
  a cancelled download is cheap to take up again). The sizes come from the
  source's own catalog (one small request per reciter, cached), never from a
  guess. Each file is written to `.part` and renamed only when it is whole, and
  a surah's timings document is fetched with its audio, so a downloaded reciter
  **highlights with no connection too**. **A killed download resumes**: the
  `.part` is continued with an HTTP `Range` from the byte it stopped at, a
  source that answers `200` to a ranged request (the whole file) is written from
  the start rather than appended to a part it does not match, and a `416` — a
  part already as long as the file — starts that surah over.

  **The transfer is the only authority on completeness.** Every byte the response
  promised must have arrived, or the part stays for the next attempt; the length
  is deliberately *not* compared with the size the source's catalogue reports,
  because those figures are stale in both directions (Al-Fātiḥa: 839,808
  catalogued against 793,327 served; Āl ʿImrān served *larger* than its entry).
  Comparing them refused every surah after it had already been fetched, so
  «تحميل القراء» downloaded **nothing at all** until 2026-12-17 — the figures are
  a label, not a check. A timings hiccup is not a failed surah either: the audio
  is what the member asked for, and the highlight is fetched from the network
  when they listen.

  Sizes are the **whole Qur'ān** — 114 files, about fifteen hours, 1.6 GB for
  al-ʿAfāsy and 2.5–3.3 GB for others — and the row says so («صوت المصحف كاملاً
  ≈ …»). The progress bar counts **surahs**, with the surah in flight adding its
  own share from the length the transfer reports, so a finished download reads
  100% instead of stopping short. The player prefers the stored file; deleting a
  reciter asks first and shows what it frees.
- **The hosts were audited for a blocked network** (owner, 2026-12-16d, after
  testing the app on a Syrian line himself): the timings/catalog API is
  `api.qurancdn.com`, and the audio files are served by
  `download.quranicaudio.com`, which answers as **BunnyCDN** — a global CDN, not
  GitHub — and supports HTTP `Range` (`206`, measured, which is what the resume
  above uses). No recitation path — streamed or downloaded — touches
  `github.com`, so nothing here stalls where GitHub is blocked.
- **Nothing is rehosted.** The audio streams from the recitation service; the app
  caches only the small timings document (`data/recitation_store.dart`: memory
  and disk), so a surah listened to once plays and highlights with **no
  connection at all**. A cached document is a cache *hit*, not a stale guess: it
  is the same recording.
- **The player is a floating card** (`presentation/recitation_card.dart`,
  owner 2026-12-16c): it **floats over the page and takes no space from it** —
  the page keeps the whole screen — and the member **drags it anywhere**, its
  place kept on the device as a fraction of the free space so it survives a
  restart and a rotation. Its header names the surah on the right and the ayah
  number beneath it (with the Lucide headphones icon in the circle beside it),
  without repeating the reciter name; the reciter is selected through a
  **named button of its own** — a pill with the listen icon on the right
  (RTL), the centered reciter name, and the chevron on the left — because
  tapping a sheikh's name was a button nobody could guess. It holds play/pause
  and one ayah either way — mirrored for RTL: previous on the right with a
  right-pointing icon, next on the left with a left-pointing icon — and
  carries a hairline of the ayah's progress. Only
  the last chosen reciter is persisted on the device
  (`mushaf.recitation.reciter`) so listening again after a restart opens the
  same reciter; no verse or location is saved, and starting a new verse always
  seeks to that verse (stale old-position ticks are ignored until the seek
  lands). A word-timed reciter keeps the last word through breaths and pauses
  instead of flashing the whole ayah; an ayah-timed reciter washes the whole
  ayah continuously per line, never as separate boxes around each word. It is
  drawn above the mazayada strip and keeps the reader's bottom bar clear, so a
  freshly placed card never lands on the chrome.
  The flat theme-tinted card (no backdrop blur) gives the reciter a full-width
  named pill and keeps a visible progress track at the bottom. The sheet
  behind it (`presentation/reciter_sheet.dart`) is lazily built (only visible
  rows and portraits are created), says beside each name whether it reads word
  by word or ayah by ayah, and has a search field; every reciter has a portrait
  image link so no row falls back to a blank placeholder. A first owner-less
  idle snapshot from the native service starting up is ignored, so the card no
  longer flashes and vanishes on the first tap. It sits outside the auto-hiding
  chrome: a recitation is a state, not a menu.
- **The page follows the voice.** `RecitationController.cursor` is a
  `ValueNotifier<RecitationCursor?>` — the ayah and the word — and the page's wash
  listens to it **alone**, so five word changes a second never rebuild a page.
  The reader watches the *ayah* only (`select((state) => state.location)`) and
  turns the page when the recitation crosses it.
- **An ayah split across two pages** still highlights the right word: the page
  counts from the **ayah's** first word, not the page's (`QcfPageView` resolves
  the offset from the pack).
- **Background playback** with a media notification and lock-screen controls
  through the native Media3 `MediaSessionService` + ExoPlayer
  (`KhatwaPlayback.kt`), not `just_audio`. `MainActivity` is the standard
  `FlutterActivity` (its display-fix reader untouched); the service posts the
  `khatwa_media_playback` channel card with **surah** previous/next (custom commands handled by Dart and
  generation-guarded), play/pause and stop, and shows the reciter's free portrait (or a painted name card).
  The position ticker runs only while audio is playing.
- One typed failure (`RecitationUnavailable`) becomes one clean sentence
  («تعذّر تشغيل التلاوة الآن.») with «إعادة المحاولة» — never a host, a code or a
  tier. Attribution lives on the website copy; the About section was removed.

## Search

The Mushaf tab's **بحث** answers **several kinds of question** (owner,
2026-12-17: «البحث عن آية يدعم عدّة أنواع»), decided by one pure function,
`parseMushafQuery` in `data/mushaf_metadata.dart`:

| what is typed | what it means |
|---|---|
| words («الرحمن») | the āyah text search, as below |
| «البقرة», «البقره», «36» | that surah — the list below filters to it |
| «البقرة ٢٥٥», «2:255», «٢:٢٥٥», «سورة البقرة آية ٢٥٥», «البقر ٥» | that āyah, opened on its page **with the āyah marked** |
| «الجزء ٣», «جزء 3» | the juz's first page |
| «صفحة ٣٠٠», «ص ٣٠٠», «300» (above 114) | that page |

An āyah, a juz and a page each get **one card that goes straight there**, because
they have no list of their own; a surah does not, because the surah list *is* the
navigator. An āyah reference is resolved through the printed index
(`qcfAyahAt`), which is the only thing that knows which page an āyah falls on,
and a reference the surah does not have («الفاتحة ٩») stays a text query instead
of jumping into nothing.

Every comparison is **folded** (`normalizeArabicForSearch` in
`data/qcf_text_index.dart`): no diacritics or Quranic marks, no tatweel, no hamza
forms (أ إ آ ٱ → ا, ؤ → و, ئ → ي, a bare ء dropped), «ة» = «ه», «ى» = «ي», and —
new in this round — **Arabic-Indic `٠-٩` and Persian `۰-۹` digits read as Latin
ones**, so «٢:٢٥٥» and `2:255` are one reference, and **Latin folded to one
case**. The index folds the same way, so a member may type `الله`, `ألله` or
`اللّه` and find `ٱللَّهِ`.

`data/qcf_text_index.dart` is the index: the pack *is* the index, because a page
file already carries the plain `text` of every word it prints, so the whole Quran
costs one pass over the 604 bundled pages — no server, no new table and no second
copy of the text in the APK. An ayah whose words are split across two printed
pages is **joined**, so a hit is never a fragment. The query and the index are
folded the same way (`normalizeArabicForSearch`: no diacritics, no Quranic marks,
no tatweel, no hamza forms, «ة» = «ه», «ى» = «ي»), so a member may type `الله`
and find `ٱللَّهِ`. A query shorter than two letters is never searched — the
repo's own rule against a lone character.

The pass is **warmed when the Mushaf tab opens** (`qcfSearchWarmupProvider`) so
the first keystroke is not the one that pays for it. A tap on a hit opens the page
with that ayah **selected**, through the same selection state the reader uses.

## The Mushaf tab

Three browsing sections — **السور** (114), **الأجزاء** (30) and **الصفحات**
(604 **page tiles**) — and every cell opens the one reader at its page.

The section’s search is a **pure rule**, `mushafSurahMatches` in
`data/mushaf_metadata.dart`: a surah matches when its name contains the query
(folded, so diacritics and hamza forms do not matter), or when the query is the
surah’s own number, or a page printed inside it — tested without a screen, with
the tab passing its own localised names in. The مكية/مدنية filter is the tab’s
own and never changes the rule.

The page tiles are pure text drawn in Khatwa's own type: the page number and the
surah (or surahs) printed on it, from `mushafSurahsOnPage` in
`data/mushaf_metadata.dart`. Every tile reserves the same two-line label slot
and padding (with tighter 8dp gaps) so one-surah and three-surah pages align;
the grid's tile height follows the member's text scale instead of clamping or
clipping the names. **No thumbnail, no image, no font load** — a page's
script means nothing outside its own page font, so a live preview would cost a
download and a family load per cell to say what one line of text says exactly.

The shared `_Pressable` wrapper uses `StackFit.passthrough`, so the visible card
in every grid cell (الصفحات، السور، الأجزاء) receives the grid's tight cell
constraints and fills exactly the same width/height as its press/ripple area;
page tiles keep the page number and surah names centred in that full cell. There
are no dead gaps around a narrower card, and the fix applies to all three grids.

The bookmarks are **not** a fourth tab: they are one bottom sheet
(`mushaf_sheets.dart`), opened from the quick tools row or from the reader. The
same file owns the shared go-to-page sheet the tab and the reader both use.

The numbers (start page, ayah count; juz start pages) come from
`lib/features/mushaf/data/mushaf_metadata.dart`, embedded in code — 114 + 30
entries, covered by a unit test — and the **names** come from `lib/l10n`
(`mushaf*` keys), so the tab stays i18n-ready.

## The reading position

Two separate ideas, never mixed (owner, 2026-12-31):

- **Computed reading position — «اقرأ الآن»:** the last page that completed its
  continuous **25-second dwell** and was counted (wird, mazayada or free
  reading), or the wird's own start when no page of it has been counted. Only
  this moves `reading_positions` (`my_reading_position` / `set_reading_position`,
  account-wide, private table) and `MushafReadingPosition` (device-first,
  account second, pending offline retry). It carries a `scope` (`assignment id`
  for a wird/mazayada page, `free` for free reading): a counted page from an
  older assignment (new day, switched group, new khatmah) falls back to the new
  assignment's start; the same assignment keeps its backward re-reads and
  mazayada pages (e.g. 120). Legacy rows without scope are treated as browsing,
  not proof of reading. Fast flipping, page turns, exiting or pausing never move
  it; only a finished 25-second dwell does.
- **Browsing position — «تابع من حيث وقفت»:** the last page flipped to/stopped
  on, even briefly. It is device-local per account (`mushaf_browse_v1:<userId>`,
  `MushafBrowsingPosition` near the Mushaf tab) and never touches reading
  position, wird pointer, points or consistency. The Mushaf tab hero and continue
  action use it; «آخر قراءة» and the go-to sheet prefer the counted reading
  position. Surah/juz/search still open the exact page named.

The private `reading_positions` row is one per `profiles.id`, revoked from both
client roles. On the phone, `MushafPrefsStore` keeps page, moment, scope and
whether the account has heard; two accounts on one device never share a
position.

## Downloads: the fonts, and the silent sweep

The **layout pack is bundled**; only the **page fonts** are downloaded, one small
chunk per page.

- `data/qcf_pack_store.dart` keeps one Brotli file per page in a **versioned
  folder** under the app's *support* directory (never the OS cache, which
  Android may clear). A page that has landed is served from the phone forever:
  not re-fetched by an open, a restart or an APK update.
- Each font has a stable URL and a **mirror chain** (jsDelivr → Statically →
  GitHub raw → two backups), tried in order, at a **pinned upstream commit** so
  a later edit upstream cannot change our build. A fetch checks the chunk's
  **SHA-256 against the bundled manifest** and installs it with an atomic rename;
  a corrupt or truncated answer is thrown away and fetched again.
- `data/qcf_downloader.dart` is the silent sweep:

  1. the page on screen, 2. the rest of today's wird, 3. the page's neighbours,
  4. everything else in page order.

  Three chunks are in flight at once; the on-screen page is fetched outside that
  limit, so it always pre-empts the sweep. After a failure the **whole sweep**
  waits (30 s, doubling to 10 min, plus jitter, reset on the first success)
  instead of walking the whole mushaf against a dead connection. The **queue is
  derived from the disk** — "every font not stored yet" — so an interrupted
  session resumes exactly where it stopped across a background kill, a restart or
  a reboot, and there is no queue file that can go stale.
- **The sweep survives the member leaving the app.** `QcfDownloadService` is an
  Android foreground service with a live progress notification: Dart owns the
  queue and the bytes, Android only holds the process and shows «تحميل القرآن»
  with a bar in the shade. It is fail-soft — a refused background start on
  Android 12+ is swallowed and the sweep simply continues in-process — and it
  appears exactly as long as the sweep runs.
- **The member can answer it from the shade** (owner, 2026-12-16c): the
  notification carries «إيقاف مؤقت»/«متابعة» and «إلغاء», and those taps travel
  back through the same `khatwa/download_service` channel to the queue
  (`QcfDownloader.pause`/`start`/`cancel`). A **held** sweep keeps its
  notification — it is a state, not an end, and the text says «التنزيل متوقف
  مؤقتاً» — while a **cancelled** one takes it down and leaves what landed. `pause`
  is deliberately not `running = false`: the shade has to know the difference.
  The page on screen is unaffected either way, because it goes through
  `fetchNow` outside the sweep.
- **The Settings row answers the press too.** It starts the sweep and says so at
  once — a toast, a spinner in the row, a bar that moves — and while it runs it
  offers the same pause/resume the shade does, so a member looking at the app
  never has to reach for the shade to stop it. Tapping it once the mushaf is
  complete says so instead of doing nothing (owner's report: "no response to the
  press, only a notification").
- There is **no** Wi-Fi rule, no prompt, no banner and no percentage anywhere
  except the one Settings row and the notification. The one connection notice in
  the app appears when it is true and blocking: an **uncached** page opened with
  nothing reachable.

Settings → **القراءة** shows one quiet row, **«تحميل القرآن»**: completion out of
100 and a slim bar, tappable to start or continue the sweep. It is the only place
the download state appears.

## The retired page images

The reader used to download 604 PNGs. They are gone: `MushafPageStore`, the PNG
sweep, the night colour filter and their providers were deleted, and
`lib/core/bootstrap/retired_page_images.dart` runs **one sweep at startup** that
deletes the retired `mushaf_hafs_v1` folder (up to about 120 MB on a phone that
had fetched it) and records that it ran, so a folder an older build re-creates is
swept again on the next launch. Reading position, bookmarks, direction and
reminders are preferences and are untouched.

## Files

```
lib/features/mushaf/
  data/qcf_pack.dart               models, the 15/8 line grid, the font mirrors
  data/qcf_data.dart               the bundled pack, read a page at a time
  data/qcf_pack_store.dart         the Brotli font store, SHA-256, atomic install
  data/qcf_downloader.dart         the priority sweep (disk-derived queue)
  data/qcf_download_service.dart   the Android foreground service + its mirror
  data/qcf_font_loader.dart        one engine family per page, loaded on demand
  data/qcf_text_index.dart         the whole Quran's plain text, for search
  data/tafsir_source.dart          the tafsir registry (books, publishers, editions)
  data/tafsir_store.dart           the bundled books, read a surah at a time
  data/recitation_reciters.dart    the verified reciters (44), and which read word by word
  data/recitation_timings.dart     one surah's audio, its ayahs and their words
  data/recitation_store.dart       the timings document, fetched once and kept
  data/mushaf_metadata.dart        the 114 surahs + 30 ajza' (numbers only)
  data/mushaf_run_store.dart       the wird run's own local note
  data/reading_direction.dart      the three options and their pager mapping
  application/mushaf_providers.dart  the reading direction
  application/qcf_providers.dart   the runtime, the ayah search, the warm-up
  application/tafsir_providers.dart  the store and the registry
  application/recitation_controller.dart  the player, and the word cursor
  application/recitation_downloads.dart   the one download at a time, and its state
  data/recitation_audio_store.dart        a reciter's audio on the phone
  application/wird_reading.dart    the sequential-reading rule
  presentation/mushaf_reader_screen.dart  the one reader
  presentation/qcf_page_view.dart         the page, its frame, selection, wash
  presentation/surah_header_band.dart     the approved band, and the name in it
  presentation/ayah_selection.dart        the selection model, palette and bar
  presentation/tafsir_sheet.dart          the selection's tafsir, and the picker
  presentation/recitation_card.dart       the player: a card the member places
  presentation/downloads_screen.dart      Settings → تحميل القراء
  data/recitation_reciters.dart           the verified reciter list
  data/recitation_timings.dart            the source, its documents and the catalog
  presentation/reciter_sheet.dart         the reciter picker
  presentation/share_ayah_card.dart       the ayah card, painted
  presentation/mushaf_share_image.dart    the page export (boundary → PNG)
  presentation/open_mushaf_reader.dart    the one entry point
  presentation/mushaf_tab_screen.dart     the tab (سور / أجزاء / صفحات / بحث)
  presentation/mushaf_names.dart    the 114 names, from l10n, and the digits
  presentation/mushaf_sheets.dart   bookmarks + go-to-page
assets/qcf/                        the bundled pack (604 page files + manifest)
assets/tafsir/                     the bundled books (2 × 114 files + manifest)
assets/images/surah_header_*.png   the owner's approved band (light / dark)
tool/build_qcf_pack.mjs            regenerates and validates the pack
tool/build_tafsir_pack.mjs         fetches and validates the tafsir corpus
```

The bookmarks and the last-read page stay in `lib/logic/providers/
mushaf_reader_provider.dart` (they are device state, not page storage), and the
device's own copy of them in `lib/logic/services/mushaf_prefs_store.dart`.

## Reading direction

Settings → القراءة → **اتجاه التمرير**, three options with an icon and a
one-line description each:

| Option | How the reader advances |
|---|---|
| تمرير إلى الأسفل | vertical pager, swipe up for the next page |
| تمرير إلى اليمين (**the default**) | horizontal pager, reversed, so a swipe right advances |
| تمرير إلى اليسار | horizontal pager, so a swipe left advances |

It is a device-local preference (restored on launch, never synced), it applies to
the one reader everywhere, and it takes effect the next time the reader opens.
`test/features/mushaf/mushaf_reader_test.dart` performs each swipe in the
**Arabic locale** and asserts which page it lands on, for all three modes.

## Device checks

1. **Cold open**: the reader shows «جاري تحميل الصفحة» on the page's own paper,
   then the page in QCF script. Page 1 and page 2 have 8 lines; page 76's 15th
   line is An-Nisa's band; page 604 carries three bands and three basmalas.
2. **Turn pages**: each new page loads quietly; the wird's pages are fetched
   first; the previous page stays until the next is ready.
3. **Kill and reopen mid-download**: the sweep resumes where it stopped.
4. **Leave the app**: the «تحميل القرآن» notification keeps counting in the
   shade and the download continues.
5. **Settings → القراءة**: the row shows completion out of 100 and moves;
   tapping it continues the sweep; at the end it reads «مكتمل».
6. **Selection**: a single tap toggles the chrome and does not select; a double
   tap selects the ayah; drag each handle to extend ayah by ayah, across lines;
   «نسخ» gives the plain text with the reference; «مشاركة» gives the card.
7. **Bookmarks**: «علامة» marks the selection and a ribbon appears in the margin;
   the sheet lists the ayah, jumps to it with the ayah selected (including when
   the ayah is on the page already open), and deletes it. A page bookmark jumps
   to its page.
8. **Search**: type `الرحمن` — the ayah results appear and a tap lands on the page
   with the ayah highlighted. A single letter is not searched.
9. **Grid**: الصفحات shows 604 tiles with page numbers and surah names; the last
   page names the three short surahs.
10. **Share**: «مشاركة الصفحة كصورة» gives the clean page alone with no chrome,
    selection, footer, margin or QR; the ayah card carries the reference, the
    tagline and the smaller QR badge (29×29 blocks, large centred icon, no
    frame, wave or name). Both send the image alone.
11. **Reader chrome + menu**: tap the page to show the floating glass top row
    (close, title capsule, tools with a 6dp gap) and progress pill; open the
    three-dot panel and exercise all seven items (appearance, go-to page field/
    surah+juz/slider, bookmarks, tafsir, recitation toggle, copy page, reading
    settings). Copy page confirms with a toast.
12. **Reader themes**: pick each of the sixteen themes — paper, ink, header/
    footer underlines and chrome surface change only inside the reader, the
    selected circle has a gold ring, and the choice survives closing/reopening.
    The app theme stays unchanged.
13. **Tafsir sheet v4**: select an ayah and tap «تفسير» — content-sized sheet
    over dimmed mushaf, one ayah in Amiri with gold number medallion, source
    capsule الميسّر/المختصر beside copy/share, highlighted tafsir, and
    previous/next arrows in RTL order. The arrows cross pages and surahs through
    the whole Quran; the ayah card and number animate on each move. Switch books
    and navigate; copy/share act on the shown ayah.
14. **Page turn feel**: turn pages quickly — the page follows the finger 1:1
    with no warm-up burst, chrome steps aside during the drag and returns on
    settle; position saves on settle and on app pause; opening the reader is a
    quick fade/rise without a freeze.
15. **Type and tap**: open go-to page and tap the field — the keyboard appears
    and the panel stays visible above it; drag the progress scrubber and watch
    the page number update live before release.
16. **Live reading (25s, 2026-12-31)**: open a backlog assignment, read a page
    for 25 continuous seconds (one cancellable timer; leaving earlier cancels
    and returning restarts). The page behind the completion window never counts
    while the dialog is open; «إنهاء الورد» leaves it uncounted and «مزايدة»
    starts its 25 seconds from that press. Extra pages read outside the
    assignment count on the pages board (uncapped), and turning back never
    removes a page already counted.
15. **Storage**: after the update, the retired `mushaf_hafs_v1` folder is gone
    and the phone has not kept two copies of the mushaf.
16. **The tab's four sections** (سور / أجزاء / صفحات / بحث) all open the right
    page, and nothing in them loads a page font.

## Sequential reading and the completion card (updated 2026-12-19)

`WirdReading` keeps the sequential rule but restores the completion card on
any page beyond the daily portion:

* the reader counts its own opening page (when it opens at the wird's first
  page), so the very first page turn advances the run instead of being read as
  a jump;
* a page inside the portion counts only when it is the one after the page
  already read; skipped pages are never credited and cannot make
  `isComplete` true;
* **reaching any page beyond the portion's last page** sets `passedTheEnd` and
  raises the same two-action card — «إنهاء الورد» or «مزايدة» — even if the run
  was not read in full;
* the card chooses its copy honestly: «أتممت وردك اليومي» when `isComplete`,
  and «وصلت إلى ما بعد ورد اليوم» otherwise, with the same two answers;
* the old `mushafJumpNotReading` toast is gone. It had been added with the
  sequential rule and, because the opening page was never counted, appeared on
  the first ordinary turn and replaced the card;
* opening outside the wird still clamps the session to the wird's own first
  page (or the server's current page when it is inside the range); the saved
  account position is never used to open or seed a wird.

## 1.3.10 — قرّاء جدد، صور، أزرار السورة، وشريط التقدم (2026-12-20)

* **القائمة الآن ٤١ قارئاً:** ١٩ بكلمة بكلمة و٢٢ بآية بآية. أُضيف من
  MP3Quran v4 (بمواقيت كلمة بكلمة موثّقة): **إسلام صبحي** (١٠٩ سور متاحة،
  القائمة تعرض المتاح فقط)، **منصور السالمي**، **محمد اللحيدان**،
  **محمد أيوب**. عبد الرحمن مسعد لم يُضف: لا يتوفّر له مصدر مجاني موثوق
  بمواقيت آيات/كلمات (Way2Quran يوفّر الصوت فقط)، والقائمة لا تعرض قارئاً
  بلا مواقيت لأن التتبّع والانتقال للآية يصيران تخميناً. صور القرّاء من
  QuranCDN وWay2Quran.
* **مصدر ثانٍ:** `ReciterSource.mp3quran` في `Reciter` يحمل `sourceId` وقاعدة
  الصوت وقالب الملف وقائمة السور؛ `RecitationStore` يقرأ وثيقة
  `word-timings` من `api.mp3quran.net/v4` ويحوّلها إلى `RecitationTimings`
  (آية وآية + كلمات) بنفس الكاش والتخزين، و`RecitationAudioStore` يبني كتالوج
  التحميل من بيانات القارئ. التحميل يعتبر القارئ مكتملاً عند عدد سوره المتاح
  (١٠٩ لإسلام صبحي)، وحجم غير المعروف يظهر «حجم غير معروف» بدل 0 MB.
* **الإشعار:** السابق/التالي ينتقلان سورة كاملة، وبطاقة الإشعار تعرض صورة
  القارئ أو بطاقة اسم مرسومة عند غيابها. شريط القارئ العلوي يقيس التقدم داخل
  **الجزء الحالي** بدل 604 صفحات (كان نصف بكسل تقريباً عند الصفحة 3)، وشريط
  تقدّم الآية في بطاقة التلاوة أصبح 3px بعرض كامل.


## 1.3.0 — إصلاح أزرار الإشعار (2026-12-20)

* **حارس التنقل:** أُضيف حارس جيل في `RecitationController` يلغي الطلبات
  القديمة عند الضغط السريع، وحالة تشغيل مقصودة `_playWanted` تحافظ على
  التشغيل أو الإيقاف أثناء الانتقال. في 1.3.0 جُرّب جعل الزرّين ينتقلان آية
  آية، ثم أُعيد في استبدال الإصدار 1.3.0 (+31) إلى الانتقال بين **السور
  كاملة** بناءً على طلب المالك، مع الإبقاء على الحارس وإصلاح الاتجاه
  المعاكس.


## 1.3.0 (+31) — استبدال الإصدار: السابق/التالي بين السور (2026-12-20)

* **الانتقال سورةً كاملة:** زرّا الإشعار «السورة السابقة» و«السورة التالية»
  ينتقلان إلى السورة المجاورة من أولها، مع الحفاظ على حالة التشغيل أو
  الإيقاف. أُزيلت معالجة الآيات الأصلية التي أُضيفت في 1.3.0.
* **الثبات:** يُثبَّت هدف الانتقال قبل انتظار جلب مواقيت السورة، ويُلغي حارس
  `_navigation` أي طلب قديم، فلا تضيع الضغطة السريعة ولا تنعكس الوجهة.
  بطاقة التلاوة العائمة ما زالت تنقل آيةً آية وتنتقل للسورة المجاورة عند
  الطرف.

## Ranking V3 — pages credit on completion + live reading (2026-12-26/27; dwell updated to 25s on 2026-12-31)

> **2026-12-31 update:** the dwell is now **25 continuous seconds** for every
> page (opening, turn, jump), using one cancellable Timer per page — no periodic
> ticker and no per-second setState. Leaving cancels; returning restarts. The
> completion-window page is not counted while the dialog is open: finish leaves
> it uncounted, mazayada starts the timer from that press. The five-second
> notes below are historical (2026-12-26/27).

Finishing/marking the wird and completing a bid credit their pages immediately
on the server, however the member read (in-app or from their own mushaf). The
reader additionally credits a page it actually shows only after the member
stays on that page for **five continuous seconds** (a jump, quick turn, or app
pause cancels the timer); «أنهيت وردي» never needs that timer. Live pages inside
the assignment count toward due-page points; live pages outside the assignment
range count as extra pages on the pages board/ranking and are never removed by
turning back to an earlier page. The server counts each page once per
member/day across all groups, and the legacy `record_page_display` RPC is a
harmless no-op for older installed clients. The points/counters live in the
Ranking V2/V3 economy (`docs/points-economy.md`); past completions blocked by
the old 30-second rule were backfilled by migration `20261226010000`.


## 2026-12-31 — 25-second dwell and completion-window rules

- `_livePageDwell = 25s`; one `_liveTimer` per page started on settle/open/resume
  and cancelled on gesture start, page change, pause, dispose, and when the
  completion window opens.
- On timer fire: record the page live and (when a mazayada session is open and
  page > wird end) add it to the session via `markPageDwelt`. Mazayada pages
  are no longer seeded or counted merely by turning onto them.
- Choosing «إنهاء الورد» on the completion card never records the page behind
  it; choosing «مزايدة» schedules the 25-second timer from the press timestamp
  (minus any request time already elapsed) after the session starts.
- Battery/CPU: no periodic timer, no rebuild per second; the only work is one
  Timer per page and one network write on expiry (queued offline).

## 2026-12-31 — unified reading position and session auto-close

- One saved position for every reader entry (wird, mazayada session, pledged
  bid, free reading): read-now/continue opens that page, never the wird/bid
  start; explicit surah/juz/search still opens its page. No saved position
  falls back to today's wird start. On a new day, a saved page before today's
  wird start opens at today's start; a same-day backward page is kept without
  touching the wird pointer.
- Every exit (back/close, pause, dispose) saves the current page locally at
  once and uploads it; offline saves stay pending and flush on reconnect/app
  start/background; newest timestamp wins across devices.
- Leaving the reader/app closes an open mazayada session immediately (last
  page counted only if its 25s completed); a killed app's open session is
  recovered and closed at next launch. A live session is never overwritten by
  starting another.

## 2026-12-27 — tafsir across the Quran, chrome press feedback, appearance grid

* **Tafsir sheet navigation is no longer limited to one page.** The sheet loads
  the full printed ayah order from `QcfTextIndex`, caches each viewed ayah and
  its tafsir/note per book, and the RTL previous/next arrows move across page
  and surah boundaries (disabled only at the first/last ayah of the Quran).
  Each move animates the ayah number medallion, the ayah card and the tafsir
  body with a fade/slide/scale switch (disabled under reduce-motion). The
  page-only numbered dot strip was replaced by the current ayah pill.
* **Reader chrome press feedback.** Top-bar buttons (close, bookmark, share,
  menu) and the bottom progress pill's settings button now use a rounded/
  circular press wash plus a small scale spring (`_ChromePress`), never the
  square Material ripple that spilled past the glass capsules.
* **Reader appearance panel.** The theme picker fills the panel width with an
  even grid (four columns, three at large text scales), removes excess outer
  padding and uses tighter spacing so no unused side/bottom margin distorts the
  panel.
* **Five-second dwell and physical readers.** There is no 10-second limit:
  `record_reading_page` is only called after five continuous seconds on a page
  in the in-app reader. Finishing «أنهيت وردي» still credits the full assignment
  immediately, including for members reading from a physical mushaf who never
  open the reader. Extra pages read in-app outside the assignment still count
  as extra live pages; ahead readers keep their ahead assignment range.

## 2026-12-27 — tafsir page ayah strip and clean share text

- The tafsir sheet's bottom navigation shows **all ayah numbers of the current
  page** in one horizontal row as tappable circles (current ayah highlighted),
  with the previous/next arrows on the right/left sides. The row scrolls
  horizontally when a page has many ayahs; crossing a page updates the row to
  that page's ayahs.
- Copy/share text is now the clean plain-text format with no source/edition
  footer:
  `سورة البقرة، الآية 211` / blank line / `﴿نص الآية﴾` / blank line /
  `التفسير الميسّر:` (or `التفسير المختصر:` for the selected book) /
  `نص التفسير` / blank line / `من تطبيق خطوة`. No emoji, no icons, same text
  for copy and share.


## 2026-12-27 — long-ayah scaling in the tafsir sheet

The tafsir ayah card now scales its font smoothly by the ayah's length: short
ayahs keep the approved 27.5, then a smoothstep ease between 40 and 340
characters lowers the size to a compact 16 floor (Al-Baqarah 212 ~200 chars
lands around 21, Ayat al-Kursi ~430 and 2:282 ~1216 sit at 16). Lines therefore
hold more words and the card stays compact. The system text scale still applies
on top, text wraps freely with no clipping, and light/dark keep the same card
colours and medallion.


## 2026-12-27 — ayah share appearance, tiny corner QR, theme glass bar

- **Ayah share uses the exact selected reader appearance**, the same source as
  the page share: background gradient `theme.bg`, ayah ink `theme.ink`,
  reference accent `theme.accent`; audited across all 16 bundled appearances
  (9 owner-listed light/dark families) in `share_surfaces_qr_test.dart` and
  `ayah_share_card_test.dart`.
- **QR is now very small (80 px)** in the right corner beside the reference
  line, using `ShareQrPalette.of(theme.isDark)`; it can never overlap the
  reference (reference width bounded) or the ayah. The slogan/subtitle under
  the QR is removed and the old large centred QR/rule block is gone, keeping
  the card centred on the ayah.
- **Floating ayah action bar** keeps its exact layout/behaviour, but the
  surface now derives from `SelectionPalette.fromTheme(ReaderTheme)`: a subtle
  accent-tinted paper-lift vertical gradient, accent hairline border and soft
  accent-tinted shadow per appearance (handles/washes follow the same accent);
  no BackdropFilter, no fixed cream/deep-green mismatch across rose, green,
  sea, violet, black and the other appearances.

## 2026-12-31 — computed vs browsing position, slow-drag start

- `MushafReadingPosition` now moves only after a 25-second counted dwell (scope
  = assignment id or `free`); page settles/pauses/exits write only the local
  `MushafBrowsingPosition`. Legacy unscoped rows migrate to browsing, never
  into «اقرأ الآن». SQL: `20261231170000_reading_scope_and_adhkar_truth.sql`
  adds `reading_positions.scope` and scoped RPCs.
- Slow-drag start: `ScrollCacheExtent.viewport(0.25)` avoids building the page
  after the two prepared neighbours during the first 0.75 page of a drag, and
  the chrome overlay is kept mounted under `IgnorePointer`/`Opacity` instead of
  unmounting its `BackdropFilter` on the first drag frame.
