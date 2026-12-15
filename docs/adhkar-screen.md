# The Adhkar screen (الأذكار)

A single landing screen for the Adhkar section: a heading, a hero on the owner's
artwork, six category tiles and a closing reminder — the visual language of the
Mushaf screen (flat `t.bg` ground, `t.card` surfaces, gold ornament, mint for
state, IBM Plex Sans Arabic).

```
lib/ui/screens/adhkar/
  adhkar_screen.dart          // the screen body (no shell chrome)
  adhkar_hero_card.dart       // artwork + tagline + ornament + verse chip
  adhkar_category_card.dart   // one grid tile
  adhkar_reminder_strip.dart  // the closing sentence
  adhkar_ornament.dart        // the gold hairline + diamond, shared
  adhkar_image_slots.dart     // the slot enum, the asset map, the slot view
  adhkar_period.dart          // isNightNow / untilHeroPeriodChange (pure)
  adhkar_style.dart           // shared geometry + the photo-overlay palette
lib/ui/models/adhkar_category_view.dart   // the tile's presentation model
lib/ui/widgets/design/adhkar_icons.dart   // the Icon Monks mapping (only importer)
docs/adhkar-motion-audit.md               // the motion audit written before it
```

## Structure (top → bottom)

1. **Heading** «الأذكار» — `KhatwaText.screenTitle(t.ink)`, start-aligned,
   `Semantics(header: true)`. The page's own title; the hero never repeats it.
2. **Hero** — `AdhkarImageSlot.image01` by day and `image08` at night, with the
   tagline, the gold ornament divider and the verse chip.
3. **Section row** — the grid mark, «مجموعات الأذكار», and (only when it has a
   destination) the «عرض الكل» chip.
4. **Grid** — two columns, 12 dp gaps, `mainAxisExtent: 156 × clamp(textScale,
   1.0, 1.3)`, filled right-to-left: الصباح، المساء، النوم، الصلاة، متنوعة،
   الأدعية.
5. **Reminder strip** — «تذكّر دائمًا .. ذكر الله هو سر السعادة والطمأنينة».
6. **122 dp bottom clearance**, the same the other tabs keep for the floating bar.

Page padding is `KhatwaSpace.page` (20) — the design's own page token — and the
top padding is 16, matching the tab siblings.

## Tokens and colour rules

Nothing hardcodes a hex. Everything **off** the photos reads
`KhatwaTokens.of(context)` inside `build` (never cached in `State`), so the
screen follows a day/night switch through the app's own `ThemeTransition`.

Everything **on** the photos — the hero's tagline, ornament and verse; a card's
title, subtitle, badge, footer and chevron — reads `AdhkarStyle.overlay`, which
is `KhatwaTokens.dark` as **tokens**. That is the one deliberate exception, and
it is what keeps the text light and the scrims dark in light theme too: the
artwork is dark in both, so a theme-following overlay would make the light theme
unreadable. `AdhkarStyle` also holds the shared geometry (`heroHeight` 190,
`cardHeight` 156, `footerHeight` 44, `gridGap` 12, `badgeSize` 34,
`chevronSize` 28, `photoBorderAlpha` 0.28, `footerScrimAlpha` 0.78) so the hero,
the card and the strip cannot drift apart.

The hero is a **minimum** of 190 and the tiles' rows grow with the text scale:
nothing clips, nothing truncates a name to one line to fit, and no control ever
shrinks its label.

## Icons — Icon Monks

`lib/ui/widgets/design/adhkar_icons.dart` is the **only** file that imports
`package:icon_monks/`, and `test/ui/adhkar_icons_test.dart` fails the build if a
second one appears. Screens ask for `AdhkarIcons.morning`, never for
`IconMonks.sunHorizon`.

| Use | `AdhkarIcons` | Package glyph |
| --- | --- | --- |
| Section label | `categories` | `squaresFour` |
| Morning | `morning` | `sunHorizon` |
| Evening | `evening` | `moonStars` |
| Sleep | `sleep` | `bed` |
| Prayer | `afterPrayer` | `mosque` |
| Misc | `misc` | `star` |
| **Duas** | **`duas`** | **`hands`** |
| Count row | `count` | `listBullets` |
| Card chevron | `chevron` | `caretLeft` |
| «عرض الكل» arrow | `viewAll` | `arrowLeft` |
| Reminder | `reminder` | `lightbulb` |

Only the **regular** weight is used, through the const shorthand. This is
deliberate: `IconMonks.fill.*` / `IconMonks.bold.*` resolve against a different
font family and would bundle a second ~1 MB font, while the shorthand glyphs are
what `--tree-shake-icons` can drop when unused.

**Honest limitation — the dua glyph.** The design asks for open, raised palms
(🤲). Icon Monks ships no exact cupped-hands glyph; `IconMonks.hands` — two open
hands raised side by side, palms open, fingers up — is the closest available and
is what [duas] uses. `handsPraying` was rejected: it renders as a pressed-palms
steeple (🙏), not open palms. Every index-finger/pointing glyph is forbidden, and
the guard test fails the build if one is ever used. If the exact 🤲 shape is
wanted, the only compliant route is an owner-supplied SVG drawn with the
already-present `flutter_svg` (the `assets/illustrations/` convention, tinted
`d.goldText`) — **do not** silently substitute another hand icon.

## Images — the slot workflow

Eight owner-created JPEGs live in `assets/adhkar/`, declared as one directory in
`pubspec.yaml` (never the whole `assets/` tree). Every one is addressed through
`kAdhkarImageAssets` in `adhkar_image_slots.dart` — the single place an Adhkar
artwork is named. `AdhkarImageSlotView` draws a slot with three guarantees:

