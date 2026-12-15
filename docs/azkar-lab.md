# Azkar Lab — an isolated feature foundation

> **Status: foundation only, and disconnected from the app.** Nothing here is
> wired into Khatwa, reachable from a Khatwa screen, or part of any release. It
> is a self-contained place to experiment with a future Azkar (أذكار) feature —
> its content, its structure and its tests — **without touching the shipped
> product**. Integration is a separate, owner-approved task (`docs/azkar-lab.md`
> → *Future integration*).

## Why it exists

An Azkar feature will eventually need a lot of iteration: content that must be
verified, corrected, replaced and validated; a UI that will be designed by the
owner; and structure that has to survive all of it. Doing that inside the live
app would put every experiment next to the wird, the points economy and the
streaks.

The Azkar Lab exists so that work can happen **in the repository but outside the
application's runtime**:

- it has its own entry point and can be launched without the Khatwa app;
- it uses only local, clearly-marked demo data — no Supabase, no Firebase, no
  credentials;
- it cannot register routes, change providers, or alter any existing behaviour;
- it can be tested on its own, and the production app's tests are untouched.

## Architecture decision — and why not a separate package

A standalone Flutter package with its own `example/` app is the most common shape
for this kind of work, and it was considered first. It was **not** chosen, because
of what this repository actually is:

- Khatwa is a **single-package application** (`pubspec.yaml` at the root, no
  `packages/`, no melos). A second package would be a new build/CI/lockfile
  surface in a repo that deliberately pins its lockfile and its OTA-patchable
  dependencies.
- CI (`.github/workflows/ci.yml`) resolves, analyzes and tests **one package**.
  A separate package would not be covered by that gate at all until a new CI job
  was added — a change to the release pipeline that needs owner approval.
- The checkout has **no Flutter SDK**, so a new package could not be resolved or
  verified here; the only real verifier is CI, and CI must be able to see the
  code.

So the lab is an **in-repo, isolated module** with the same internal shape a
feature package would have — `domain → data → application → presentation`, a
public barrel, and a demo entry point — which is exactly the "equivalent modular
structure" the product supports today. Extracting it into a package later is a
mechanical move: the barrel (`azkar_lab.dart`) is its public API, and it imports
no production code (a test enforces that).

## Directory structure

```
lib/features/azkar_lab/
  azkar_lab.dart                     # the module's public barrel (its API)
  domain/                            # pure Dart: models and rules
    azkar_category.dart              # the buckets an entry belongs to
    zikr.dart                        # one remembrance entry (content-free shape)
    zikr_schedule.dart               # optional reminder seam (modelled only)
    azkar_validation.dart            # content rules + the release gate
  data/
    azkar_repository.dart            # the interface the module depends on
    demo_azkar_data.dart             # placeholder records (never real content)
    demo_azkar_repository.dart       # in-memory repository over the demo data
  application/
    azkar_lab_providers.dart         # Riverpod wiring (local only)
  presentation/
    azkar_lab_home_screen.dart       # a demo screen, not the product design
  demo/
    main.dart                        # the independent entry point
    azkar_lab_demo_app.dart          # the demo's own MaterialApp shell

test/features/azkar_lab/
  azkar_validation_test.dart         # the content rules
  demo_azkar_repository_test.dart    # the demo source and its guard
  azkar_lab_providers_test.dart      # the module initializes on its own
  azkar_lab_demo_app_test.dart       # the demo app paints, standalone
  azkar_lab_isolation_test.dart      # the isolation guard (see below)
```

### What belongs in each layer

| Layer | Holds | Must not |
|---|---|---|
| `domain/` | Models, value objects, and the content rules. Pure Dart. | Import Flutter, a repository, or any provider. |
| `data/` | The repository interface and its local implementation; the demo data. | Import the UI or the application layer. |
| `application/` | Riverpod providers and controllers. | Import `presentation/` or any production provider. |
| `presentation/` | The demo widgets. | Import `data/` directly (go through `application/`). |
| `demo/` | The entry point and its app shell. | Be imported by anything in the production app. |

