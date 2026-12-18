# Adhkar screen — motion and animation audit

> **Historical note (1.2.0):** this audit covered the earlier tab-body
> `AdhkarScreen` (still present, unrouted, with its tests). Production 1.2.0
> uses `AdhkarLandingScreen` (the refined landing composition) and the reading
> screen; the motion rules below still apply to both.

Written **before** the Adhkar screen was integrated (Phase B of the master
directive). Its purpose is to make the new screen feel native: every motion the
screen uses is either an existing Khatwa token/helper or a documented local
decision, and nothing it does can compete with the shell.

Every value below was read from the source at the time of writing
(`origin/main`, branch `feature/adhkar-screen`). Line numbers are the ones the
values live at in this tree.

## 1. The existing Khatwa motion system

There are exactly three places motion is defined, and the Adhkar screen uses
all three rather than inventing a fourth:

| Layer | File | What it owns |
| --- | --- | --- |
| Tokens | `lib/core/theme/design_tokens.dart` (`KhatwaMotion`) | the four durations and the three press scales |
| Shared widgets | `lib/ui/widgets/*` | the press/ripple/scale wrappers, the skeleton, the load gate, the theme cross-fade |
| The shell | `lib/ui/widgets/tab_pager.dart`, `navigation_and_feedback.dart` | tab arrival, the bar's spring, the finger-follow |

## 2. Exact constants and their sources

`KhatwaMotion` — `lib/core/theme/design_tokens.dart`:

| Constant | Value | Line |
| --- | --- | --- |
| `KhatwaMotion.view` | 250 ms | 359 |
| `KhatwaMotion.control` | 200 ms | 362 |
| `KhatwaMotion.press` | 130 ms | 365 |
| `KhatwaMotion.themeSwitch` | 300 ms | 368 |
| `KhatwaMotion.pressScaleButton` | 0.97 | 371 |
| `KhatwaMotion.pressScaleStrip` | 0.985 | 374 |
| `KhatwaMotion.pressScaleSwitch` | 0.96 | 377 |

The brief's provisional numbers were checked one by one and **all of them are
correct** — including `press` 130 ms (not the 150 ms some widgets hardcode; see
§3).

Shell motion:

| Constant | Value | Source |
| --- | --- | --- |
| `kTabArrival` | 340 ms, `Curves.easeOutCubic` | `tab_pager.dart:10` (used at `:65`) |
| bottom-bar spring stiffness | 175 | `navigation_and_feedback.dart:203` |
| bottom-bar damping | `2·√175·0.96` | `navigation_and_feedback.dart:204` |

Loading:

| Behaviour | Value | Source |
| --- | --- | --- |
| load-gate delay before a skeleton | 300 ms | `khatwa_load_gate.dart:40`, `:195` |
| placeholder reveal cross-fade | 150 ms, `easeOut`/`easeIn` | `khatwa_load_gate.dart:118-120` |
| skeleton shimmer sweep | 1400 ms, repeating | `khatwa_skeleton.dart:56` |

Theme:

| Behaviour | Value | Source |
| --- | --- | --- |
| whole-app day/night cross-fade | 300 ms, frozen-frame dissolve | `theme_transition.dart:52` |
| page transitions | `FadeUpwardsPageTransitionsBuilder` (Android) | `app_theme.dart:188-193` |

## 3. Existing card-press behaviour (the one the screen must reuse)

There are three press idioms in the app, and the difference matters:

1. **Wide tappable card/strip — the one this screen needs.**
   `_PressableCard` in `wird_screen.dart:3718-3750` wraps a card in a
   `GestureDetector` (press tracking only — it never owns the tap) around an
   `AnimatedScale` to `KhatwaMotion.pressScaleStrip` (**0.985**) over
   `KhatwaMotion.press` (**130 ms**, `Curves.easeOut`). Sealed `private`, so
   the Adhkar card reproduces exactly that geometry rather than importing a
   screen's private helper.
2. **Button.** `KhatwaButton` (`khatwa_ui.dart:240-250`): `Semantics(button:)` +
   `GestureDetector` + `AnimatedScale` to `pressScaleButton` (0.97) over
   `press` (130 ms).
3. **Generic wrapper.** `KhatwaPressScale` (`khatwa_widgets.dart:17-57`): a
   `Listener` + `AnimatedScale` defaulting to 0.97 over a hardcoded **150 ms**
   — older, and not what the new card should copy.

**Ripple.** The theme sets `splashFactory: InkRipple.splashFactory`
(`app_theme.dart:153`) so no press ever draws Material 3's fragment-shader
sparkle (the "black square" class of bug). The Adhkar card keeps that factory;
its own `InkWell` only tints the splash gold on the photo (`d.gold @ .12`).

## 4. Theme transition

`ThemeTransition` (`theme_transition.dart`) freezes the outgoing frame to an
`ui.Image`, swaps `ThemeData` in one frame (`themeAnimationDuration` is not
animated by the app), then dissolves the frozen image over `themeSwitch`
(300 ms). Consequences for the Adhkar screen:

- read `KhatwaTokens.of(context)` **inside `build`**; never cache a colour in
  `State`, never a `const` theme colour;
- the photo overlays are deliberately **not** theme-dependent (they come from
  the dark token set, `KhatwaTokens.dark`), so the hero/card text cannot snap
  mid-fade — it never changes at all;
- the screen adds **no** theme animation of its own.

Verified by reading `theme_transition.dart` and `app_theme.dart`; nothing under
`lib/ui/screens/adhkar/` may import either.

## 5. Loading and reveal behaviour

