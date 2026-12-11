# Onboarding & Login — the design pass

Two owner design exports, integrated natively and wired to the app's own logic.
This note records what was placed, how it is wired, the one approved UI change,
and what a device still has to prove.

## What was integrated

| Screen | File | What it is |
| --- | --- | --- |
| Onboarding | `lib/ui/screens/onboarding/onboarding_screen.dart` | Three animated slides — the wird card, the friends orbit, the streak — on the emerald hero with a rising sheet, `تخطّي` and a next/start button |
| Login | `lib/ui/screens/login/login_screen.dart` | Replaces the previous login design: the deep-emerald hero (icon, wordmark, tagline, step dots) and a sheet that rises with the single Google button |

Both are **native Flutter**. No HTML, CSS or JS was copied from the owner's
prototype, and there is no WebView anywhere.

The design is **untouched**: colours, sizes, spacing, radii, gradients, shadows,
animation timings and copy are the export's, exactly. The screens read
`KhatwaColors.*` and `AppTheme.fontFamily` as exported, and the export's own
literals are preserved verbatim (`0xFF1B332B` for the dark wird card,
`0xFFD3DFDA` for the inactive page dot, `0xFFF0CF86` for the gold glow and the
flame) rather than "tidied" into tokens.

`LoginScreen`'s public interface (`onGoogleSignIn`, `isLoading`, `errorMessage`)
is identical to the screen it replaces, so the existing route wiring was kept
as-is.

## Wiring

**The onboarding screens show once, on the first launch.** `/onboarding` is the
router's `initialLocation`, and `_OnboardingRoute` in `app_router.dart`:

- reads the `onboarding_seen` flag from SharedPreferences **before it builds
  anything**, so a member who has already seen the screens never sees one flash:
  the route renders nothing and moves the router to `/login` post-frame;
- writes that flag in `onDone` — which is both «تخطّي» (skip animates to the last
  slide) and the last slide's «ابدأ رحلتك» — and only then goes to `/login`, so a
  launch that dies immediately after still counts as seen.

**Sign-in** is the flow that already existed and is unchanged: `_LoginRoute`
calls `authRepositoryProvider.signInWithGoogle()`, shows the button's own
spinner while it waits (`isLoading`), turns a thrown error into one sentence in
the flat box under the button (`loginFailed`), treats a cancelled Google picker
as nothing at all (the repository returns `false` for that), and moves to `/` as
soon as `authStateChanges` reports a session. Nothing is claimed before the
server answers, and the button is dead while the call is in flight.

A returning member with a live session therefore goes
`/onboarding` → `/login` → `/` on start. That is the export's own design, kept
deliberately: one extra hop, and the login screen is on screen for a frame or
two. If it ever reads badly on a device, the fix is a session check in the
onboarding route — not a change to either screen.

## The one approved UI change

In the first slide's card, the row is `[from] ← [to]`, where `from` counts
`1 → 41` and `to` counts `5 → 45`. The product owner asked for the two numbers to
trade places, so the elements were exchanged: the one that ends at **45** now
sits where the one that ends at 41 sat, and each keeps its own count-up range.
The `←` stays between them. Nothing else on either screen was touched.

(A short comment sits above that `Row` in the source, so the order is not
"corrected" back by a later change.)

## Scaling

The exports were authored in raw logical pixels; every other screen in the app
scales with `flutter_screenutil`. The two screens were converted to the app's
standard — `.w` for widths, horizontal padding and gaps, `.h` for heights and
vertical padding, `.sp` for type — against the shared design frame
(392.73 × 800.73), where the scale factor is exactly 1.0, so the design on that
frame is pixel-identical while other screen sizes now scale.

Two rules were applied deliberately:

- **A round or square shape keeps `.w` on both axes** (`width: 34.w,
  height: 34.w`), because `N.w` and `N.h` diverge on a screen whose aspect
  differs from the design frame, and a circle would become an ellipse. This is
  the repo's own convention (see `SubHeader` in `khatwa_widgets`).
- **Motion, not layout, stays raw**: animation offsets and amplitudes, alphas,
  shadow blur, font-weight, the unitless `TextStyle.height`, and
  `Duration`s are untouched. Painter internals that size *with* a widget (the
  orbit's dashes, the dashed ring's radius and dash length, the glow centres and
  radii) were scaled so each keeps its relationship to the widget it surrounds.

Two places where the owner's HTML and the owner's Flutter export disagree by a
pixel or two — the skip chip's vertical padding (HTML 8, export 9) and the
finish button's check glyph (HTML 26, export 28) — follow the **export**, and
were left alone.

