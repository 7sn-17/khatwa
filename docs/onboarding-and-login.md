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

## Wiring: one place decides

The router owns **all** of it. `appRouter` is a `@Riverpod(keepAlive: true)`
provider whose `redirect` runs *before any route is built*, so there is never a
frame of a screen the member should not be seeing:

| Who | Where a launch (or a navigation) lands |
| --- | --- |
| signed in | `/` — the app. The first-run screens **and** login are skipped outright, with no flash: the session is read synchronously off the client, not from the auth stream, which has not emitted yet |
| signed out, screens not yet seen | `/onboarding` |
| signed out, screens seen | `/login` |
| signed out, anywhere else (`/`, the reader) | `/login` |

That is also what removes a member from the app's own screens **the moment they
sign out**: the router is asked to refresh whenever the auth state changes, so a
sign-out lands on login at once — again, without any screen deciding it for
itself. The router is built once and never rebuilt on an auth event, because a
new `GoRouter` would throw away the member's place in the app.

Two consequences worth knowing:

- `_OnboardingRoute` owns only the flag. `onDone` — both «تخطّي» and the last
  slide's «ابدأ رحلتك» — writes `onboarding_seen` **first**, so a launch that
  dies immediately after still counts as seen, and then asks for `/login`; the
  redirect settles where that really is.
- `_LoginRoute` owns only the button: the spinner while it waits (`isLoading`),
  one clean sentence when sign-in really fails (`loginFailed`), and nothing at
  all when the Google picker is cancelled (the repository returns `false` for
  that). It does not navigate — a successful sign-in changes the session, the
  router refreshes, and the redirect moves the member home. Nothing is claimed
  before the server answers, and the button is dead while the call is in flight.

`session` (in `auth_provider.dart`) is the new piece that makes this possible: a
provider that reads the restored session off the client **synchronously** while
still watching the auth stream, so it is live for a sign-out and correct on the
very first frame.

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

The hexes above are the prototype's own, kept for the audit trail. Since
2026-12-17 the token column is what the app follows and the two identities are
the owner's: **Morning** sage `#63845F` on light surfaces, **Evening** deep green
`#123D32` on dark ones (gold unchanged in both). See `AGENTS.md` → *Design
system → Tokens*.

Sizes were audited the same way (`.card` 26px radius, `.pg b` 50px, `.bar` 8px
and radius 9px, `.fin` 48px and radius 15px, `.sheet` radius 34px, `.txt`
122px, `.next` 56px and radius 18px with a 20px arrow, `.dots` 7px/26px) — each
one is the exported value scaled, unchanged.

## Verification

- `./tool/preflight.sh` — format, parse and the 80-column rule: **ok**.
- **CI is green** (`.github/workflows/ci.yml`: format → `pub get` →
  `build_runner` → `analyze` → `test`, zero issues in the analyze step, tests
  passing). There is no Flutter or Android SDK in the authoring checkout, so
  analyze and test happen only on CI — which is why the work was pushed and read
  back rather than trusted.
- Static checks run locally because they catch this change's own failure modes:
  every `l10n.*` key used by the three touched files exists in **both** arb
  files; no `const` constructor that now holds a scaled value survives (47 were
  removed) and no const-able child was left un-`const` behind them (3 were
  restored); no unsuffixed pixel value remains on a layout property; and no
  reference to the removed `CachedNetworkImage` remains.
- **A lint question can be settled locally** without Flutter: a scratch
  Dart-only project whose `analysis_options.yaml` includes
  `package:very_good_analysis/analysis_options.yaml` runs the *real* ruleset
  through `dart analyze` (`dart pub get` works here). That is how
  `use_setters_to_change_properties` was answered — three candidate shapes,
  one clear winner — before pushing rather than after. It cannot see Flutter or
  riverpod_lint rules, only the shape of plain Dart.

### What CI caught (and why it is written down)

Three rounds, all of them real, none of them visible to `dart format`:

1. the package's library is `android_intent.dart`, the plugin's own name is not
   a URI; a redundant `const`, three unnecessary braces and a `final` the wheel
   writes back; and a key that had been dropped when the arb additions were
   redone by hand;
