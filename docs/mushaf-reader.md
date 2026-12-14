# The mushaf: one PNG reader

The app's Quran reader shows the **printed page images** of the Maknoon Hafs
mushaf (604 PNGs, ~70 MB in total). There is no Quran text in the app any more:
the QCF fonts, the per-page glyph stream and the whole font-based reader were
removed in this stage. Every page is a complete printed page already — surah
header, frame, basmalah and page number — so the app never draws anything on it.

## One reader, one entry point

`lib/features/mushaf/presentation/open_mushaf_reader.dart` is the **only** way
into a Quran page:

```dart
openMushafReader(
  context,
  initialPage: page,
  wirdPages: <int>[...],       // optional: the wird this opening belongs to
  onFinishWird: _finishWird,   // optional: the wird flow's own finish action
);
```

Every entry point calls it: **اقرأ الآن** on اليوم and on a group, the Mushaf
tab (any surah, juz, page thumbnail or bookmark), and `/read/:page`. There is no
second reader, no WebView, and no image-viewer screen for mushaf pages. Adding a
feature that opens a page means calling this function — never building another
reader.

`wirdPages` is what the download sweep fetches right after the page on screen,
and it is what makes «إنهاء الورد» appear in the overlay once its last page is
reached. **Reaching the last page is not finishing the wird**: the overlay's
manual button finishes it there, and the congratulation card is raised only when
the member turns the page **past** it (`WirdReading.completionDue`, owner
2026-12-13). `onFinishWird` is the calling screen's own finish action, so
finishing stays part of the existing wird flow and is **never** triggered by
merely reading pages from the Mushaf tab.

## The reader

- The whole page fills the screen, aspect ratio preserved, never cropped or
  stretched. Nothing is drawn on it: no title, no page number, no caption.
- One `PageView.builder` over all 604 pages. The pager is pinned to
  **left-to-right** on purpose: in the Arabic locale an RTL layout would flip a
  horizontal pager a second time, and the three reading directions would stop
  matching their own descriptions. Direction is `axis` + `reverse` only.
- Pinch to zoom, pan while zoomed, double-tap toggles fit ↔ 2.4×. The zoomable
  page owns every gesture (a scale recogniser always claims a single-finger
  drag, so a pager underneath would never scroll at all), which is *why* the
  turn is decided by the screen when a gesture ends: a gesture that ends **at
  fit scale** and travelled far enough along the paging axis turns the page with
  a short animated slide, and a gesture that ends **zoomed** is a pan and can
  never turn it. No gesture conflict, no accidental turns while zooming, and a
  page turn always returns to the whole page.
- The reader is a **route above the shell**, and that is what makes the tab swipe
  harmless: while it is open, the home shell is not the route on top, so its
  `PageView` is parked on `NeverScrollableScrollPhysics` and a horizontal swipe
  can only ever turn a Quran page. Closing the reader hands the swipe back. See
  `docs/shell-tabs.md` → *The gate*.
- Chrome is a temporary overlay, one decision per control. The **top bar** is
  close (the physical right in Arabic), «سورة …» + «صفحة N من 604», then — on
  the inline-end side, the physical left — **the bookmark** (a tap saves or
  clears this page, a long press opens the saved list), **share** (sends the
  printed page itself), and **«⋮»**. The ⋮ menu holds the three things reached
  for mid-page: **«الانتقال إلى صفحة»**, **the day/night switch** (the app's own
  persisted mode, so the cross-fade is the same one the Profile switch uses),
  and **«إعدادات القراءة»**.
- **How the page turns has exactly one home**: the **bottom bar's** settings
  button, whose sheet holds **only the three directions** (يمين / يسار / أسفل,
  the current one checked, persisted on the spot). The bar itself is a scrubber
  that does not span the width — the settings button takes the free end.
  «إنهاء الورد» appears only in a wird, only at its last page. The chrome hides
  after four seconds, comes back on a tap, and never blocks the middle of the
  page — but **the four seconds only run while nothing is being used**: touching
  the scrubber cancels the timer (`onChangeStart`), and it starts again only
  after the finger is lifted (`onChangeEnd`). A long, precise drag therefore
  never loses the bar under the finger that is holding it.
- **The scrubber is cheap by construction, because it is the app's slowest
  touch.** `_PageScrubber` owns the drag state (so a moving finger rebuilds one
  `Slider`, not the settings button and «إنهاء الورد» with it), caches the
  `SliderThemeData` and the page bubble (one string per page, not an ICU format
  per frame), and switches the Material 3 slider's **tick marks off**
  (`SliderTickMarkShape.noTickMark`): a 604-page slider would otherwise paint 603
  of them on every frame, which is what made the thumb lag behind the finger on
  a weak GPU. Only the release jumps — one page, one download, one saved
  position per seek.
- **Sharing is the page, not a screenshot.** The share action sends the stored
  PNG — the original full-resolution scan from the mushaf's own published
  source — so the dark-mode `ColorFilter`, the chrome and every overlay are
  absent by construction and nothing is downscaled. That PNG paints its paper
  as a **transparent** palette entry, so it is first flattened onto
  `kMushafPagePaper` (`mushaf_share_image.dart`): a raw copy arrives with no
  background and, on a dark chat theme, with invisible ink — the owner's report.
  The shared file is therefore the printed page, opaque and legible anywhere. A
  page that is not on the phone yet is downloaded first (announced, because that
  is a wait) and shared only when it is really there; a failure is one clean
  sentence, never a share sheet with nothing in it.
