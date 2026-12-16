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
| `lab_hero.dart` | the wide, full-bleed banner: «الأذكار» large and dominant, the supporting line under it, and the **daily remembrance** in a floating circle near the bottom |
| `lab_category_card.dart` | a wide landscape card: photo to the edges, icon at the upper **right**, words at the lower right, and the floating **capsule** bar (list mark + real count on the left, gold right-pointing button on the right) |
| `lab_screen.dart` | the composition: hero, section row, two-column grid with 8 dp gaps, reminder strip |
| `lab_content.dart` | the remembrances, the deterministic daily pick, the excerpt rule and the lab's category counts |
| `dhikr_detail_sheet.dart` | the sheet behind the circle: the whole text, its source when one is known |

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
boundary with an ellipsis in the circle, and shown whole in the sheet.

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
   * «الشاشة»: **the refined Azkar Lab design** — a wide immersive banner, the
     daily remembrance circle, and six wide category cards with floating
     capsule bars (see below). It is built inside the lab, so the production
     Adhkar screen and the app itself are untouched;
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

1. Install `adhkar-preview.apk`; confirm it appears as **Adhkar Preview** and
   that Khatwa itself is untouched and still launchable.
2. Open it. It starts in the **dark** theme. Confirm the banner carries
   «الأذكار» **inside it**, above the supporting phrase «نور في القلب ..
   وطمأنينة في الحياة», with comfortable space between the two — and that no
   second «الأذكار» is drawn above the banner.
3. Confirm the banner still shows the verse ﴿ أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ
   الْقُلُوبُ ﴾ with «(الرعد: 28)» under the gold ornament.
4. Scroll through «مجموعات الأذكار»: six tiles in two columns, in the order
   أذكار الصباح، أذكار المساء، أذكار النوم، أذكار الصلاة، أذكار متنوعة، الأدعية —
   with **أذكار الصباح first, on the right**. Confirm no numbers on the tiles and
   no «عرض الكل».
5. On every tile, confirm the picture is untouched at the top and only its lower
   band is darkened behind the words — no grey wash over the whole photograph.
6. On the **الأدعية** tile, confirm the raised hands sit in the **left** half of
   the card with space to their right, that both palms and fingers are whole and
   naturally lit, and that the shading does not reach them.
7. On **every** tile, confirm the bottom strip is green — the morning sage, not
   brown — and that its gold arrow disc is unchanged. All six, not just one.
8. Tap a tile: nothing happens. That is correct as shipped — no destination
   exists yet.
9. Turn the simulation switch on and tap a tile again: the card presses, ripples,
   and the preview answers. Turn it off again.
10. Switch the theme to **فاتح**, then **غامق**: the whole preview switches with
    the app's own cross-fade. Light is the **Morning** identity (a soft
    green-tinted ground, white cards, sage chips and hairlines); dark is the
    **Evening** identity (a deep green ground and cards). The six strips follow
    it — sage → deep green — gold stays gold in both, and nothing flashes.
11. Open **الألوان** in each mode and compare the two: the ground, card, chip,
    hairline, type, action green, gold and strip are one family per mode, and
    the primary green is **different** in each. In both, «زر أساسي» is white on
    that green — confirm it is readable.
12. Switch to **نهار** and **ليل** and confirm both artworks are the ones you
    approved, with the copy and ornament unchanged.
13. Set **النظام** and confirm the preview follows the phone's own day/night
    setting.
14. With the system font scale at 1.3 and at 2.0, confirm nothing overflows or
    clips, and that the grid and the reminder strip stay readable.
15. Scroll the whole screen and confirm it moves vertically only — there is no
    horizontal swipe of any kind.
