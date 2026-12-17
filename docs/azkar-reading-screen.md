# Azkar Reading Screen — the restored delivery (lab)

> **Status: lab only, not part of the app.** Nothing here is wired into Khatwa,
> mounted on a route, or reachable from a production screen. It is the restored
> delivery of an Azkar **reading** screen — one long page of remembrance cards —
> reviewed on the device before any integration. The owner approved the original
> deep-emerald/gold day and night mockups (2026-12-17); the cream-with-leaves
> reference is **not** this implementation.

## What it is

The original delivery (`KHATWA_AZKAR_SCREEN_DELIVERY/IMPLEMENTATION/`) restored
verbatim into the isolated lab, with imports and icons adapted to this repo:

| Original file | Restored file (flat because of the 80-column rule) |
| --- | --- |
| `screens/adhkar_reading_screen.dart` | `lib/features/azkar_lab/reading/adhkar_reading_screen.dart` |
| `widgets/adhkar_card.dart` | `…/reading/adhkar_card.dart` |
| `widgets/adhkar_card_footer.dart` | `…/reading/adhkar_card_footer.dart` |
| `widgets/adhkar_completion_mark.dart` | `…/reading/adhkar_completion_mark.dart` |
| `widgets/adhkar_header.dart` | `…/reading/adhkar_header.dart` |
| `widgets/overall_progress.dart` | `…/reading/overall_progress.dart` |
| `widgets/font_size_controls.dart` | `…/reading/font_size_controls.dart` |
| `models/adhkar_item.dart` | `…/reading/adhkar_item.dart` |
| `data/preview_adhkar_data.dart` | `…/reading/preview_adhkar_data.dart` |
| `theme/adhkar_colors.dart` | `…/reading/adhkar_colors.dart` |
| `theme/adhkar_styles.dart` | `…/reading/adhkar_styles.dart` |
| `theme/adhkar_assets.dart` | `…/reading/adhkar_assets.dart` |
| `adhkar_reading_preview_main.dart` | `…/reading/adhkar_reading_preview_main.dart` |

The lab home (`lib/features/azkar_lab/azkar_lab.dart`) is the single entry:
the unverified-content notice, the collection switcher, and **one** button that
opens `AdhkarReadingScreen`, mapping the lab's brightness to
`AdhkarVariant.day`/`.night`.

The original layout is preserved: `AdhkarPalette` (a self-contained deep-emerald
day palette and deep-teal night palette, **not** the app's theme tokens),
`AdhkarVariant`, the scrolling `CustomScrollView` header, the card stack
(landscape PNG at the bottom, corner ornament at the physical top-left, real
`Text`, completion badge), the per-card footer with `remaining / total`, the
fixed bottom bar (progress on the right, `Aa −/+` on the left), and the
original animations (`AnimatedContainer`, `AnimatedSwitcher`,
`TweenAnimationBuilder`) and `HapticFeedback.selectionClick`.

## Adaptations made (and why)

1. **Imports**: relative imports became absolute `package:khatwa/...`; the
   folder was flattened because the repo's 80-character rule rejects the deep
   paths. No component was rewritten.
2. **`package:flutter/material.dart` → `package:material_ui/material_ui.dart`**
   (repo convention).
3. **Icons**: the delivery's Material rounded icons became Lucide
   (`Lu.rotateCw`, `Lu.share2`, `Lu.check`, `Lu.arrowLeft`, `Lu.plus`,
   `Lu.minus`, `Lu.sun`, `Lu.moon`) at the same sizes and placements, per the
   repo's design-system rule.
4. **`withAlpha(n)` → `withValues(alpha: n / 255)`** (the API is deprecated).
5. **`unawaited(...)`** around `HapticFeedback.selectionClick()` and
   `Navigator.maybePop(...)` so no future is silently discarded.
6. **`AdhkarStyles` and `AdhkarAssets`** became `abstract final class` (the
   repo's idiom for static-only classes).
7. **`AdhkarItem`** kept every original field (`id`, `text`, `repeat`,
   `initialRemaining`, `startRemaining`) and gained the Phase A9 fields
   (`collectionId`, `source`, `reference`, `grading`, `verified`) as optional
   fields, so the original constructor still works. `AdhkarCollection` was added
   for the switcher.

## Assets

Copied byte-identically from the delivery into `assets/adhkar_lab/`:

| File | Size | Type |
| --- | --- | --- |
| `cards/adhkar_landscape_day.png` | 1888 × 400 | PNG RGBA |
| `cards/adhkar_landscape_night.png` | 1888 × 400 | PNG RGBA |
| `cards/adhkar_corner_ornament_day.png` | 284 × 257 | PNG RGBA |
| `cards/adhkar_corner_ornament_night.png` | 284 × 257 | PNG RGBA |
| `temporary/collection_placeholder.png` | 1080 × 560 | PNG RGB |

`adhkar_frame_full_reference.png` is **not** shipped (reference only). The two
`pubspec.yaml` asset lines are the only `pubspec` change. The header uses the
temporary placeholder; it is replaceable through `headerImageAsset:`.

## Content

`preview_adhkar_data.dart` is the delivery's original preview set (including
آية الكرسي and سيد الاستغفار), with `collectionId: 'morning'`. It is **not
authenticated content**: every entry is `verified: false`, a source/reference/
grading is present only when the delivery carried it, and the lab shows
`kAdhkarPreviewNotice` above the entry. Nothing was invented, altered or
certified.

## Run it

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -t lib/features/azkar_lab/reading/adhkar_reading_preview_main.dart
```

The AppBar's moon flips the lab theme; the preview entry's own toggle flips the
day/night variant.

## Tests

`test/features/azkar_lab/adhkar_reading_test.dart` is the delivery's own widget
test, adapted to the restored paths: repeat stops at zero and marks completion,
the text stays, share reports the text without changing a count, and the one
global font control resizes every card.

```bash
flutter test test/features/azkar_lab
```

From this checkout (no Flutter SDK) only `./tool/preflight.sh` runs locally.