The lab mirrors the app's own rules: strictly downward dependencies, absolute
`package:khatwa/...` imports, and no design tokens (its UI is throwaway — see
*UI* below).

## Running the independent demo

The lab needs **no** `.env`, no Supabase project and no Firebase config. On a
machine with a Flutter SDK and a connected device or emulator:

```bash
flutter pub get
flutter run -t lib/features/azkar_lab/demo/main.dart
```

That builds only the lab's own widget tree (`ProviderScope` →
`AzkarLabDemoApp` → `AzkarLabHomeScreen`); `lib/main.dart` and the Khatwa app are
never started.

## Running the tests

```bash
# The module's own tests
flutter test test/features/azkar_lab

# Or everything, exactly as CI does
flutter test
```

From this checkout (no Flutter SDK) you can still run the repository's local
check — formatting, parsing and the 80-column rule:

```bash
./tool/preflight.sh
```

## Preview APK (owner testing)

The owner can install the lab on an Android phone without a local Flutter SDK.
A dedicated workflow builds a debug APK of the demo entry point and uploads it
as an artifact. It runs on demand (`workflow_dispatch`) or when the dedicated
preview branch itself is pushed:

- workflow: `.github/workflows/azkar-lab-preview.yml` (*Azkar Lab Preview APK*);
- branch restriction: it runs only on `ci/azkar-lab-preview-apk` (a
  `workflow_dispatch` to any other ref skips the job), so it can never fire on
  `main`, a pull request or a release;
- target: `lib/features/azkar_lab/demo/main.dart`, built with
  `flutter build apk --debug`.

It is a **separate app**, not Khatwa:

- application id `com.hasan.khatwa.azkarlab` (production stays
  `com.hasan.khatwa`), so it installs beside Khatwa and never replaces,
  updates or signs in to it;
- launcher label **Azkar Lab Preview**;
- built with Gradle's debug key — there is **no production signing**, no
  release keystore, and no publishing step;
- it initialises no Supabase, Firebase, authentication or `.env` value: the
  demo only reads the in-memory placeholder records.

The workflow proves the isolation on every run by executing the module's
isolation test before building, and it verifies the produced APK's application id
and label with `aapt` before uploading. `tool/patch_android_preview.py` is the
only Android change; it edits the **throwaway** `android/` folder generated for
that one build (the production build generates and patches its own copy), and it
never touches signing, Firebase, the OAuth deep link or the release keystore.

To download: **Actions → Azkar Lab Preview APK → Run workflow** (branch
`ci/azkar-lab-preview-apk`), then open the finished run and download the
`azkar-lab-preview-apk` artifact, or:

```sh
gh run download <run-id> -n azkar-lab-preview-apk
```

Limitations: this is a debug build; it is built on CI, and no real-device or
emulator launch is claimed unless the run's report says one happened.

## Content safety — the part that matters most

**No religious content lives in this repository.** The lab ships only
*placeholder* records, each one explicitly marked and written to say so. The
purpose is to prove the architecture; the content is a separate, reviewable
artefact.

Two rules keep content and scaffolding from ever being confused:

1. **Every record states whether it is real.** `Zikr.isPlaceholder` is a
   *required* field. There is no default, so nobody can add a record without
   deciding.
2. **A placeholder can never ship.** `AzkarContentValidator.validateForRelease`
   refuses any collection that contains one. The lab's own demo data passes the
   structural check (`validateAll`) and deliberately **fails** the release gate —
   a test asserts exactly that.

### Where future content should live

Verified content will be **data, not code**: it will be authored in a reviewed
source (a reviewed JSON/SQL asset or a server table — to be decided by the owner
and the content reviewer), behind the same `AzkarRepository` interface. The lab
depends on that interface and never on a concrete source, so swapping the demo
repository for real content (or a backend) is one change in one place:
`azkarRepositoryProvider`.

Do **not** paste real azkar into `demo_azkar_data.dart`, and never invent Quranic
verses, hadith wording, attributions or sources.

### How to add, correct, replace or remove a record safely

