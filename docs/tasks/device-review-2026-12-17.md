# Device review — 2026-12-17 (owner)

Every note from this round, in the owner's own order, with what it means in the
code, what was done about it, and how it is held down. A row is `[x]` only when
the change is in the tree **and** something fails if it is undone.

**Delivery for this round** (owner, 2026-12-17): no OTA patch. The published
`v1.1.0` is **deleted** — release and tag — and `1.1.0` is re-released
**complete**, both APKs, with everything below fixed (the version *name* stays
`1.1.0`; the Android `versionCode` moves to `15`, because a rebuilt `arm64`
host cannot reuse a `flutter_patcher` baseline that is already archived, and
because an installed `1.1.0+14` must be offered the corrected build).

## 1. «رأيك مسموع» — the like that would not stay

- [x] **The heart loses its state when the board is re-read, and tapping it then
      takes a like *away*.** Root cause, reproduced on production: the owner is
      an **app admin**, so the board reads `admin_list_suggestions` — and that
      one function never carried `liked_by_me` (the two other shapes always
      did). The app decoded the missing field as `false`, so every card claimed
      "you have not liked this", and the next tap flipped the server to the
      opposite of what the member meant: the heart went out and the number fell.
      It also had **no `p_sort`**, so «الأكثر طلباً / الأحدث» did nothing on an
      admin's board and the first-place ribbon sat on the newest card.
      *Fix:* migration `20261217090000` — the admin row is the public shape plus
      the author (`liked_by_me` included) and honours `p_sort` exactly as
      `list_suggestions` does; the superseded three-argument signature is
      dropped, so a call can never be ambiguous.
- [x] **The count is sometimes right and sometimes wrong.** No drift exists: the
      stored counter and the real like rows agree exactly (checked on
      production: 13 = 13, zero rows in drift). The wrong number was the
      *optimistic* one — `+1` on a card that was already liked — which the
      server then corrected downwards.
- [x] **A like is written as a state, never as a flip.** New RPC
      `set_suggestion_like(p_suggestion, p_liked)`; the app sends the state the
      member means (`!likedByMe`). Idempotent in both directions, so a card
      whose view is stale can no longer invert a tap, and the settled row
      corrects the count either way. `toggle_suggestion_like` stays for the
      builds already in the wild.
- [x] **The admin's sort chips actually sort.** The repository now sends
      `p_sort` on both reads, for both shapes.
