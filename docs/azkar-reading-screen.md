# Azkar Reading Screen — production

> **Status: production (Khatwa 1.2.0).** The reading screen is opened by every
> category card on «عُدّة» → الأذكار, with the bundled content. The layout, card
> artwork, counter, progress and font control are the approved delivery; its
> colours now come from the app's one production theme (see below), not from a
> second deep-emerald palette.

## What it is

The original delivery (`KHATWA_AZKAR_SCREEN_DELIVERY/IMPLEMENTATION/`) restored
verbatim into the isolated lab, with imports and icons adapted to this repo:

| Original file | Restored file (flat because of the 80-column rule) |
| --- | --- |
| `screens/adhkar_reading_screen.dart` | `lib/features/azkar_lab/reading/adhkar_reading_screen.dart` |
| `widgets/adhkar_card.dart` | `…/reading/adhkar_card.dart` |
| `widgets/adhkar_completion_mark.dart` | `…/reading/adhkar_completion_mark.dart` |
| `widgets/adhkar_header.dart` | `…/reading/adhkar_header.dart` |
| `widgets/overall_progress.dart` | `…/reading/overall_progress.dart` |
| `widgets/font_size_controls.dart` | `…/reading/font_size_controls.dart` |
| `models/adhkar_item.dart` | `…/reading/adhkar_item.dart` |
| `theme/adhkar_colors.dart` | `…/reading/adhkar_colors.dart` |
| `theme/adhkar_styles.dart` | `…/reading/adhkar_styles.dart` |
| `theme/adhkar_assets.dart` | `…/reading/adhkar_assets.dart` (placeholder removed) |

The production entry is `AdhkarLandingScreen`
(`lib/ui/screens/adhkar/adhkar_landing_screen.dart`): each category card opens
`AdhkarReadingScreen` with the real items, the category's artwork as the header,
and the app's brightness mapped to `AdhkarVariant.day`/`.night`.

The scrolling `CustomScrollView` header and the ornate card artwork are
preserved. The card layout is the owner's agreed distribution (2026-12-25):

* a small, faded, centred **prefix** raised toward the card top;
* the **dhikr** prominent and perfectly centred, in the bundled Amiri face;
* the **reference + note** small and faded under the dhikr;
* a small **share** icon in the card corner (no bottom share button);
* a floating **remaining-count pill** attached slightly under the card's bottom
  edge, carrying the remaining number only (no «تكرار» label or total);
* the fixed bottom bar (progress on the right, `Aa −/+` on the left).

Tapping the card or the pill decrements the remaining count; the stored counter
still counts completed taps (0 → repeat), so progress and server facts keep
their meaning. At zero the card settles into its completed state and the gold
check mark draws/pops in. Completing a whole group shows `KhatwaCelebration`
(«أنهيته لليوم») once per completion, dismissible and reduce-motion aware.
`AdhkarVariant` still selects the day/night **card artwork**, but
`AdhkarPalette` is now `AdhkarPalette.fromTokens(KhatwaTokens.of(context))`:
background, cards, text, gold, progress and bar follow the same light/dark
theme as the rest of Khatwa. Only the photo header keeps a
`KhatwaTokens.dark` scrim so light type stays readable over the owner's
photographs.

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
   fields, so the original constructor still works. The preview `AdhkarCollection`
   switcher was removed with the lab.

## Assets

Copied byte-identically from the delivery into `assets/adhkar_lab/`:

| File | Size | Type |
| --- | --- | --- |
| `cards/adhkar_landscape_day.png` | 1888 × 400 | PNG RGBA |
| `cards/adhkar_landscape_night.png` | 1888 × 400 | PNG RGBA |
| `cards/adhkar_corner_ornament_day.png` | 284 × 257 | PNG RGBA |
| `cards/adhkar_corner_ornament_night.png` | 284 × 257 | PNG RGBA |
The temporary `collection_placeholder.png` was removed: the reading header now
uses the category's real `assets/adhkar/adhkar_image_*.jpg` artwork through
`headerImageAsset`. `adhkar_frame_full_reference.png` was never shipped.

## Content