`KhatwaLoadGate` / `KhatwaLoadingPlaceholder` (`khatwa_load_gate.dart`) own the
rule set: existing data always wins, nothing for the first 300 ms, a failure
states itself with a Retry, and the swap is a 150 ms cross-fade.
`KhatwaSkeleton` (`khatwa_skeleton.dart`) is the shimmer, drawn at the exact
size of the widget it replaces.

**The Adhkar screen does not use them, and that is deliberate.** Its six
categories are static presentation metadata — there is no provider, no network
read and no async source, so a skeleton would be dead code that can never be
revealed (and the repo's own rule forbids a control or state that can never be
real). The one genuinely reachable state is *empty* (an empty category list),
which reuses `KhatwaEmptyState`. See `docs/adhkar-screen.md` → *States*.

## 6. Pager and gesture constraints

`KhatwaTabPager` gives a tab the horizontal swipe only while the shell is the
route on top (`tabSwipeAllowed`, `tab_pager.dart:24-27`), keeps every visited
tab mounted (`_KeptAlive`, `:225-245`), and ignores a scroll notification whose
`depth != 0`. The Adhkar screen must therefore:

- be a **vertical** scroll view only (`CustomScrollView`) — no `PageView`, no
  horizontal list, no `Dismissible`, no custom horizontal drag recogniser, so
  it can never steal the shell's swipe;
- take the shell's `ScrollController` the way every sibling tab does
  (`WirdScreen`, `MushafScreen`, `GroupsScreen`, `RankingScreen`), so tapping
  the tab it is on still scrolls it to the top (`app_router.dart:375-385`);
- stay mounted across tab switches for free — it holds no timer it cannot
  cancel, and its hero clock timer is cancelled in `dispose`.

The pager is **not** modified.

## 7. Reduced-motion support

The app's convention is `MediaQuery.disableAnimationsOf(context)`. It is already
honoured by `KhatwaSkeleton` (`:62`, `:92`), the onboarding slides, the login
intro, the launch screen, the group log, the admin dashboard, the announcement
popup, the notification banner and suggestion card.

The Adhkar screen honours it in exactly two places:

- the hero's day/night cross-fade becomes `Duration.zero`;
- the card press scale keeps its 130 ms (press feedback is direct-manipulation
  feedback, not decoration, and every existing press idiom in the app keeps its
  duration under reduced motion).

There is **no** first-appearance entrance animation, so there is nothing to
disable there (see §8).

## 8. First appearance — deliberately none

The directive's baseline allows an entrance only "if sibling screens use one".
The tab screens do **not**: `WirdScreen`, `GroupsScreen` and `RankingScreen`
render statically on first build, and only `MushafScreen` runs a local
`_entrance` controller. The Adhkar screen follows the majority and adds none,
which also removes the "it replays every time the member returns to the tab"
hazard (a kept-alive tab rebuilds).

## 9. Prohibited effects — confirmed absent

Searched for and **not used anywhere** in `lib/ui/screens/adhkar/` or
`lib/ui/widgets/design/adhkar_icons.dart`: infinite loops, parallax,
`BackdropFilter`/blur, animated glow, animated shadow, animated gradient,
bounce, decorative scale transitions, competing page transitions.
`HapticFeedback` has **zero** call sites in the whole app, and the screen adds
none. The only `AnimatedSwitcher` rebuilds when the hero's slot actually
changes, keyed by slot, so a rebuild cannot re-trigger a fade.

## 10. Final Adhkar motion table

| Element | Trigger | Duration | Curve | Existing Khatwa source |
| --- | --- | --- | --- | --- |
| Card press | Tap (down/up/cancel) | `KhatwaMotion.press` = 130 ms | `Curves.easeOut` | `wird_screen.dart:3718-3750` (`_PressableCard`, scale `pressScaleStrip` 0.985); `design_tokens.dart:365,374` |
| Card ripple | Tap | theme default (`InkRipple`) | — | `app_theme.dart:153`; splash tint `d.gold @ .12` |
| Hero day/night | Day boundary, app resume, one `Timer` to the next boundary | `KhatwaMotion.view` = 250 ms (0 ms under reduced motion) | `easeOut`/`easeIn` (fade only) | `design_tokens.dart:359`; pattern of `khatwa_load_gate.dart:118-120` |
| Loading reveal | — (no async source; see §5) | — | — | `khatwa_load_gate.dart`, `khatwa_skeleton.dart` (available, unused by design) |
| Empty state | Empty category list | static | — | `KhatwaEmptyState`, `khatwa_widgets.dart` |
| Entrance | — (deliberately none; see §8) | — | — | tab screens render statically |
| Theme transition | Day/night switch | existing 300 ms cross-fade | frozen-frame dissolve | `theme_transition.dart:52` |
| Scroll | Vertical drag | platform default | `ClampingScrollPhysics` | sibling tabs; `tab_pager.dart` owns the gate |
| Tab arrival (shell) | Tab tap | `kTabArrival` = 340 ms | `Curves.easeOutCubic` | `tab_pager.dart:10,65` — owned by the shell, never by this screen |

## 11. Deviations, each with its reason

1. **No loading skeleton.** Recorded in §5: no async source exists, so the
   skeleton could never be shown. `KhatwaLoadGate`/`KhatwaSkeleton` are
   available and are what a future data source would use.
2. **No entrance animation.** Recorded in §8: the tab siblings do not use one,
   and a kept-alive tab would replay it on every return.
3. **`press` 130 ms, not `KhatwaPressScale`'s 150 ms.** The 150 ms is a local
   hardcode inside `KhatwaPressScale`; the token says 130 ms and the newer
   `_PressableCard`/`KhatwaButton` both use the token. The screen uses the
   token.

No conflict required changing `AppShell`, the tab pager, the bottom navigation,
the global theme transition or the global design tokens. None of those files is
touched.
