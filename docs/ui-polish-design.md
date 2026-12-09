# Design — UI polish pass (motion, blur, back, splash)

**Date:** 2026-12-10 · **Author:** OpenCode (for the product owner) · **Status:** proposed, awaiting approval
**Applies to:** the merged design (v1.2.0+27) · **Delivery:** new APK **v1.2.1+28** (native changes included — B=1)

---

## 1. Intent

The screens from the approved prototype are structurally right, but the app does not
*feel* right: the bottom bar stutters and its circle shows the old icon during a
swap; full-screen blurs make every sheet and dialog hang and flash black; the
status bar overlaps the header on three screens; the back button can be pressed
for ever without exiting; segments and the mushaf grid/list change with no motion;
and the launch moment is a bare spinner. This pass fixes the feel — target
**60 fps throughout** — without changing the design's layout, colours or copy.

## 2. Goals

- Bottom nav: a clean, in-place icon swap and a spring that runs on the compositor.
- The bar and the system gesture strip read as one surface.
- Every screen clears the status bar by the same amount.
- No full-screen blur anywhere → no `saveLayer`, no jank, no black frame.
- Tap anywhere outside a modal closes it.
- Back behaves like a normal Android app (double-press to exit), never loops.
- Real motion on segments, the grid/list toggle, and a touch-point ripple on tiles.
- A branded launch screen that matches the new design.
- The About hero card uses the app icon, centred.
- Update surfaces verified and unified; AGENTS.md's docs rule made exhaustive.

## 3. Non-goals

- No redesign, no layout/colour/copy changes beyond the two called out (About
  hero icon, launch screen).
- No change to the mushaf reader, the real musaf fonts, or the certificate.
- No live-data wiring (that is Stage B) — the demo data stays as it is.
- No change to the bootstrap **error/crash** screens: they stay plain and diagnostic.

## 4. Anti-goals

- Anything that drops frames on a mid-range Android phone.
- A blur that is merely *less* heavy but still forces a `saveLayer`.
- A back handler with hidden state that can trap the user.
- Inventing update copy — "what's new" must stay the release notes text.

---

## 5. Approaches considered

### 5.1 Back handling
| Option | Why not |
|---|---|
| Keep the "tab history" walk-back (status quo) | It is the bug: every tab switch pushes history, so back never reaches the exit. |
| Pure Android exit on the first back press | One accidental tap closes the app. |
| **Double-press to exit, no tab history** *(chosen)* | What most apps do; safe against accidents; simple state. |

### 5.2 The "fog" (blur)
| Option | Why not |
|---|---|
| Keep `BackdropFilter`, lower the sigma | Still a `saveLayer` per frame — the hang stays. |
| Keep the blur, pre-render it to an image | Complex, stale the moment the screen scrolls, still expensive. |
| **Remove the full-screen blur; keep the dim as a plain scrim** *(chosen)* | No `saveLayer`, no jank, no black frame; the design reads the same. Deviates from the HTML's `backdrop-filter: blur(3px)` — the owner asked for the fog to go. |

### 5.3 Nav animation
| Option | Why not |
|---|---|
| Keep `setState` per spring frame | Rebuilds 4 tabs + painter + circle every frame — the stutter. |
| **Painter `repaint:` listenable + `RepaintBoundary` around the circle** *(chosen)* | Only the wave path repaints; the tabs and circle move by transform/opacity. |

### 5.4 Delivery
Chosen: **bundle the native changes** (predictive-back manifest, branded native
launch frame, system bar colours) into a **new version v1.2.1+28**. OTA patches
stay for later Dart-only fixes.

---

## 6. The work (each note → the change)

### 6.1 Bottom navigation — icon swap + smoothness
`lib/ui/widgets/navigation_and_feedback.dart` (`KhatwaBottomNav`).
- Stop rebuilding the whole nav from `_tick`. Hold `(cx, trail, deform, circleIcon, iconDir)`
  in a `ChangeNotifier`; the `CustomPaint` takes it as `repaint:` (repaints only),
  and the circle sits behind a `RepaintBoundary` moved by `AnimatedBuilder`.
  The four tabs read "activeness" from the notifier and rebuild only what changes.
- **Icon swap becomes an in-place fade+scale** (incoming `scale .92 → 1`, `opacity 0 → 1`),
  ~200 ms strong ease-out; the outgoing icon does **not** slide or rotate out.
  Only one icon is ever visible in the circle.
- Keep the wave spring (stiffness 175, damping `2·√175·0.96`) and the existing
  wave/circle deformations.

### 6.2 Bar + gesture strip as one surface
- Paint a plain `barColor` rectangle behind the **whole** `_barHeight + safeBottom`
  widget, so the safe-area strip below the bar is bar-coloured, not the app
  background. The wave path draws on top of it.
- Set the system bars from Dart via `SystemUiOverlayStyle` (transparent status bar
  over the app background; navigation bar = the bar's colour, with light/dark
  icon contrast). Best-effort under Android 15 edge-to-edge.