The preview dataset and its notice were removed. Production content is the
bundled set under `assets/adhkar_content/` (411 items): the five Athkari groups
from Athkari 4.0.10's Hisn al-Muslim selection (morning 29, evening 30, sleep
15, after prayer 13, waking 3) with their prefixes, counts, notes and
references, and the 105 supplications classified into thirteen doors. See
`docs/adhkar-content-audit.md` for the current counts and the historical cleanup
record.

## Run it

The screen is reached from «عُدّة» → الأذكار → any category. The preview entry
point and workflow were deleted in 1.2.0; production uses the normal app.

## Tests

`test/features/azkar_lab/adhkar_reading_test.dart` covers the remaining-count
pill and card tap, completion mark, corner share without changing the count,
prefix/reference/note rendering, large-font card layout, group celebration
(including reduce motion), font control and per-day progress.
`test/ui/adhkar_landing_test.dart` and
`test/ui/dua_categories_screen_test.dart` prove the «عُدّة» card opens the
landing, «الأدعية» opens the doors picker, a door opens its real supplications,
and back returns as expected.

```bash
flutter test test/features/azkar_lab
```

From this checkout (no Flutter SDK) only `./tool/preflight.sh` runs locally.
## 1.2.1 update

The reading footer is now a floating bar; counters start at the required count
and decrement to 0 (stored internally as completed taps); the default font is
the smallest step; share sends a rendered card PNG with the category title
centred big and bold at the top, the repetition count under it, and the unified
QR badge at the bottom-right with light/dark colours — no repeated app icon or
name and never plain text. See `docs/adhkar-screen.md` → *1.2.1 reading polish*
and the 2026-12-25/26 card layout sections.


## 1.3.2 OTA — حفظ التقدّم اليومي

`AdhkarReadingScreen` يقبل الآن `progressService` و`progressCategory` و
`progressDay` اختيارياً. عند تمريرها يستعيد عدّادات كل ذكر من
`AdhkarProgressStore` (مفتاح يوم محلي + فئة) ويحفظ بعد كل ضغطة مع أعداد
الإتمام والإجمالي الحقيقية، فيتحدّث `AdhkarTodayCard` فوراً عبر
`AdhkarProgressService` وينتهي التقدّم اليومي تلقائياً في اليوم التالي.
بدون تمرير الخدمة (اختبارات القراءة القديمة) يبقى السلوك المحلي كما هو.

## Device-test polish (2026-12-26)

- **Count pill:** the floating remaining-count pill is now wide and filled
  across the centre under the card (about 48% of the card width, min 140px,
  max 220px), with a large 28px number and a tight subtle shadow clear of the
  progress bar. It stays attached close to the card's bottom edge.
- **Press feel:** card and pill contract immediately on pointer-down and spring
  back on release (transform only, 90fps-friendly); the number rolls on
  decrement; the completion check is larger, draws and pops; all of it respects
  reduce-motion (`MediaQuery.disableAnimations`).
- **Font picker:** the floating bar now has a font-type button beside the Aa
  size controls. It lists the bundled adhkar fonts (`kAdhkarFontOptions`:
  Amiri and IBM Plex Sans Arabic), previews each in its own face, applies the
  choice immediately, persists it in `AdhkarProgressStore`/`AdhkarProgressService`
  (`khatwa.adhkar.font.v1`), and passes it to the share-card renderer. A future
  bundled font appears by adding one entry to `adhkar_fonts.dart`.
- **Duas gateway:** «أبواب الأدعية» is a pure-Dart grid of library-icon cards
  with Khatwa token gradients, large type and real counts; no adhkar photos are
  reused. The gateway and every dua category screen use the clean centred
  `DuaScreenHeader` (no image/header area, no placeholder, no stray border),
  and door cards use the same `.985` press contraction/spring as the adhkar
  category cards. See `docs/adhkar-screen.md`.
- **Dialog sizing:** `KhatwaCelebration` and the app's dialog surfaces were
  compacted to content-balanced padding and sizes (see `docs/adhkar-screen.md`
  → *Dialog and overlay sizing*).

## Ranking V2 — server completion facts (2026-12-25)