## Strings

`lib/l10n/app_ar.arb` and `app_en.arb` gained the 17 keys the two screens use
(2 for login, 15 for onboarding), and `loginWelcomeTitle` took the export's
wording: «مرحبًا بك في خطوة» (it read «أهلاً بعودتك», which is wrong for a member
who has never signed in).

`onboardingWeekDays` renders the seven day circles letter by letter. The export
shipped it rotated by one — «حنثرخجس» — which is not a word; it is corrected to
**«سحنثرخج»** (السبت، الأحد، الاثنين، الثلاثاء، الأربعاء، الخميس، الجمعة).

Eleven dead login keys were deleted with it: the eight the replaced screen owned
(`loginBoldStatement`, `loginWarmNote`, `loginFeature1/2/3Title`,
`loginFeature1/2/3Detail`) plus three that were already unused leftovers of an
older login screen (`loginWithGoogle`, `loginTagline`, `loginHint`). Nothing in
`lib/`, `test/`, `docs/` or `tool/` referenced any of them.

Two changes the app's own rules required, with no visual effect:

- the friends' avatars render through **`KhatwaImage`** (the app-wide one-year
  disk cache, 200 ms fade) instead of a bare `CachedNetworkImage`, as
  `AGENTS.md` requires for every remote image. The five URLs and the letter
  fallbacks (م/س/ل/ي) are the design's;
- the two Material glyphs the design uses on slides 2 and 3
  (`Icons.favorite`, `Icons.local_fire_department`) are kept **as exported** —
  they match the prototype's own filled shapes, and this was an explicit
  decision, not an oversight against the "Lucide everywhere" rule.

## Palette audit (design ⇒ app)

The HTML's custom properties were checked one by one against the tokens the
screens use; every one is an exact match, which is why the export could use
them directly.

| Design (`:root`) | App token | |
| --- | --- | --- |
| `--hero:#0E4F45` / `--deep:#0A3A33` | `KhatwaColors.hero` / `.heroDeep` | ✓ |
| `--gold:#C08A2E` / `--gold2:#F0CF86` | `KhatwaColors.gold` / `.goldTextDark` | ✓ |
| `--pri/--btn:#0E5A4F` | `KhatwaColors.emerald` | ✓ |
| `--soft:#E2EFEA` / `--dot:#D3DFDA` | `KhatwaColors.lightSoft` / export literal (`#D3DFDA`) | ✓ |
| `--ink:#12211F` / `--muted:#66766F` | `KhatwaColors.lightInk` / `.lightMuted` | ✓ |
| dark `--sheet:#142520`, `--card:#1B332B`, `--ink:#E7F0EC`, `--muted:#93A8A0`, `--soft:#22372F`, `--pri:#4CC5A5` | `darkCard` / export literal / `darkInk` / `darkMuted` / `darkLine` / `emeraldDark` | ✓ |

Sizes were audited the same way (`.card` 26px radius, `.pg b` 50px, `.bar` 8px
and radius 9px, `.fin` 48px and radius 15px, `.sheet` radius 34px, `.txt`
122px, `.next` 56px and radius 18px with a 20px arrow, `.dots` 7px/26px) — each
one is the exported value scaled, unchanged.

## Verification

- `./tool/preflight.sh` — format, parse and the 80-column rule: **ok**.
- CI (`.github/workflows/ci.yml`): format → `pub get` → `build_runner` →
  `analyze` → `test`. There is no Flutter or Android SDK in the authoring
  checkout, so analyze and test happen only on CI.
- Static checks run locally because they catch this change's own failure modes:
  every `l10n.*` key used by the three touched files exists in **both** arb
  files; no `const` constructor that now holds a scaled value survives (47 were
  removed) and no const-able child was left un-`const` behind them (3 were
  restored); no unsuffixed pixel value remains on a layout property; and no
  reference to the removed `CachedNetworkImage` remains.

## A device still has to prove

1. A fresh install opens the onboarding screens; a reload does not.
2. «تخطّي» jumps to the last slide; «التالي» walks the three; «ابدأ رحلتك» and
   «تخطّي» both reach login.
3. Google sign-in lands on the app (Today) in under 10 seconds, and the button
   shows its spinner while it waits.
4. A cancelled picker shows nothing; a real failure shows one sentence.
5. Both screens in light **and** dark mode (the theme follows the phone).
6. A narrow and a wide phone, and a short screen (the sheet must not clip).
7. The friends' avatars load, and their letter fallbacks appear with no network.
8. An OTA patch can carry these two screens (pure Dart + assets).