### 6.3 Status-bar spacing on every screen
Apply the top inset consistently. Screens missing it today: **Today**
(`wird_screen.dart`, `fromLTRB(16,14,…)`), **Groups** (`groups_screen.dart`,
`fromLTRB(16,16,…)`), **Create Group** (`create_group_screen.dart`, `fromLTRB(16,14,…)`).
Audit and confirm the rest (Ranking, Mushaf, Profile, Statistics, About,
Admin Settings, Group, Login, empty state). Method: add `MediaQuery.paddingOf(context).top`
to the existing top padding (keeps the design's 14/16 px rhythm) and keep the
bottom 122 px nav padding.

### 6.4 Remove the full-screen blur
Replace `BackdropFilter` with a plain translucent scrim in: the sheet route
(`_KhatwaBlurredBottomSheetRoute`), `showKhatwaConfirm`, `_SuccessFx`, the toast
card (blur 20 → solid translucent card), `update_dialog.dart`, and the in-screen
FX overlays in `admin_settings`, `create_group`, `group_screen`, `wird_screen`.
This is the fix for both the hangs and the black flash on the confirmation card.

### 6.5 Tap-anywhere dismiss
Ensure every modal closes on an outside tap: sheets (`isDismissible: true`),
`showKhatwaConfirm`, the update dialog, and the "what's new" dialog. The success
FX already dismisses on any tap.

### 6.6 Back — double-press exit, standard everywhere else
`lib/core/router/app_router.dart` (`_AppShellState`).
- Delete `_tabHistory` and its walk-back. Back now: dismisses a toast/FX → pops a
  pushed screen/sheet/dialog (routes) → at the root, arms exit and toasts
  `pressBackAgainToExit`; a second press within 2 s exits.
- Predictive back: add `android:enableOnBackInvokedCallback="true"` to
  `<application>` in `tool/patch_android_release.py` (native).

### 6.7 Motion polish
- **Segments** (ranking period chips, statistics ranges, mushaf filter chips,
  group members/today tabs): one shared segmented control with a **sliding
  indicator** (`AnimatedAlign`/`AnimatedPositioned`) + label colour transition,
  ~200 ms ease-out, instead of instant per-chip fills.
- **Mushaf grid ↔ list**: animate the swap (`AnimatedSwitcher`, fade + slight
  scale) and animate the toggle's selected pill.
- **Touch-point ripple**: audited rows/tiles currently on bare `GestureDetector`
  get a `Material` + `InkWell` (radius-clipped), keeping the existing press scale.
- Keep durations in the emil-design-eng bands (press 100–160 ms, controls 150–250 ms,
  strong custom ease-out).

### 6.8 Toast
Drop the 20 px `BackdropFilter`; the card becomes a solid translucent surface
(same gradient/border/shadow). Entrance/exit timing unchanged.

### 6.9 Success FX
Drop the `BackdropFilter`; plain scrim; the icon colour resolves immediately (no
black frame). Confetti, ring and copy unchanged.

### 6.10 Updates
- Verify the update dialog + version-check paths (code review here; on-device check
  by the owner).
- "What's new" stays sourced from `release_notes/ar.txt` via `update.json` — no
  invented text, same format.
- Unify the post-OTA "what's new" dialog's design with the update dialog (same card
  language), keeping the patch wording.

### 6.11 About screen
`lib/ui/screens/about/about_screen.dart`: in the hero card, replace the
`LucideIcons.footprints` glyph with the **app icon** (`assets/icon/app_icon.png`)
in the 76 px rounded tile (gold border kept); text stays centred.

### 6.12 Launch screen (replaces the plain splash)
- Delete `_BootLoadingScreen`'s bare spinner and the blank native splash look.
- New branded launch screen matching the new design: emerald gradient + `HeroArc`,
  the app icon in a rounded tile, **خطوة**, the tagline, a soft entrance and a
  subtle progress cue; shown while startup runs, then fades into the app.
- Brand the **native** launch frame too (app icon on the brand ground) via
  `tool/generate_brand_assets.mjs`, so tap → app is one continuous moment.
- The bootstrap error/crash screens are untouched.

### 6.13 AGENTS.md docs rule
Strengthen "Docs follow every change (do not skip)": add a UI/design/interaction
bullet (→ the step write-up in `docs/`; design-system notes in `AGENTS.md`/`PRD.md`
when tokens or shared widgets change) and a catch-all: *if a change touches a
documented area, update that document — code and docs must agree before a change
is done.*

---

## 7. Verification

- CI (format, analyze, test) green; new/updated widget tests for the back handler,
  the nav icon swap and the launch screen.
- On-device (owner): every tab; the circle swap; the gesture strip colour; the
  status-bar gap on Today/Groups/Create Group; a sheet + a confirm dialog (no hang,
  no black flash); back twice to exit; the segments and grid/list animation; the
  ripple; the toast; the About hero; the launch screen; the update check.

## 8. Deliverables / docs to update in the same change

- Code (above) · `pubspec.yaml` → `1.2.1+28` · `release_notes/ar.txt`.
- `AGENTS.md` (docs rule + any design-system note touched), `PRD.md` (About hero +
  launch behaviour, if recorded), `tasks.md` (this pass + `[x]`s), `docs/ui-polish-design.md`
  (this file) and a step write-up.
- `supabase/*` untouched (no schema change).

## 9. Left to the builder

- Exact scrim opacities and indicator easing after seeing it on device.
- Whether the launch screen shows an indeterminate bar or an icon pulse.
- Confetti count / timings if the FX feels heavy on a low-end phone.

---

## 10. Decisions taken by the owner

- **A = b:** double-press-to-exit at the root.
- **B = 1:** include the native changes; ship a new version (v1.2.1+28).
- The "fog" goes; the launch screen is redesigned; the About hero uses the app icon.
