# Splash & launch — the design pass

The product owner's third export (`khatwa_splash_flutter.zip`) replaced the
launch screen, the tagline changed everywhere the app shows it, and the native
launch frame was re-checked end to end. **The design is untouched**: colours,
sizes, spacing, radii, shadows, the timeline and the wording are the export's —
nothing was restyled or "improved".

## What was integrated

| Piece | File | What it is |
| --- | --- | --- |
| `LaunchApp` | `lib/ui/screens/splash/launch_screen.dart` | The `ScreenUtilInit` + `MaterialApp` host `AppBootstrap` renders while startup runs |
| `LaunchScreen` | same file | The sequence itself: flat emerald ground, halo, app icon, the name, the tagline |
| `KhatwaWordmark` | `lib/ui/screens/splash/khatwa_wordmark.dart` | The name «خطوة» as **vector outlines** (body + its three dots) taken from the app's own font, IBM Plex Sans Arabic Bold, so the letters join exactly as the font draws them and the reveal never depends on text layout |

The previous launch screen was deleted in the same change (the export is the
whole replacement, as asked — nothing of the old dotted-pulse screen survives).

## The sequence, and why startup never waits for it

One controller drives everything over 2.5 s:

| Beat | When | What |
| --- | --- | --- |
| halo | 0.1 s → 1.3 s | a faint light behind the icon fades in |
| icon | 0.1 s → 0.8 s | rises, scales in, sharpens |
| name | 0.40 s → 1.9 s | melts in right-to-left through a soft edge, from warm white to white |
| dots | as the reveal reaches each letter | each nuqta arrives with its own letter |
| tagline | 1.45 s and 1.9 s | two beats: «خطوة صغيرة..» then «تبني عادة عظيمة» |

**The sequence is presentation only — startup never waits for it.** The moment
`.env`, storage, Supabase and Firebase are done the app hands over, however far
in the animation has got. There is no `Future.delayed`, no minimum display and no
timer in the startup path (`grep` for `delayed`/`Stopwatch`/`minimumDisplay` in
`lib/core/bootstrap/app_bootstrap.dart` returns nothing).

> **The export proposed a wait, and it was not taken.** Its bundled
> `app_bootstrap.dart` added `LaunchScreen.minimumDisplay` (2700 ms) plus a
> `Stopwatch` and a `Future.delayed` so the sequence always finished. That is
> exactly the artificial delay the owner ruled out, so the repo's bootstrap was
> left as it is — it already hands over as soon as the real work is done. The
> export's constant was **not** carried into the screen, so nothing can wait on
> it by accident. A handover mid-sequence is the intended behaviour, not a bug.

A reader with **reduce-motion** on gets the end state immediately: the controller
jumps to 1 instead of playing (`MediaQuery.disableAnimationsOf`).

## Scaling

Every size is `.w` / `.h` / `.sp` against the shared **392.73 × 800.73** frame
(the factor is 1.0 there, so the design frame is pixel-identical), matching every
other screen:

| Design value | Converted | Why |
| --- | --- | --- |
| icon 132, its radius 32 | `132.w` (both axes), `32.w` | a square/rounded shape keeps `.w` on both axes |
| halo 380 | `380.w` (both axes) | a circle |
| name width 200 | `200.w` | this one *is* the wordmark's scale (`_nameWidth / wordmark.width`) |
| gaps 14 / 2 / 7 | `14.h`, `2.h`, `7.w` | vertical gaps are `.h`, horizontal `.w` |
| tagline 17 | `17.sp` | text |
| tagline padding 24 | `24.w` | horizontal |

Left raw **on purpose**: animation offsets and distances, alphas, curves, the
blur sigmas, the shadow blur/offset, the unitless `TextStyle.height`, the sequence
length in seconds, and `cacheWidth` (a decode hint, not a layout size). The
painter's own numbers stay raw because they are animation and blur tuning inside
an already-scaled canvas — the wordmark's size comes from `_nameWidth`, so the
name scales as a whole.

## The native ground: why no icon is drawn in it

`LaunchScreen`'s **first frame is the flat emerald and nothing else** — every
layer starts at zero opacity, and the painter returns before drawing when
`arrival <= 0`. That is deliberate: the native launch frame is that same flat
ground, so the handoff has nothing to flash.

The generated native frame (all verified by running
`node tool/generate_brand_assets.mjs` into a scratch `res/` and reading the
output):

| Resource | Value | Notes |
| --- | --- | --- |
| `values/colors.xml` → `splash_background` | `#0E4F45` | **exactly** `KhatwaColors.hero` |
| `values/colors.xml` → `splash_background_night` | `#0E4F45` | the same on purpose — dark mode has no black flash |
| `values/styles.xml` → `LaunchTheme.windowBackground` | `@color/splash_background` | with the status/nav bar tinted the same and light icons |
| `values-night/styles.xml` | `@color/splash_background_night` | |
| `values-v31/styles.xml` (Android 12+) | `windowSplashScreenBackground` = the emerald, `windowSplashScreenAnimatedIcon` = `@drawable/splash_blank` (**transparent**) | the system icon is suppressed on purpose |
| `drawable/launch_background.xml`, `drawable-v21/…` | the same emerald | **newly written** — see below |

> **The app icon is deliberately not placed in the native frame**, even though
> the design puts one on screen. The Flutter sequence *starts from nothing*, so a
> static icon painted by the system would have to vanish and fade back in — it
> would create exactly the flash it is meant to remove. The native frame matches
> the Flutter splash's **first** frame, which is the only frame the app can be
> sure to have reached. This is the same reasoning that already suppressed
> Android 12's system icon (`splash_blank`).