- **Turns are 60 fps.** One page either side of the current one is built (and
  therefore decoded) ahead of a turn (`allowImplicitScrolling`), the store is
  hinted for the neighbours, and the turn itself is a 230 ms eased slide; a
  one-page jump from the scrubber animates like a swipe, while a long jump is
  instant on purpose (animating hundreds of pages would build all of them).
- **Mode follows the app.** There is no mode switch in the reader: in dark mode
  the page is inverted at paint time with a `ColorFilter`, so the cached PNG is
  never modified and light mode restores the page pixel for pixel.
- Neighbours are pre-decoded after each turn, the page is wrapped in a
  `RepaintBoundary` far from the overlay, and the image cache is capped at
  64 MB.
- The screen is **not** kept awake: that needs `wakelock_plus`, and this stage
  deliberately added no dependency for it.

## The Mushaf tab

Three browsing sections — **السور** (114), **الأجزاء** (30) and **الصفحات**
(all 604 as thumbnails) — and every cell opens the one reader at its page. There
is **no separate «الأجزاء» entry button** under the hero: the section above *is*
the way to the ajza', so the card that opened a juz sheet was a second road to
the same place and was removed (owner's report). The
bookmarks are **not** a fourth tab: they are one bottom sheet
(`mushaf_sheets.dart`), opened from the quick tools row or from the reader, so
a saved page is a glance over the page you are reading rather than a screen that
replaces it. The same file owns the shared go-to-page sheet the tab and the
reader both use. The
pages grid is a real, scrollable, virtualised `GridView.builder`; its cells
decode at thumbnail size (`cacheWidth: 220`), invert in dark mode like the
reader, and warm the same permanent cache at the lowest priority.

The numbers (start page, ayah count; juz start pages) come from
`lib/features/mushaf/data/mushaf_metadata.dart`, embedded in code — 114 + 30
entries, covered by a unit test — and the **names** come from `lib/l10n`
(`mushaf*` keys), so the tab stays i18n-ready. This also fixed a real error the
old hand-typed table carried: سورة الجن starts on page **572**, not 571.

## The reading position

The reader keeps **one** position for the member, and it is the page they were
**last shown** — the wird, a mazayada session, a surah jump, plain navigation,
backward turns included. It is saved the moment the page changes, never when the
reader is opened (reopening on the page already saved writes nothing, so the
moment cannot drift), and never reset by a new day.

It is an **account** fact, not the device's: the row lives in the private
`reading_positions` table (one per `profiles.id`, revoked from both client roles)
and the client reaches it through `my_reading_position` / `set_reading_position`.
`set_reading_position` keeps a navigation only when it is *newer* than what is
stored — and the claimed moment is capped at the server's `now()`, so a device
with a fast clock can never claim the future and block the others — then answers
the row that won, so a device that had fallen behind adopts it.

On the phone, `MushafPrefsStore` keeps the position **per account** (page, the
moment, and whether the account has heard about it) so two accounts on one device
never see each other's page, and the pre-account device-only value is handed to
the *first* account that asks — undated, so a real account position always beats a
restored backup. `MushafReadingPosition` answers from the device first
(cache-first: no first frame ever waits for a request) and asks the account once
behind it: a newer page there is adopted, a newer page here is handed over. Each
turn writes locally at once and pushes in the background; a failure leaves the
value marked pending for the next navigation or the next session. A device that
has none of its own follows the account's answer, which is what makes a fresh
install open where the member stopped rather than on page one.

## Downloads and the cache

`MushafPageStore` keeps one file per page (`1.png` … `604.png`) in a
**versioned folder** under the app's *support* directory — never the OS cache
directory, which Android may clear. A page that has landed is served from the
phone forever: not re-downloaded on the next open, after a restart, or after an
APK update. Bumping the folder name (e.g. `…_v2`) is the only thing that can
invalidate the set, and only for the day the source images themselves change.

Each page has its own stable URL
(`raw.githubusercontent.com/maknon/Quran/main/pages-hafs/{n}.png`), so no server
of ours hands out links. A download writes to `N.png.part`, resumes with an HTTP
`Range` request, flushes as it goes, and moves into place **only** after the
file passes a PNG check (signature, a sane size, the `IEND` terminator at the
end). A corrupt or truncated answer is thrown away and fetched again. A file
that is structurally fine but still will not decode is discarded by the reader's
error builder, which then asks for it again.

`MushafDownloader` is the silent sweep behind it:

1. the page on screen, 2. the rest of today's wird in order, 3. the immediate
neighbours, 4. the thumbnails on screen, 5. everything else in page order.

Three pages are in flight at once; the on-screen page is fetched outside that
limit, so it always pre-empts the sweep. After a failure the sweep waits
(`30s`, doubling to `10min`, reset on the first success) instead of hammering a
dead connection. The **queue is derived from the disk** — "every page that is not
on the phone yet" — so an interrupted session resumes exactly where it stopped
across a background kill, an app restart or a phone restart, and there is no
queue file that can go stale.

There is **no** Wi-Fi-only rule, no prompt, no banner, no percentage and no
weak-internet chatter. The one connection notice in the whole app appears when
it is true and blocking: the user opens an **uncached** page with nothing
reachable. It never appears for a server that answered with an error — a
`MushafServerException` is classified apart from a lost connection, so the app
never blames the user's internet for an answer it received. When connectivity
returns, the page downloads and appears by itself.

Settings → **القراءة** shows, quietly, how many pages are on the device and how
much disk they take. A setting is the only place that state may appear.

## Reading direction

Settings → القراءة → **اتجاه التمرير**, three options with an icon and a
one-line description each:

| Option | How the reader advances |
|---|---|
| تمرير إلى الأسفل | vertical pager, swipe up for the next page |
| تمرير إلى اليمين (**the default**) | horizontal pager, reversed, so a swipe right advances |
| تمرير إلى اليسار | horizontal pager, so a swipe left advances |

It is a device-local preference (shared preferences, restored on launch, never
synced), it applies to the one reader everywhere with no per-feature override,
and it takes effect the next time the reader opens. There is no direction control
inside the reader. `test/features/mushaf/mushaf_reader_test.dart` performs each
swipe in the **Arabic locale** and asserts which page it lands on, for all three
modes.

## Files

```
lib/features/mushaf/
  data/mushaf_metadata.dart        the 114 surahs + 30 ajza' (numbers only)
  data/mushaf_page_store.dart      URL, permanent store, atomic + resumable fetch
  data/mushaf_downloader.dart      the priority sweep
  data/reading_direction.dart      the three options and their pager mapping
  application/mushaf_storage.dart  the page folder (resolved at startup)
  application/mushaf_providers.dart store, sweep, revision, page file, direction
  presentation/mushaf_reader_screen.dart  the one reader
  presentation/open_mushaf_reader.dart    the one entry point
  presentation/mushaf_tab_screen.dart     the tab (سور / أجزاء / صفحات)
  presentation/mushaf_names.dart    the 114 names, from l10n
  presentation/mushaf_night.dart    the night colour filter, shared
```

The bookmarks and the last-read page stay in `lib/logic/providers/
mushaf_reader_provider.dart` (they are device state, not page storage).

## Device checks

1. **Cold open, offline, cached page**: opening the reader from اقرأ الآن shows
   today's page at once, with the whole page visible and nothing drawn on it.
2. **Uncached page, offline**: the plain page ground and one honest sentence;
   turn the connection back on and the page appears by itself, with no tap.
3. **Paging**: swipe in all three directions (change it in Settings → القراءة
   between runs) and confirm the page turns the way the option says — including
   that a swipe *right* advances on the default.
4. **Zoom**: pinch in, drag to pan (no page turns while zoomed), double-tap twice
   to return to fit.
5. **Page turn while downloading**: the previous page stays until the next one
   is decoded — no white flash.
6. **Overlay**: one tap shows it, four seconds hides it **(but never while the
   scrubber is being touched or dragged — the timer is cancelled on
   `onChangeStart` and restarted only on release)**, the scrubber jumps to
   the page named, and «إنهاء الورد» appears only in a wird, only at its last
   page, and finishing behaves exactly like the card's own button. The bookmark
   toggles and a long press lists the saved pages; the direction button cycles
   through the three states and survives a relaunch; «المزيد» jumps and shares
   the page as an image; the bottom button opens the quick settings.
7. **Night mode**: switch the app to night while the reader is open — the page
   inverts with no reload, keeps its page and zoom; switching back restores the
   page exactly.
8. **Mushaf tab**: the three sections list 114 surahs, 30 ajza' and 604 pages;
   a juz cell and a thumbnail each open the right page; the grid scrolls
   smoothly and shows no spinner per cell. The quick tools (العلامات، آخر
   قراءة، صفحة محددة) are three separate rounded cards with a gap — not one
   joined bar — and there is no ajza' entry button above them.
9. **Settings → القراءة**: the page count grows while the mushaf downloads; the
   direction row shows the description of what is currently chosen.
10. **Cache survival**: after an app restart and after installing a new APK, an
    already-read page opens instantly and the counters do not go back to zero.

## Sequential reading, and what a jump does (2026-12-15)

`WirdReading` now enforces the rule its own doc comment always claimed:

* a page counts only when it is the one after the page already read;
* `completionDue` requires **every** wird page read *and* a turn past the end —
  `isComplete` was dead code before, so a single jump to `lastPage + 1` raised
  the card;
* opening past the wird no longer seeds `passedTheEnd`; a wird session opens at
  the wird's own first page when the saved (account-wide, freely movable)
  position is outside it;
* a jump shows one gentle line, `mushafJumpNotReading`, and never congratulates.

The durable half — a server-validated reading log (ordered pages, dwell,
timestamps) for `complete_wird` and `record_mazayada_session` — is the next
step; until it lands, build-11 clients are accepted conservatively.
