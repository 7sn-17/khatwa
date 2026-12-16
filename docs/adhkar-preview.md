# Adhkar preview — a device-only harness (temporary)

The Adhkar screen is implemented and merged-ready in PR #41, but it is
**deliberately not mounted**: it is a tab body with no shell entry, no route and
no fifth tab. A screenshot cannot show whether it feels right, so the owner
needs the real screen running on real hardware before deciding anything about
integration. This document describes the isolated harness that makes that
possible, and exactly what has to be deleted afterwards.

> **Status: preview-only. Nothing here ships.** This branch
> (`ci/adhkar-preview-apk`) exists to produce one debug APK. Everything listed
> under *Remove before production* is disposable, and none of the production
> screen or navigation was changed to build it.

## Why the APK is built on CI and not here

This checkout is Termux on Android arm64. It has Dart, git, gh and node — and
**no Flutter SDK, no Android SDK and no Java** (`AGENTS.md` → *Environment
reality*). `flutter pub get`, `flutter build apk` and `gradle` cannot run here
at all, so a locally built APK is not a slow option; it is an impossible one.
The only thing that can be verified locally is `./tool/preflight.sh` (format,
parse, the 80-character rule) and the SQL suites.

The repository already answers this: it builds every APK on GitHub Actions. So
the preview is built the same way, by `.github/workflows/adhkar-preview.yml`,
which needs **no repository secret** (a debug build is signed with Gradle's own
debug key, and the preview initialises no Firebase, Supabase or signing).

That workflow has two jobs. `preview` proves the isolation and the harness with
`flutter test test/features/adhkar_preview/` — a failure there stops the build
before anything expensive runs, because a broken harness is not worth shipping —
and then generates `android/`, patches it for the preview identity, builds the
debug APK, verifies the package/label with `aapt` and uploads the artifact.
`analyze` runs `dart format --set-exit-if-changed` and `flutter analyze` over the
branch, held to the same bar `ci.yml` holds the app to. It is deliberately
**informational** (`continue-on-error`): a style note in a harness that is about
to be deleted must never be the reason the owner has no preview. A failure shows
as a red job and is fixed on the next push; the APK is unaffected.

## What the preview is

A separate, throwaway Flutter app that shows the **real** screen:

* the real `AdhkarScreen` (`lib/ui/screens/adhkar/`), unmodified;
* the real theme (`AppTheme.light` / `AppTheme.dark`) and its real cross-fade
  (`ThemeTransition`) driven by the app's own `khatwaThemeNotifier`;
* the real bundled fonts (IBM Plex Sans Arabic, the Lucide font, Icon Monks) and
  the real design tokens;
* the real localizations (`AppLocalizations`, Arabic).

It is **not** the app: it builds no router, no `AppShell`, no `KhatwaBottomNav`,
no tab pager, no Supabase/Firebase bootstrap and no update gate, and it
registers nothing anywhere. `AdhkarPreviewApp` is a strict subset of
`lib/app.dart` with the routing and the cloud wiring removed. Its root carries
the same `ProviderScope` the app's root does, with **no overrides** — which
exposes nothing, because what actually keeps the harness away from the backend
is the isolation test forbidding any import of `khatwa/logic/` or
`khatwa/data/`.

### The refined lab design (2026-12-17)

`lib/features/adhkar_preview/lab/` holds the owner's visual refinement. It is
**lab code**: production `lib/ui/screens/adhkar/` was not touched, and the lab
composes with the app's pieces (the eight artworks, the overlay palette, the
reminder strip, the Icon Monks glyphs, the counts' ICU plurals) rather than
re-implementing them.

| File | What it is |
| --- | --- |
| `lab_style.dart` | the shared geometry, plus `LabScrims`: the side (physical right), top and bottom gradients, all in `KhatwaTokens.dark` |
| `lab_hero.dart` | the wide, full-bleed banner: «الأذكار» large and dominant, right-aligned with its supporting line and a gold **mosque-ornament divider** under it — the line is only as wide as the phrase, never the whole text block — and the **daily remembrance** as a capsule at the banner's bottom-right, its excerpt one step larger than the old circle's |
| `lab_category_card.dart` | a wide landscape card: photo to the edges, icon at the upper **right**, words at the lower right, and the floating **capsule** bar (list mark at the far left, the real count immediately beside it, the gold right-pointing button at the far right — the same on all six cards) |
| `lab_screen.dart` | the composition: hero, section row, two-column grid with 8 dp gaps, reminder strip — on the theme's own ground (`KhatwaTokens.bg`, i.e. Khatwa's screen colour in that mode, never a new shade) |
| `lab_content.dart` | the remembrances, the deterministic daily pick, the excerpt rule and the lab's category counts |
| `dhikr_detail_sheet.dart` | the sheet behind the capsule: the whole text, its source when one is known |