**What changed natively:** only `tool/generate_brand_assets.mjs`. Flutter's
template ships `drawable/launch_background.xml` (and its `v21` twin) painting
white; nothing points at them — `LaunchTheme` names the colour directly — but a
white launch drawable is exactly how this flash comes back the day a template
change points the theme at it again. The generator now writes both as the same
flat emerald, so the two definitions can never disagree. The colour itself was
already exact and is unchanged.

**The guard:** `test/brand_ground_test.dart` reads the generator's `HERO`
constant and fails when it no longer equals `KhatwaColors.hero`. The two live in
different languages and neither can see the other, so this is the only place the
invariant can be checked without a device.

## The tagline

«خطوة نحو رضا الله» is gone from the app; the tagline is now
**«خطوة صغيرة.. تبني عادة عظيمة»**.

| Surface | What changed |
| --- | --- |
| Splash | two new keys — `launchTaglineLead` («خطوة صغيرة..») and `launchTaglineTrail` («تبني عادة عظيمة») — because the design reveals it in two beats |
| About (`l10n.appTagline`) | the new sentence, in both arb files |
| Share sheet (`_appShareText()` in `profile_screen.dart`) | the title line, with its comment corrected so it no longer claims to be verbatim from the prototype |
| Share text (`AppConstants.shareTextAr`) | the same sentence |
| Login | unchanged and already correct: it uses `loginSmallStep`, which already reads «خطوة صغيرة.. تبني عادة عظيمة» |

The splash no longer uses `appTagline` at all, so that key is now About's (and
the share texts'). Nothing else in `lib/`, `test/`, `docs/` or `tool/` contained
the old sentence.

**Left alone on purpose:** `design_reference/` (the approved prototype and
handoff) still shows the old tagline. It is the record of what was approved on
that date and is not a surface users read; rewriting it would falsify the
export. The app's own surfaces are the ones above.

## Verification

Done here (no Flutter or Android SDK in this checkout):

- `./tool/preflight.sh` — format, parse and the 80-character rule.
- The generator run into a scratch `res/` and every produced XML read back (the
  table above); `#0E4F45` in the resources equals `Color(0xFF0E4F45)` in
  `lib/core/theme/app_theme.dart`.
- `grep` proof that the startup path holds no delay, and that the old tagline is
  absent from `lib/`.
- CI: format → pub get → build_runner → analyze → test (including the new
  ground guard).

### What CI caught (and why it is written down)

Two families, both in the export's own file and both behaviour-neutral:

1. **`missing_whitespace_between_adjacent_strings`** — 33 boundaries in
   `khatwa_wordmark.dart`. The path data is split across adjacent literals to
   stay inside the 80-character rule, and the analyzer wants whitespace wherever
   two literals meet. Every piece now ends with a space — an SVG separator the
   parser ignores — so the fix is invisible in the render, and the geometry was
   **proven** unchanged rather than assumed: the parser's token stream over the
   new data equals the export's exactly (499 body tokens, 9 dot tokens) using the
   same regex `KhatwaWordmark.parse` uses. The class doc and this note exist so
   the spaces are not "tidied" away.
2. **Six findings in `launch_screen.dart`** — two `noop_primitive_operations`
   (`toDouble()` on a value that is already a `double`), three
   `cascade_invocations` (every group of canvas calls is now a single cascade:
   the two `saveLayer`s, the letters' `drawPath`, the mask's `drawRect` and its
   `restore` are one, and the per-dot block already was — the third turned up
   only after the first two were merged, because merging them created the pair
   the analyzer then wanted merged too), and one `unnecessary_raw_strings` in the
   guard test (its regex contains a `'`, so the double quotes stay but the `r`
   prefix goes).

   The cascades were proven **order-preserving**, not assumed: both structures
   were run against a logging fake canvas — `translate → saveLayer → saveLayer →
   drawPath → drawRect → restore`, then the per-dot
   `save → translate → scale → translate → drawPath → restore`, then the outer
   `restore`, with the same five opens and five restores.

`tool/preflight.sh` cannot catch any of these: it checks formatting and the
80-character rule, not the analyzer's rules — so they are CI-only discoveries,
which is exactly why CI is the gate (see `AGENTS.md`).

## A device still has to prove

Not tickable from CI:

1. **Cold start shows no flash** — emerald to emerald, no white or black frame,
   light and dark mode.
2. **A slow start** (network off, or a cold cache) still shows no flash: the
   native ground stays up until Flutter's first frame.
3. **The handover is instant** — the app reaches the wird as soon as startup is
   done; seeing the sequence cut mid-way is correct, not a defect.
4. **Reduce-motion** (system setting) shows the name, icon and tagline at once.
5. **Android 12+** paints no system icon over the emerald before Flutter starts.
6. **The tagline reads «خطوة صغيرة.. تبني عادة عظيمة»** on the splash, on
   «عن التطبيق» and in the share sheet.
7. Light and dark; a narrow, a wide and a short screen (the tagline is in a
   `FittedBox`, so it scales down rather than wrapping).
8. An OTA patch carrying the splash (Dart-only) still applies and rolls back
   cleanly.

> **The next ship must be a release, not a patch.** This pass changes the
> generated native resources (the launch drawables), which is part of the
> native fingerprint a patch is compared against — and the next ship was already
> a release because of the local-reminder plugin. The release job's own
> `PATCH_NO_CHANGES` check is what proves it.