- Edit the content source (the demo file while the architecture is being built).
- Keep every `id` unique and lowercase kebab-case; ids are the stable keys.
- Fill `text`, `repeatCount` (≥ 1) and `source` (attribution is required).
- Add a test (or extend one) that pins the change.
- Run `flutter test test/features/azkar_lab` and `./tool/preflight.sh`.
- If the change is content the product will rely on, it needs the owner's content
  verification before integration — see below.

### The content rules, in one place

`lib/features/azkar_lab/domain/azkar_validation.dart` owns them and nothing else
does: an entry must have a non-empty lowercase-kebab id, non-empty text, a
repeat count of at least one, a non-empty source, and a non-negative order; ids
must be unique; and a release may contain no placeholder. Keeping the rules here
means a screen can be rewritten freely without the rules moving, and a rule can
change without a screen being touched — content correctness stays separate from
UI correctness.

## Dependencies — permitted, and forbidden

**Permitted:** only what `pubspec.yaml` already declares. The lab uses `flutter`,
`material_ui`, `cupertino_ui`, `flutter_localizations`, `flutter_riverpod` and
`riverpod_annotation` — all already in the app. It adds **no dependency** and
changes no lockfile, so it needs no dependency-governance approval.

**Forbidden inside `lib/features/azkar_lab/`:** any production Khatwa import
(`package:khatwa/...` outside the lab itself), `supabase_flutter`, any
`firebase_*`, `google_sign_in`, and `flutter_dotenv`. The isolation test refuses
them.

## What must remain disconnected

The lab must never touch, read or register:

- Supabase (schema, migrations, RPCs, RLS, Realtime, Edge Functions) or its keys;
- Firebase (FCM, Analytics, Crashlytics) or its configuration;
- authentication, accounts, points, streaks, referrals, or any existing feature;
- the router, the app shell, or any production route or provider;
- the production `.env`, ImageKit, or any credential;
- device reminders, notifications, or their permissions.

It uses local, in-memory demo data only. No network call is made anywhere in the
module.

## Isolation is enforced, not promised

`test/features/azkar_lab/azkar_lab_isolation_test.dart` reads the module's own
source and fails the build if:

- any file under `lib/features/azkar_lab/` imports production Khatwa code, a
  cloud SDK, or uses a relative import; **or**
- **any file elsewhere under `lib/` imports the lab** (i.e. the lab tries to
  register itself anywhere).

That is what keeps the lab disconnected mechanically, rather than by convention.

## Future integration — not authorized yet

Integration is a separate task and requires **explicit owner approval**. Before
it may proceed, all of the following must hold:

1. **Content verification** — the azkar text, counts and sources reviewed and
   approved; no placeholder remains; `validateForRelease` passes.
2. **UI/UX approval** — the owner supplies or approves the design; the demo
   screen is replaced by an implementation of that design, using the app's design
   tokens.
3. **Architecture and dependency review** — the layer boundaries, the repository
   seam and any new dependency approved.
4. **Compatibility testing** — on a real device, against the real backend.
5. **Regression testing of Khatwa** — the existing tests and behaviour proven
   unchanged.
6. **Explicit owner approval** — recorded before any merge.

Only then are the app's screens, router and backend allowed to depend on the lab.

## UI

`presentation/azkar_lab_home_screen.dart` is a **scaffold, not a design**. It uses
a plain Material theme and none of the app's design tokens on purpose: the
product's design is the owner's, and a new screen's design is approved *before*
implementation. The lab's UI exists only so the boundaries can be exercised by
hand; none of it is intended to ship as-is.

## Known limitations

- **It lives in `lib/`.** The Dart is therefore part of the app's source tree and
  is compiled into an APK — but it is unreachable (no production file imports it)
  and is removed by tree-shaking, so the shipped binary is effectively unchanged.
  A future task may move it out or delete it once integrated or abandoned.
- **The stage cannot be run from this checkout.** There is no Flutter SDK here, so
  the demo and the tests run on CI or a developer machine with Flutter; locally
  only `./tool/preflight.sh` runs.
- **The demo data is scaffolding.** It must be deleted, never published.