When an item reaches its required count, the screen calls
`AdhkarProgressService.recordItemCompleted` with the category, item id, repeat,
category total, first-tap time and completion time. Production wires that to
`ReadingActivitySync`, which calls `record_adhkar_item` and queues offline
events (within 7 days; idempotent; `too_fast`/`too_old` dropped). The human
speed floor is **50 ms per repeat** (was 250 ms): legitimate fast 3/10/100-tap
dhikr is accepted, while impossible bursts are still refused. Local progress is
keyed by the **Damascus day** (not the device timezone) and the same completion
state feeds the Today card, consistency card and points. `my_adhkar_stats`
reports today flags (and per-prayer after-prayer completion flags) so local
optimistic completion is merged without double counting. A completed dhikr is
final for the day: tapping it again is a complete no-op (no reset, no haptic).

**After-prayer adhkar — five prayers:** the reading screen for `after_prayer`
uses a per-prayer local key `after_prayer:fajr|dhuhr|asr|maghrib|isha` and sends
server item ids `<prayer>:<item id>`; the server credits **one point per
completed prayer set, max 5/day** (idempotent per prayer/item; repeating or
resyncing one prayer cannot pay twice). `adhkar` points cap is now 30/day
(morning 10 + evening 10 + sleep 5 + after-prayer 5); the ranking help text
shows it. `record_adhkar_item` recomputes on each completed prayer set.

**Today card schedule:** waking Fajr–09:00; morning from 09:00 (also fills as
secondary immediately after Fajr after-prayer is completed before sunrise);
evening from 18:00; sleep after Isha's after-prayer window until Fajr;
after-prayer windows: Fajr→sunrise, other prayers adhan→+60 min (priority over
waking/sleep/morning/evening). Completing a shown group shows its completed
look briefly (~2.2 s), then advances to the next priority; expired incomplete
windows fall back to secondary without locking the group out of عُدّة, and its
point is still earned if completed that day.


## 2026-12-27 — Athkari font default + many free dhikr fonts

The reading card's default is the exact Athkari 4.0.10 reading font
(`Muhannad`, internal family Droid Naskh Shift Alt, Apache 2.0 per its name
table) with Athkari's card metrics: weight 400, line-height 1.6, justified
main text, derived prefix/note sizes. All existing fonts stay in the picker
(AOSP Droid Naskh Shift Alt, Noto Naskh Arabic, Scheherazade New, Lateef,
Amiri, Aref Ruqaa, Reem Kufi, El Messiri, Tajawal, Almarai, Cairo, Mirza, IBM
Plex Sans Arabic) and 8 more OFL faces were added: Noto Kufi Arabic, Noto
Sans Arabic, Rakkas, Lalezar, Harmattan, Changa, Readex Pro and Kufam (22
faces total, shown to members only as neutral numbered labels «خطوة 1»…«خطوة 22»).
Text, prefix, reference and note follow the picked font; counters and UI labels
stay in the UI font. Licences sit beside each TTF and
are kept in the ARB strings for the website; the in-app About sources
section was removed.

## Time windows (2027-01-01)

Each group is counted once per agreed window, not per calendar day:

- Waking: Fajr → 09:00; morning: Fajr → 18:00 (secondary after waking);
  evening: 18:00 → next Fajr; sleep: Isha → next Fajr.
- After-prayer: each prayer → the next prayer (Fajr→Dhuhr→Asr→Maghrib→Isha→next
  Fajr). Pre-prayer readings never count for that prayer; each prayer scores
  once (five per day max), and opening a screen across a prayer boundary drops
  the old partial and starts the new prayer.
- A window anchors to the date it started. Sleep/Isha/evening completed before
  midnight keep the same anchor after midnight until Fajr; after Fajr a new
  window starts. Local progress (`AdhkarProgressStore`) and the server
  (`adhkar_window_for`, `window_key`) use the same anchor; partial progress
  resumes inside the window, outside-window reads do not count, and offline
  sync uses the real completion timestamp/window. Local progress is compatible
  with existing per-day keys (anchor date = calendar key).
- Today card and consistency stats project local completion by window anchor;
  `my_adhkar_stats` today flags follow the active window (night-crossing groups
  use yesterday's anchor before Fajr), while streaks/days count completed
  anchors.
- Tests: `test/features/adhkar/adhkar_windows_test.dart`,
  `test/features/azkar_lab/adhkar_reading_test.dart`,
  `supabase/tests/adhkar_windows_test.sql`.