- [x] Held down by `supabase/tests/batch_18_suggestions_like_state.sql`
      (the admin read carries the state and the order; the set is idempotent)
      and by `test/logic/suggestions_board_test.dart` (a stale card cannot
      invert the member's intent).

## 2. The reader's two strips and the surah band

- [x] **The surah band touched the left and right screen edges.** The artwork is
      a fixed 819 × 92 shape whose width follows its height, so at a full page's
      line height it was wider than the screen and `BoxFit.cover` cropped it
      flush against both edges. *Fix:* `SurahHeaderBand` measures itself against
      the page's own side inset (`_PageFrame.bandSide`), keeps its aspect, shows
      the whole artwork and never crops or stretches it.
- [x] **The strips sat under the system bars** — «سورة …» and «الجزء …»
      unreadable behind the status icons, and the page's number inside the
      gesture bar. *Fix:* `_PageFrame` takes the view padding (`safeTop`,
      `safeBottom`); each strip keeps its own height *below/above* the bar it
      must clear, and the script loses that room instead of the paper. The page
      still fills the screen.

## 3. Selection

- [x] **Two taps select, one tap does not.** A single tap dismisses an open
      selection, or toggles the chrome when there is none (and its answer waits
      out the double-tap window when it lands on a word, since that is where a
      selection can begin). **Two taps on an ayah select it.** Two taps on the
      page's own paper stay the fit ↔ zoomed toggle.
- [x] **Softer, and easier to move.** A lighter, rounder wash; the handles keep
      their look but take a much larger touch area, so they are easier to catch
      and drag — the anchored drag itself is unchanged.

## 4. Turning a page

- [x] **The page now follows the hand.** The drag moves the pager itself
      (1:1, in all three reading directions), instead of being measured and
      released as a jump. On release the turn completes or returns, decided by
      how far the page travelled **and** how fast it was thrown, and the settle
      is quick and proportional to the distance left. The reading accounting
      (wird progress, the saved position) is committed when the pages settle,
      never mid-drag — a drag that is pulled back can no longer count a page.

## 5. «تحميل القراء»

- [x] **It downloaded nothing at all.** Root cause: the store compared each
      finished file's length with the size the source's catalogue reports, and
      those figures are stale in both directions (Al-Fātiḥa: 839,808 catalogued
      against 793,327 served; Āl ʿImrān served *larger* than its entry). Every
      surah was rejected after it had already been fetched. *Fix:* the
      **transfer** decides completeness (every byte the response promised), a
      `416` on a resumed part restarts that surah, and a timings hiccup no
      longer fails a surah whose audio landed.
- [x] **Why the sizes are over a gigabyte.** Because they are the *whole
      Qur'ān* recited — around fifteen hours of audio, 114 files, per reciter
      (measured: 1.6 GB for al-ʿAfāsy, 2.5 GB, 3.3 GB for others). The figures
      shown are the source's own, and they are now labelled as what they are:
      «صوت المصحف كاملاً ≈ …», with the note that surahs arrive one at a time
      and a member can stop at any point and keep what has come.
- [x] **The progress bar can no longer stop short.** It is counted in surahs
      (with the surah in flight adding its own share from the length the
      transfer reports), so a finished download reads 100%, which a byte total
      taken from the catalogue could not promise.

## 6. The Mushaf tab

- [x] **«الصفحات» was compressed and inconsistent** (owner, 2026-12-17). The grid
      was four columns at a `childAspectRatio`, so a tile's height followed its
      width and a tile carrying three surah names squeezed the very box a bare
      number had — and four across left no width for a name. It is now **three
      across with one fixed height for every tile** (`mainAxisExtent: 78`), so
      the tiles are uniform, the names have room, and nothing looks compressed.
- [x] **The Surah tab's search finds āyāt, several ways** (owner, 2026-12-17).
      `parseMushafQuery` reads the one field: words → the āyah text search;
      «البقرة»/«36» → the surah; «البقرة ٢٥٥», «2:255», «٢:٢٥٥», «سورة البقرة
      آية ٢٥٥» → that āyah, opened on its page **with the āyah already marked**;
      «الجزء ٣» → the juz; «صفحة ٣٠٠»/«300» → the page. Āyah, juz and page get one
      card that goes straight there. Everything is compared **folded**, so
      diacritics, hamza forms, ta' marbuta, alef maqsura, **Arabic-Indic and
      Persian digits** and Latin case do not matter. A result is named «آية …».
      Held down by `test/features/mushaf/mushaf_query_test.dart`, which also
      proves that **every one of the 114 names the app shows parses to its own
      surah**.

## As delivered (2026-12-17)

- The database fix was applied to production as this round began
  (`20261217090000_suggestions_admin_like_state`, applied as
  `suggestions_admin_like_state`): `admin_list_suggestions` now carries
  `liked_by_me` and `p_sort`, exactly one overload remains, and
  `set_suggestion_like(uuid, boolean)` exists beside the toggle. **Every
  installed build is fixed by that**, 32-bit and 64-bit alike — the app-side
  changes below are what make a *stale* card impossible to invert, not what
  repairs the board.
- **No OTA patch.** `v1.1.0` was deleted (release and tag) and re-released
  **complete**: `Khatwa.apk` (34,610,717 B, the arm64 OTA host, checked
  patchable by the run's own gate), `Khatwa-armeabi-v7a.apk` (32,607,699 B) and
  `update.json` — versionCode **15**, version name **1.1.0** as the owner asked,
  both `apkUrls`, `ota: true`. CI green end to end: format, analyze, 491 tests
  and the isolated SQL suites (245 checks).
- The catalog is current on the tier that leads (jsDelivr: **15**, purged by the
  release step), on `raw` (15) and in `app_catalogs` (15, both architectures).
  Statically has no purge API and is the one tier that can lag.
- The ready-to-paste channel post was filled by the run.

## Not in this round (said plainly)

- Partial-reciter download (choose surahs/juz instead of the whole recitation).
  The whole- Qur'ān archive is honest but heavy; a picker is the next step, and
  the store already keys everything by surah, so it is a screen and a filter
  rather than new plumbing.
- Translation, additional tafsir books, in-surah search history, repeating an
  āyah for memorisation, playback speed.