**Content rules, enforced in code.** Nothing is invented: no verse, no hadith,
no citation, no explanation. A source is drawn **only** where this repository
already carries it — today that is the hero verse and its reference from
`app_ar.arb` — and every other entry renders **no** source line, because a
missing reference is acceptable and a guessed one is not. `labDhikr` is a
**seed set for the design**: the full verified corpus (references,
explanations, repeat counts) has to come from the owner's approved source and
replaces the list; it is never extended from memory. A test pins this: exactly
one entry may carry a source, and it is the verse.

The daily pick is deterministic by **Damascus day** (`DamascusTime.wall`), so a
day shows one remembrance from morning to night, the next day moves on, and no
entry repeats until the list has come round. A long text is excerpted on a word
boundary with an ellipsis in the capsule, and shown whole in the sheet.

The Duas card is the one with custom framing: it keeps the leftmost window of
its photograph, so **both hands and the white sleeves** stay inside the card
(the card is landscape and the photo is 16:9, which is what that crop is for),
and the words sit over the emptied right side.

### One deliberate deviation — and the defect it uncovered

The preview's root wraps the whole tree in a `Directionality` (RTL). It is the
one line the production root does not have, and it is there because building
the harness uncovered a **real latent defect in the production root**:

* `ThemeTransition` (`lib/ui/widgets/theme_transition.dart`) lays the app out
  inside a `Stack` whose default `alignment` is `AlignmentDirectional.topStart`;
* a `Stack` with a directional alignment asserts unless a `Directionality`
  widget is above it — and the theme transition sits **above** the `MaterialApp`
  that would otherwise provide one;
* so a **debug** build throws «No Directionality widget found» on the first
  frame. `KhatwaApp` has no `Directionality` above it (`lib/app.dart`), and
  neither does `AppBootstrap`.

Nobody has seen it because every build the owner installs is a **release** APK,
where asserts are disabled — and because no test builds `KhatwaApp` or
`ThemeTransition` at all. A preview APK is a debug build, so the harness would
have shown a red screen instead of the screen; that is how it was found.

It is **reported, not patched here**: production code is untouched on this
branch. The fix is one of two one-liners — `alignment: Alignment.topLeft` on
that `Stack`, or a `Directionality` above `ThemeTransition` in `lib/app.dart` —
and it wants its own branch, its own test, and the owner's approval.

### Identity

| | Production | Preview |
| --- | --- | --- |
| `applicationId` | `com.hasan.khatwa` | `com.hasan.khatwa.adhkarpreview` |
| Label | خطوة | Adhkar Preview |
| Signing | release keystore | Gradle's debug key |
| Entry point | `lib/main.dart` | `lib/features/adhkar_preview/main.dart` |

A different `applicationId` is what makes the preview install **beside** Khatwa
instead of trying to replace it (a debug build with the production id would be
refused by Android anyway, because the signing key differs). The build verifies
this with `aapt dump badging` and fails if the package or label is wrong, or if
the production id ever appears.

## What it lets the owner judge

The header is the only preview-only UI. It carries:

1. **Four views** —
   * «الشاشة»: **the refined Azkar Lab design** — a wide immersive banner with
     its title, ornament divider and the daily-remembrance capsule, then six
     wide category cards with floating capsule bars (see below). It is built
     inside the lab, so the production Adhkar screen and the app itself are
     untouched;
   * «نهار»: the hero artwork with the day photo forced;
   * «ليل»: the hero artwork with the night photo forced;
   * «الألوان»: the palette itself — the ground, surfaces, chips, hairlines,
     type, the action green, gold and the card strip, plus a real primary
     button. The Adhkar screen draws no filled action or chip, so this is the
     only way to check `pri` and `card2` on the device, and switching the theme
     here shows the two identities side by side (component by component).
2. **A theme control** — فاتح / غامق / النظام, wired to `khatwaThemeNotifier`,
   so the switch runs the app's real theme transition.
3. **A simulation switch** — «محاكاة وجود وجهة للأقسام», which wires the cards
   and «عرض الكل» to a preview-only message so the press feedback, the ripple
   and the separated finished-row behaviour can be felt. It is **off** by
   default, because the shipped screen has no destination yet.

How the forced heroes work without touching the screen: `AdhkarHeroCard`
already takes `daySlot` and `nightSlot`, and chooses between them from the
Damascus clock. Naming the *same* artwork for both means that artwork is the one
on screen whatever the time is — the real widget, real crop, real scrim, real
copy, unmodified. Each sample is keyed by its own slot, because the hero decides
its slot once (on a resume, or at the next 05:00 / 18:00 boundary, never when
`daySlot` / `nightSlot` change): unkeyed, the second sample would reuse the
first one's element and keep showing the first artwork.

The day/night rule itself is unchanged and stays a pure Damascus clock rule
(18:00–05:00 is night), with no network call and no prayer-times dependency. In
the «الشاشة» view the hero follows the phone's real time; the two hero views
exist precisely so both artworks can be seen at any hour.

## Install it on the phone

The workflow publishes one artifact, `adhkar-preview-apk`
(`adhkar-preview.apk`, debug, retained 14 days).

**From the phone, in Termux** (gh is installed):

```bash
gh run list --workflow adhkar-preview.yml --limit 1
gh run download <run-id> -n adhkar-preview-apk -D ~/storage/downloads/adhkar-preview
```