2. `math.max(0, <double>)` infers **`num`** — so the step-dots value stopped
   being a `double` and `Color.lerp` refused it. The lint that asked for an int
   literal was right, but the call needs its type argument to stay a double
   (`math.max<double>(0, …)`). The same latent bug was in the ambient painter's
   star twinkle. Settled against the analyzer with a standalone snippet, not by
   guessing;
3. doc references to `redirect` / `refreshListenable` — named parameters of the
   `GoRouter` constructor, not symbols in scope.

The lesson is recorded here on purpose: a change that cannot be run locally has
to be read back from CI, and every one of these was simpler than the guess.

## A device still has to prove

1. A fresh install opens the onboarding screens; a reload does not.
2. «تخطّي» goes **straight to login** from any slide (it no longer walks to the
   last one); «التالي» walks the three; «ابدأ رحلتك» also reaches login. The
   wird slide's range reads «41 ← 45» in RTL — start on the right, end on the
   left, never reversed.
3. Google sign-in lands on the app (Today) in under 10 seconds, and the button
   shows its spinner while it waits.
4. A cancelled picker shows nothing; a real failure shows one sentence.
5. **Signing out lands on the login screen at once** (not on the app's screens,
   and not only after a relaunch).
6. **Relaunching while signed in goes straight to the app** — no onboarding
   slides, and no flash of the login screen.
7. Both screens in light **and** dark mode (the theme follows the phone).
8. A narrow and a wide phone, and a short screen (the sheet must not clip).
9. The friends' avatars load, and their letter fallbacks appear with no network.
10. An OTA patch can carry these two screens (pure Dart + assets).
11. **A tapped notification opens the right screen** — the group's wird when it
    names a group, Today when it does not — from the app running in the
    background, and on a cold start from a stopped state.

## A tapped notification now opens the right screen

**The gap.** `_open` in `push_notifications.dart` navigated to
`/groups/<id>/wird`, and no such route exists, so a tap landed nowhere.

**Why a path could not carry it.** A group's wird lives inside the shell's
**Today tab**, and *which* group that tab shows is **state** there
(`SelectedGroupId` holds the choice; `currentGroupProvider` resolves it against
the member's real groups). A route for it would have to render a second
`AppShell` — two entries for one screen, resetting its tab and scroll state
whenever the member moved between them — or the redirect would have to produce a
side effect, and a redirect can be re-run into.

**The fix: the request is a value the shell consumes.**
`openTodayProvider` (`lib/logic/providers/open_today_provider.dart`) holds the
request — Today, plus the group a tap named when it named one. `_open` writes it
and asks the router for the shell (`go('/')`); signed out, the redirect sends
the member to sign-in instead and the request is never applied. The shell takes
it from there:

- **while it is up:** a listener in `AppShell.build` shows the group at once;
- **on a cold start** (the app was killed, so the tap is handled before the shell
  exists at all): `initState` picks up the request that is already waiting, and
  shows it post-frame.

"Showing" it means: the shell switches to the Today tab, and — when the tap
named a group — that group is chosen (`SelectedGroupId.select`, the state the
Today tab reads). Either way the request is marked consumed, so it cannot be
applied twice. A group the member is **not** in (a stale notification) does not
become their chosen group: with the group list loaded, a request for an unknown
group is dropped (`currentGroupProvider` would fall back anyway, but the stored
choice should not be a lie). Before the list has loaded, the request applies and
resolution falls back if it has to.

The payload already carries what the fix needs: `send-notifications` adds
`data.group_id` whenever the queued row has a group (`if (row.group_id)
data.group_id = row.group_id`), and `PushMessage.groupId` reads it back. A
notification with **no** group — a personal milestone, the weekly summary —
opens Today without changing which group is shown: a tap always takes the member
into the app.

## 2026-12-29 — legal links on login and About

- The login sheet replaces the old "progress is saved" note with «بالمتابعة،
  فإنك توافق على شروط الاستخدام وسياسة الخصوصية»; both phrases are blue,
  underlined, tappable links.
- About now has a «السياسات والشروط» section with «سياسة الخصوصية» and «شروط
  الاستخدام» rows. Both login and About open the public landing pages in the
  device/app language: `https://7sn-17.github.io/privacy` and `/terms` (Arabic)
  or `/en/privacy` and `/en/terms` (English), via `AppConstants`.
