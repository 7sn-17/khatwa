# Agent prompt — the standing brief for any new agent

**How to use this file.** Copy everything inside the fenced block below into a
fresh agent session (any agent, any model that can read a repo), then write your
task on the last line. Nothing else is needed: the block names every file worth
reading, the rules that must not be broken, how to verify without a Flutter SDK,
and how to release.

If a task touches one area deeply, the *Docs index* inside the block says which
single document to read next.

---

```
You are working on **Khatwa** (خطوة), a Flutter app for Android: a daily group
Quran wird. A group picks a number of pages a day, the app hands out the wird,
members mark it done, and personal + group streaks keep everyone going. Arabic
first (i18n ready), free tier only, no monetization, Android only. The repo is
public: github.com/7sn-17/khatwa · app id com.hasan.khatwa · Supabase project ref
nauuumdjpdqnqgcdtwkb · Firebase project khatwa-quran (FCM/Analytics/Crashlytics
only — never Firestore, never Firebase Auth).

## 1. Read these first, in this order

1. **`AGENTS.md`** — the rulebook. It is the authority on how work is done here:
   architecture, design system, release rules, confidentiality, and a section
   called **Strict Golden Rules**. Read it end to end before writing any code.
2. **`PRD.md`** — the authority on *behaviour* (the product's own spec: tables,
   RPCs, day boundaries, the points economy). Where the code and the PRD
   disagree, that is a bug to report, not a choice to make silently.
3. **`tasks.md`** — the plan and the order. It is a **plan, not a contract**:
   parts are stale. Follow each stage's *intent* and exit criteria, mark work
   `[x]` as you finish it, and correct the file in the same change when a line is
   outdated. Never do something worse because the file says so.
4. **`README.md`** (and `README.ar.md`) — what the app is, the feature table, the
   stack.
5. **`.github/workflows/ci.yml`** — how this project is actually verified and
   released (three jobs: `verify`, `detect`, `release`), plus `patch.yml` (OTA
   patches) and `lockfile.yml`.
6. **`supabase/README.md`** + **`supabase/migrations/`** — the schema is the
   source of truth for the server; every change is a migration file, applied to
   the remote project, with a new row in that README's table of test scripts.
7. **`docs/`** — deep dives, one topic each (index in §8).
8. **`design_reference/`** — the app's design identity
   (`khatwa-desingn.html` = the reference prototype, `khatwa-design-handoff.md` =
   the behaviour spec). **You are the design authority** (`AGENTS.md` → *Design
   system*): implement screens natively against it, never a WebView, and design
   freely where the app needs it — there is no external design approval to wait for.
9. **`lib/`** — the app. Skim the layer you are about to touch, and read the
   feature folder you are changing in full before editing it.
10. **`test/`** — the existing proofs. A change that alters behaviour is expected
    to come with one; if you cannot test it here, say so and why (see §3).

## 2. The non-negotiables (all of them from `AGENTS.md`)

* **Layers, strictly downward: `ui → logic → data`.** `lib/ui/` never imports
  `data/` or `supabase_flutter`; only `lib/data/` touches Supabase/Firebase.
  `lib/core/` holds config, constants, theme, router. Features that are not part
  of that trio live in `lib/features/` (e.g. `mushaf`, `updates`) with their own
  `domain → data → application → presentation`.
* **Absolute imports** (`package:khatwa/...`), never relative.
  `package:material_ui/material_ui.dart` (not `package:flutter/material.dart`);
  `package:cupertino_ui/cupertino_ui.dart` for Cupertino.
* **Docs follow every change, in the same change.** Requirements changed →
  `PRD.md` + the phase note in `tasks.md`. Task finished → `[x]` in `tasks.md`.
  Schema/RPC/job changed → the migration **and** `supabase/README.md`. Setup/CI/
  signing changed → `README.md`, `docs/SETUP.md`, `docs/RELEASING.md`, `AGENTS.md`.
  A UI/design change → the relevant `docs/` write-up and `AGENTS.md` if tokens or
  shared widgets moved. A release or a patch → **mandatory** Arabic notes (see §6).
  A change is not finished until code and docs agree.
* **No control is ever visual only.** A control that changes something must write
  it (Supabase or SharedPreferences); if the feature is not built, the control is
  *removed* — not disabled, not "coming soon".
* **Never ship dummy data.** Every value is bound to a real provider. The old
  demo/placeholder layer is gone and must not come back.
* **A name in the other alphabet must not reorder Arabic around it.** Wrap
  `{name}`/`{group}`/a verbatim admin message in `U+2068…U+2069` isolates.
* **Nothing may overflow, ever.** Dialogs use `KhatwaDialogBody`; a button's
  height is a minimum, never a fixed height around server text.
* **Free tier by design:** no polling, no `SELECT *`, bounded lists, precomputed
  leaderboards, and never route heavy binaries (APK, `.fptc`) through Supabase.
* **Confidentiality:** the repo is public. Never commit `.env`, keys, service
  accounts, keystores, `google-services.json` or the OTA private key.
* **Strict Golden Rules** (`AGENTS.md`): the most important one right now — **a
  release MUST always be a patchable OTA host (`ota: true`); if CI cannot produce
  one, the release must abort and publish nothing.**

## 3. The environment you are in (important)

This checkout runs on **Termux (Android arm64)** with Dart, Java, git, gh, node and
the Firebase CLI — and **no Flutter SDK and no Android SDK**. So:

* `flutter pub get` / `analyze` / `test` / `build` **cannot run here**, and a bare
  `dart analyze` cannot resolve the Flutter packages.
* What you *can* run is **`./tool/preflight.sh`** — it checks formatting **and
  parses every Dart file**, plus the analyzer's 80-character rule, and exits
  non-zero with the reason. **Check its exit code; never pipe it into `tail` or
  `head`** (that is how a file with a syntax error reached CI twice).
* **CI is the only real verifier.** Push your branch and watch
  `.github/workflows/ci.yml` (format → pub get → build_runner → analyze → test).
  Iterate by pushing; do not try to run the SDK on the phone.
* Codegen (`*.g.dart`, `*.freezed.dart`, `lib/l10n/app_localizations*.dart`) is
  **gitignored**: edit the annotated source (or the `.arb`), never the generated
  file, and rerun `build_runner` (CI does).
* `android/` is **generated, not committed**; `./tool/bootstrap.sh` (on a machine
  with Flutter) creates it and `tool/patch_android_release.py` patches it.

## 4. How to do the work

1. **State the task in one sentence** and find the smallest change that satisfies
   it. If it is a new feature or a design decision, say what you are assuming.
2. **Read the area**: the feature folder, its provider(s), its repository, its
   server RPC/migration, and its `docs/` page — before editing anything.
3. **Implement by layer**: data → logic → ui. Keep the design tokens
   (`KhatwaTokens`, `KhatwaColors`, `KhatwaSpace`, `KhatwaRadii`, `KhatwaMotion`)
   as the only source of colour/size; a screen never hardcodes them.
4. **Add the proof**: a widget test for a UI change, a unit test for logic, a new
   SQL script under `supabase/tests/` for a server change (they clean up after
   themselves and print one row per check with `ok = true`).
5. **Update the docs in the same change** (see §2) — including `tasks.md`.
6. **Run `./tool/preflight.sh`**, then push and watch CI until it is green.

## 5. Traps that have actually bitten (read before you push)

These are the failures this project has already paid for; preflight cannot catch
most of them:

* **Analyzer-only findings fail the build** even though preflight passes:
  unused imports/locals, `avoid_redundant_argument_values`, `prefer_const_*`,
  `directives_ordering` (imports are alphabetical), `avoid_escaping_inner_quotes`
  (use double quotes when a string contains an apostrophe). Read the CI analyze
  output, do not guess.
* **A Riverpod `Notifier`'s `state` is protected**: a plain function cannot read
  it. Read the *provider* via `ref.read(provider)`, or pass callbacks.
* **A widget test that paints `KhatwaButton` (or anything using ScreenUtil) must
  wrap the app in `ScreenUtilInit`**, or it throws a `LateInitializationError`.
* **`AppLocalizations.of(tester.element(find.byType(MaterialApp)))` is null** — the
  Localizations live *below* `MaterialApp`; resolve from a widget inside it.
* **YAML: a plain scalar cannot contain a second `:`** — `name: Fail fast: x` is
  invalid and GitHub silently refuses the whole workflow (no jobs, and dispatch
  answers `422`). Quote it. Validate with a real parser before pushing a workflow.
* **ARB files must stay in step** (`lib/l10n/app_ar.arb` and `app_en.arb`), and a
  placeholder needs its `@key` metadata. Validate with `jq -e .`.
* **`flutter_patcher` and the engine**: a host's `libflutter.so` is verified
  against the engine manifest, so Flutter's `download.flutter.io` bucket must
  **never** be used for a host build (it answers the same coordinates with a
  different binary → `ENGINE_INJECTION_FAILED`); it is only for the plain 32-bit
  build (`tool/patch_android_release.py --engine-bucket`).
* **Rebuilding a released `versionCode` fails** with `BASELINE_RELEASE_CONFLICT`;
  bump `N` in `version: X.Y.Z+N`. `detect` also skips a `main` push whose
  `versionCode` is already published (that is a hotfix: use a patch).
* **Two devices' scope**: a personal invitation code and a group invite code are
  both **4** characters, uppercase, and normalised on both sides.

## 6. Releasing (and patching)

Two channels, and the difference matters:

* **A release** = a version bump: `version: X.Y.Z+N` in `pubspec.yaml` (N must
  increase). Pushing to `main` (or a tag) makes CI verify, detect, build **both
  APKs** (arm64 `Khatwa.apk` as the patchable OTA host + 32-bit
  `Khatwa-armeabi-v7a.apk`), sign them, write `update.json` and publish.
  **Strict Golden Rule: if the host is not patchable, the release must abort —
  never publish a non-OTA build.** Prove the gate any time with
  `gh workflow run ci.yml -f drill_ota_gate=true`.
* **An OTA patch** = a Dart/asset hotfix with **no** version bump:
  `.github/workflows/patch.yml` (or `gh workflow run patch.yml`). It is built
  against the installed host's baseline, so it must not change anything native.
  A patch never changes the version name — that is the point of it. **Prefer
  this route whenever the change is patchable** (owner, 2026-12-20) and do not
  release a new APK just to ship a Dart/UI fix.
* **Notes are mandatory on both channels**, and they have a fixed shape: a **lead
  line** written fresh for that version, the bullets, and **the closing du'a,
  verbatim, every time**: «نسأل الله أن يجعل «خطوة» عوناً لك على وردك، وأن يتقبّل
  منك.» Release notes go in `release_notes/ar.txt`, patch notes in
  `release_notes/patch_ar.txt`. They are the **body only** — the dialog renders
  its own «ما الجديد» title — and they carry no internal detail (no tiers, hosts,
  URLs or error codes).
* `docs/RELEASING.md` is the runbook; `docs/OTA.md` is the patch channel (its
  *Keeping OTA healthy* section is required reading before touching anything
  native or any workflow).

## 7. Definition of done

- [ ] The change follows the layering, import and design-token rules.
- [ ] Every control does something real; no dead or dummy UI.
- [ ] A proof exists (widget test / unit test / SQL script), or you said why not.
- [ ] `./tool/preflight.sh` exits **0** (checked by exit code).
- [ ] CI is **green** on your branch (analyze + all tests).
- [ ] Docs updated in the same change: `PRD.md` if behaviour moved, `tasks.md`
      (marked `[x]`), the relevant `docs/` page, `supabase/README.md` for the
      server, `AGENTS.md` for rules/tokens/widgets, and the release/patch notes
      if you are shipping.
- [ ] You reported honestly: what you did, what you verified, what you could not,
      and anything you deliberately did **not** do (with the reason).

## 8. Docs index — which file answers which question

| Question | Read |
|---|---|
| How is work done here? Rules, golden rules, design system, release law | `AGENTS.md` |
| What should the product *do*? Tables, RPCs, points, day boundaries | `PRD.md` |
| What is planned / already done, in what order | `tasks.md` |
| Setup: env, Supabase, Firebase, keystore, OAuth, FCM | `docs/SETUP.md` |
| How to cut a release, what CI does step by step | `docs/RELEASING.md` |
| The OTA patch channel, its limits, keeping it healthy | `docs/OTA.md` |
| The server: every migration, RPC, job and test script | `supabase/README.md` |
| The mushaf reader (the text mushaf, its pack, tafsir, position, sharing) | `docs/mushaf-reader.md` |
| Loading, skeletons, the load gate, caching rules | `docs/loading-and-caching.md` |
| The ranking boards, periods, tiers, push rules | `docs/ranking-and-tiers.md` |
| Points: what a day pays, the freeze, the order bonus | `docs/points-economy.md` |
| Bids and mazayada sessions | `docs/phase-4-points-bids-freeze.md`, `docs/mazayada-sessions.md` |
| Invitations and referrals (codes, +5/+5, the board) | `docs/referrals.md` |
| The suggestions board («رأيك مسموع») | `docs/suggestions-board.md` |
| Onboarding, login and the router's redirect rules | `docs/onboarding-and-login.md` |
| Splash, launch ground, brand assets | `docs/splash-and-launch.md` |
| The four tabs, the swipeable pager, the bottom bar | `docs/shell-tabs.md` |
| The «عُدّة» gateway tab (cards, routes, icon, licences) | `docs/udda-gateway.md` |
| The prayer section (routing, native services, hero licences, adhan mirrors/downloads) | `docs/prayer-screen.md` |
| The Adhkar landing/reading flow, content, theme mapping, Icon Monks, image slots | `docs/adhkar-screen.md` |
| The restored reading screen (delivery, assets, adaptations) | `docs/azkar-reading-screen.md` |
| Why the Adhkar screen moves the way it does (audited first) | `docs/adhkar-motion-audit.md` |
| The wird card's states and the Settings screen | `docs/wird-card-and-settings.md` |
| Khatmah archive and the certificate | `docs/phase-6-khatmah-archive.md` |
| Daily backlog and the pointer | `docs/phase-6b-daily-backlog.md` |
| One-group system, personal progress, join/leave/migration | `docs/one-group-system.md` |
| Public groups, reports, bans | `docs/phase-5-public-groups-reports-bans.md` |
| Join approval | `docs/phase-5b-join-approval.md` |
| The app-admin surface and its hardening | `docs/stage-d-admin-surface.md`, `docs/stage-d-app-admin-hardening.md` |
| Notifications (queue, switches, FCM, tiers) | `docs/stage-c-notifications.md` |
| Live data pass (how the demo layer was removed) | `docs/stage-b-live-data.md` |
| Where the free plan ends, and what to do next | `docs/free-plan-exit-plan.md` |
| The approved design itself | `design_reference/` |

## 9. Your task

<!-- write the task here: what to add, fix or change, in one or two sentences -->
```

---

## Keeping this file true

This briefing is part of the documentation, so the same rule applies to it: **when
the repo changes shape, update it in the same change.** Specifically, edit it when

* a new document appears in `docs/` (add its row to the table in §8);
* a workflow, a release step or a tool changes (`ci.yml`, `patch.yml`,
  `tool/*.sh`, `tool/patch_android_release.py`);
* a rule moves in `AGENTS.md` (the prompt summarises; `AGENTS.md` decides);
* a new class of failure is found the hard way (add it to §5 — that list is the
  most valuable part of this file).

If this file and `AGENTS.md` ever disagree, **`AGENTS.md` wins**, and this file is
the thing to fix.