* **bounded decode** — `cover` scales by whichever axis is tighter, so the hero
  passes `cacheWidth` and a near-square card passes `cacheHeight`;
* **physical crop** — the `alignment` is a plain `Alignment`, because the
  artwork does not mirror in RTL and every photo puts its subject on the physical
  left;
* **it can never crash or lie** — a slot with no path, and an asset that will
  not decode, both fall back to a soft emerald wash drawn from theme tokens. The
  slot's own name (`ADHKAR_IMAGE_0n`) appears on that wash **only in debug
  builds**; release shows the surface alone, never fake art.

| Slot | Where | Crop |
| --- | --- | --- |
| `image01` | hero, day | `centerLeft` (mosque left) |
| `image02` | الصباح | `Alignment(-0.7, 0)` |
| `image03` | المساء | `Alignment(-0.8, -0.4)` |
| `image04` | الصلاة | `Alignment(-0.4, 0)` |
| `image05` | النوم | `Alignment(-0.3, 0)` |
| `image06` | الأدعية | `centerLeft` (hands left) |
| `image07` | متنوعة | `centerLeft` (leaves left) |
| `image08` | hero, night | `centerLeft` |

Re-shooting an artwork means replacing one file — no screen changes.
Re-assigning a category means editing one line in `adhkarCategories`.

### Hero day and night

`adhkar_period.dart` holds the whole rule as two pure functions:
`isNightNow(now)` (night is **18:00–05:00**) and `untilHeroPeriodChange(now)`.
The instant is read in **Damascus** time (`DamascusTime.wall`), the app's one
time authority, so a member travelling sees the same hero as the app's own day.
`AdhkarHeroCard` decides at first build, re-decides on app resume, and arms
exactly one timer for the next boundary, cancelled in `dispose`. Only the two
artworks cross-fade, keyed by slot, so an unrelated rebuild cannot re-trigger a
fade. An exact cupped-hands glyph aside, **no prayer-times dependency and no
network call** is involved: it is a clock rule for a picture.

## States

* **Loading** — none, and none faked: the six categories are static presentation
  metadata (`adhkarCategories`), so there is no async source whose skeleton could
  ever be shown. When a real provider exists, `KhatwaLoadGate` is what should
  wrap it.
* **Empty** — an empty category list shows the shared `KhatwaEmptyState`
  («لا توجد أذكار متاحة الآن»).
* **Images missing** — the slot fallback above; the screen stays fully usable.

## Deliberate decisions (and why)

Each of these resolves a clash between the design spec and a standing repo rule;
`AGENTS.md` wins, and the deviation is recorded here.

1. **No counts are shown.** The reference's 15/15/14/12/20/18 are not verified
   data, so `AdhkarCategoryView.count` is `null` and the footer renders the
   chevron alone. The ICU plurals (`adhkarCount`, `adhkarDuaCount`) exist for the
   day a real source supplies a number.
2. **«عرض الكل» is hidden** unless the caller passes `onViewAll`. With six
   categories shown there is no "all categories" destination, and the repo
   forbids drawing a control that leads nowhere.
3. **A card is a button only when it leads somewhere.** With `onOpenCategory`
   set, a card is one button with one recogniser (its `InkWell` owns the tap and
   reports the press), so the `.985` press scale over `KhatwaMotion.press`, the
   gold ripple and the accessibility button role all work — and a scroll drag
   cancels the press. With no callback the card renders identically but is
   inert. The Adhkar **reading** screen is a separate task.
4. **No entrance animation** — the tab siblings render statically, and a
   kept-alive tab would replay one on every return.
5. **The PRD is untouched** — it is back-end only, and a design spec does not
   belong in it.

## Mounting it

The screen is a **tab body, not a screen of its own**: no `Scaffold` chrome, no
bottom bar, no gear, no logo, no top pill — and it takes the shell's
`ScrollController` so tapping the active tab still scrolls it to the top.

```dart
// lib/core/router/app_router.dart — add one page and one destination:
AdhkarScreen(
  scrollController: _scrollControllers[4],
  onOpenCategory: (id) => /* open that category's adhkar */,
)
```

Adding `_scrollControllers` for a fifth tab and a `KhatwaBottomNav` destination
is the shell owner's call (footprint and tab count are a product decision), and
it is deliberately **not** done here. Pushing it as a sub-route works unchanged
too.

## Dependency footprint (read before shipping)

Two things in this change are **native/asset** changes, not Dart-only:

* `icon_monks` is a new dependency that ships **font assets**;
* `assets/adhkar/` adds eight JPEGs (~1.7 MB).

Per the OTA rules this change therefore very likely **cannot ship as a patch**
and needs a **full release**, and `pubspec.yaml`/`pubspec.lock` changed — so the
Lockfile workflow must run and commit before the lock is trusted (the entry was
hand-written from pub.dev's own `archive_sha256`, as the phone checkout has no
Flutter SDK). Nothing here bumps `version:`; that is the owner's call.

## Verification

* `./tool/preflight.sh` — format, parse, and the 80-character rule.
* `test/ui/adhkar_period_test.dart` — the day/night boundaries without a clock.
* `test/ui/adhkar_icons_test.dart` — one importer of Icon Monks; no pointing
  finger; the dua glyph is `hands`, not `handsPraying`.
* `test/ui/adhkar_screen_test.dart` — the heading and hero content, six tiles in
  order with الصباح first at the **right**, no invented count, inert-vs-live
  cards, the hidden «عرض الكل», the empty state, and no overflow at text scale 2.
* `docs/adhkar-motion-audit.md` — the motion table and its sources.
