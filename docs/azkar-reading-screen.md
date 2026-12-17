# Azkar Reading Screen — the lab

> **Status: lab only, not part of the app.** Nothing here is wired into Khatwa,
> mounted on a route, or reachable from a production screen. It is the delivery
> lab for an Azkar **reading** screen — one long page of remembrance cards — and
> is reviewed on the device before any integration.

## What it is

A self-contained feature under `lib/features/azkar_lab/`:

| Path | What it is |
| --- | --- |
| `azkar_lab.dart` | The lab home: a collection switcher and **one** entry that opens the reader. |
| `reading/adhkar_reading_screen.dart` | The screen; owns the remaining counts and the global font size. |
| `reading/adhkar_card.dart` | One card: ground, optional landscape and ornament, the real `Text`, the completion mark, the footer. |
| `reading/adhkar_card_footer.dart` | Two equal halves and a hairline; repetition is first (physical right), share second (left). |
| `reading/adhkar_completion_mark.dart` | The gold check at the card's top-right. |
| `reading/adhkar_header.dart` | The compact header: real title/subtitle, a back control at the physical top-left, a scrim. |
| `reading/overall_progress.dart` | The screen's **one** progress bar. |
| `reading/font_size_controls.dart` | The one global «Aa» control. |
| `reading/adhkar_item.dart` | The content model (`collectionId`, `source`, `reference`, `grading`, `verified`). |
| `reading/preview_adhkar_data.dart` | **Unverified** design samples, clearly marked. |
| `reading/adhkar_colors.dart`, `adhkar_styles.dart`, `adhkar_geometry.dart`, `adhkar_assets.dart` | The one colour vocabulary, type roles, geometry and artwork paths. |
| `reading/adhkar_reading_preview_main.dart` | The standalone entry point, with a day/night toggle in the AppBar. |

The screen is a **tab body with no route**, exactly like the Adhkar preview
harness: `lib/main.dart` never imports it.

## Run it

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -t lib/features/azkar_lab/reading/adhkar_reading_preview_main.dart
```

The AppBar's moon flips the app's real theme notifier, so the two identities and
(the artwork, when present) the two artwork variants can be seen on the device.

## What the screen does

* One long vertical page; every remembrance of the collection is its own card,
  14 px apart, with 14 px horizontal padding. No per-item paging, no
  next/previous, no horizontal scroll, no audio.
* **Repeat**: tapping the repetition half decrements, never below zero. At zero
  a gold check appears at the card's top-right, the card darkens, its border
  turns solid gold, the text dims, the artwork dims, and the repetition half is
  inert. The card and its text stay on screen, and **share still works**.
  Sharing never changes a count.
* **Font**: one global control in the fixed bottom bar («Aa» −/+), default 26,
  step 2, range 20–40. Every card grows together; nothing is clipped.
* **Progress**: exactly one bar, «تم إنجاز X من Y» with the percentage, in the
  fixed bottom bar **outside** the scroll view, so it never covers the last
  card.
* **Direction**: the screen wraps itself in `Directionality(rtl)`. The footer's
  repetition half is first, which places it on the physical right; share is
  second, on the left.
* **Day/night**: the card and header colours follow the active `KhatwaTokens`;
  the artwork variant follows `Theme.of(context).brightness`.

## The artwork is missing, and that is deliberate

The delivery package's four card PNGs
(`assets/adhkar_lab/cards/adhkar_landscape_{day,night}.png`,
`adhkar_corner_ornament_{day,night}.png`) are **not in this repository**. The
package itself is absent from the checkout, and inventing or substituting the
artwork is forbidden.

So the screen renders **no artwork at all** while `AdhkarAssets.available` is
`false`: the card keeps its ground, border, type and footer, and no
`Image.asset` is attempted, so nothing fails and nothing fake is drawn.

To activate the exact layers the design calls for:

1. put the four approved files in `assets/adhkar_lab/cards/` (and, if used, the
   temporary header art in `assets/adhkar_lab/temporary/`);
2. append those two directories to `pubspec.yaml`'s `flutter: assets:` list;
3. set `AdhkarAssets.available = true`.

No other change is needed: `AdhkarLandscape` / `AdhkarOrnament` already
position the layers correctly (`fitWidth`, never `fill`/`cover`), at the
specified opacities, bottom-centred and physical top-left, behind an
`IgnorePointer`, with an `errorBuilder` that returns nothing if a file is
missing.

If slice edges show tiny frame remnants once the real files are in place, trim
2–4 px from the PNGs — never silently edit them here.

## Content status

`preview_adhkar_data.dart` is **not** authentic content. It exists only so the
layout can be exercised, every entry is `verified: false`, and the lab shows
`kAdhkarPreviewNotice` in gold above the reader. The Arabic strings are the
ones this repository already carries; no verse, hadith, citation, grading or
repeat count was invented. Authentic content (the owner's approved source) is a
separate, reviewed artefact and is not part of this change.

## Tests

`test/features/azkar_lab/adhkar_reading_test.dart` holds the behaviours down:
repeat stops at zero and marks completion, the text stays, share reports the
text without changing a count, the one font control resizes every card, there is
exactly one progress bar with the right count and percentage, the bottom bar
sits below the scroll view, repetition is the right-hand footer half, and a long
remembrance does not overflow at the largest size.

Run:

```bash
flutter test test/features/azkar_lab
```

From this checkout (no Flutter SDK) only `./tool/preflight.sh` runs locally.