Then open the downloaded `adhkar-preview.apk` from the Files/Downloads app and
allow the install (Android will ask once, because it is a debug-signed build).

**Or from the run page**: Actions → *Adhkar Preview APK* → the run → Artifacts →
`adhkar-preview-apk`.

**Or run it live** from any machine that has Flutter (not this checkout):

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -t lib/features/adhkar_preview/main.dart
```

## Remove before production

The preview is kept out of PR #41 on purpose: this branch is cut from
`feature/adhkar-screen`, so the PR is still exactly the change that was
reviewed. Because of that, **deleting this branch removes the preview
completely** — nothing needs to be reverted.

If any of these files ever end up on another branch, delete them there:

| Path | What it is |
| --- | --- |
| `lib/features/adhkar_preview/` | the whole harness (entry point, app, home) |
| `test/features/adhkar_preview/` | its two tests (isolation + behaviour) |
| `.github/workflows/adhkar-preview.yml` | the preview APK workflow |
| `tool/patch_android_preview.py` | the preview-only `android/` patch |
| `docs/adhkar-preview.md` | this document |

There is nothing else: no route, no tab, no provider, no shell entry, no l10n
key, no `pubspec` entry and no production file was touched. Two tests hold that
down and fail the build if it ever changes:

* `adhkar_preview_isolation_test.dart` proves the preview reaches the real
  screen and nothing production-wired (no router, shell, tab pager, bottom bar,
  data or logic layer, and no Supabase/Firebase/Google/dotenv package), and that
  no file under `lib/` outside the folder imports the preview;
* `adhkar_preview_test.dart` proves the harness actually works: the real screen
  with its six tiles renders, it renders in the light theme as well as the dark
  one, both hero artworks are reachable, and the cards are inert until the
  simulation switch is on.

`tool/patch_android_preview.py` is deliberately **shared**: its identity comes
from `PREVIEW_APPLICATION_ID` / `PREVIEW_LABEL`, so the Azkar Lab preview
workflow (which sets those, too) can use the same script. It fails loudly when
either is missing rather than producing an APK that could collide with the real
app.

The preview publishes no GitHub release and no OTA patch, changes no `version:`
in `pubspec.yaml`, and therefore needs no `release_notes/` entry.

## Manual verification list (owner, on the phone)

1. Install the APK; confirm it appears as **Adhkar Preview** and that Khatwa
   itself is untouched and still launchable.
2. Open it. It starts in the **dark** theme. The banner shows «الأذكار» large on
   the **right**, the supporting line «نور في القلب .. وطمأنينة في الحياة» under
   it, and a thin gold line with a **mosque diamond** centred under that. The
   line is exactly as wide as the supporting phrase, not as wide as the text
   block. No second «الأذكار» is drawn anywhere.
3. Confirm the ground behind the screen is **Khatwa's own screen colour** in
   that mode — it must match the app's other screens, not a separate green.
4. The **daily remembrance capsule** sits at the banner's **bottom-right**: the
   excerpt on its left, a small gold dot on its right, on a translucent
   deep-green pill with a hairline. Its type is a little larger than the old
   circle's, while its weight, colour and right-side alignment are unchanged.
   Tap it: the sheet opens with the whole text, and its source where one is
   known. It shows another remembrance tomorrow.
5. Scroll «مجموعات الأذكار»: six wide cards in two columns, **الصباح first on
   the right**, small gaps and a thin outer margin — the grid reaches the screen
   edges.
6. Each card: the photo fills it, **no top/bottom borders, strips or footer
   panel**, the gold category disc at the **upper right**, title and subtitle at
   the lower right.
7. Each card's capsule, left to right: the **list mark at the far left**, the
   real count immediately beside it, then the **gold circular button at the far
   right** (arrow pointing **right**, never mirrored) — «15 ذكرًا»، «12 ذكرًا»،
   «14 ذكرًا»، «18 ذكرًا»، «20 دعاءً».
8. On **الأدعية**: both hands **and the white sleeves** inside the card on the
   left, «الأدعية» / «دعاء لكل حال» on the right over the emptied side.
9. With «محاكاة وجود وجهة» **off**, tapping a card does nothing (as shipped);
   turn it **on** and the card presses, ripples and the preview answers.
10. Switch **فاتح** then **غامق**: the preview cross-fades with the app's own
    transition. Light is the Morning sage family, dark the Evening deep greens;
    the capsule, the bars and the ground follow, gold stays identical, nothing
    flashes.
11. Open **الألوان** in each mode: one family per mode, a different primary
    green in each, and «زر أساسي» readable in both.
12. **نهار** and **ليل** show the two approved artworks; the copy and the
    ornament are unchanged.
13. **النظام** follows the phone's own day/night setting.
14. At font scale 1.3 and 2.0 nothing overflows — the capsule's excerpt
    ellipsises instead of clipping.
15. RTL and safe areas: the first tile is the right-hand one; nothing hides
    under the status bar or the gesture strip; the screen scrolls vertically
    only.
