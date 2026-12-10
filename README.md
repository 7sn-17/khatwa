# Khatwa — خطوة

A daily **group Quran wird** app: a group chooses a daily number of pages, the
app hands out the wird, members mark it done, and personal + group streaks keep
everyone going.

Read the requirements in [`PRD.md`](PRD.md) (product + backend), the phase plan in
[`tasks.md`](tasks.md) (finished work is marked `[x]`), and the repo/agent rules
in [`AGENTS.md`](AGENTS.md).

- Platform: **Android only** for launch.
- Language: **Arabic only** now, English-ready i18n from day one.
- Backend: **Supabase** (single source of truth); **Firebase** for FCM /
  Analytics / Crashlytics only. Free tier only. No Cloudflare, no domain.

## Status

Phase 1 is complete (backend and app). This works today on a signed APK:

- **Accounts** (1.1) — Google sign-in, profile, account deletion.
- **Groups** (1.2) — create or join by 6-digit code, invite code, members,
  transfer admin, leave, end.
- **Daily wird** (1.3) — the 06:00 `Asia/Damascus` distribution, today's pages,
  "I finished my wird" (idempotent), undo before midnight, and an offline finish
  that is queued and synced later with its real time.
- **Streaks** (1.4) — personal and group streaks with the new logic, the 00:00
  `Asia/Damascus` job (idempotent and catch-up safe), who finished today, and
  the group-streak freeze day.
- **Notifications, Realtime, offline** (1.5) — the four real notifications
  (06:00 wird, afternoon reminder, 22:00 warning, "a friend finished") over FCM,
  one Realtime channel per group, a local cache of today's wird and member
  status, free-plan usage monitoring (alert at 70%, auto-pause at 90%), and a
  weekly `pg_dump` backup with a restore check.
- **Hardening** (1.6–1.8) — real group/account deletion that leaves no storage
  husks, self-catching-up jobs and safe limits, and a locked client trust
  surface (RPC-only writes; `anon` gets nothing). The backend is verified by the
  committed SQL suites in `supabase/tests/`.
- **Mushaf** (2) — the fully local QCF reader (cover + 604 pages, per-page fonts,
  surah banner, light/dark). Dev builds bundle the first 10 pages so the APK
  stays small; a production build bundles all 604 via `FULL_MUSHAF_BUILD=true`.
- **Updates** — a signed in-app APK updater, plus **OTA patches**
  (`flutter_patcher`): signed Dart/asset hotfixes downloaded in the background,
  applied on the next launch, with automatic rollback and a "what's new" card.
  See [`docs/OTA.md`](docs/OTA.md).
- **Images** — the avatar is uploaded from the gallery straight to ImageKit with
  a short-lived signature minted by the `imagekit-auth` Edge Function (the
  private key stays server-side). Every remote image is cached on disk for a
  year, and avatars use one fixed 240×240 face crop, so nothing waits on the
  network after the first load. See [`docs/SETUP.md`](docs/SETUP.md) §9.

Not connected yet: points / bidding / freeze (4) and public groups (5) — the
1.1.0 design renders them on the approved sample data.

Remaining manual verification (needs a device or the PostgreSQL client tools) is
tracked at the end of Phase 1 in `tasks.md`: the on-device day cycle and
realtime, the four notifications, and one real `pg_dump`/restore.

## Layout

```
lib/
  core/      cross-cutting: bootstrap, config, constants, models, theme, router
  data/      DATA layer  — Supabase client, models, repositories
  logic/     LOGIC layer — providers/controllers, services
  ui/        INTERFACE layer — screens & widgets (no backend calls)
  features/  self-contained features (in-app APK update + OTA patches)
  l10n/      .arb sources (generated Dart is gitignored)
assets/icon/ source artwork for the launcher/notification icons
assets/fonts/qcf/  604 QCF page fonts (fetched, gitignored)
assets/fonts/ibm_plex_sans_arabic/  the UI font, committed
assets/fonts/lucide/               the icon font + its ISC licence, committed
third_party/       vendored Quran data for the fully local mushaf (Apache 2.0)
tool/        bootstrap, brand/mushaf fetch, release patch, backups
```

A screen can be replaced without touching `data/` or `logic/` (see `AGENTS.md`).

### Design system

The approved design lives in `design_reference/` (prototype + handoff). It is
transcribed into `lib/core/theme/design_tokens.dart` — one token set per
brightness, read through `KhatwaTokens.of(context)` — and built into both
`ThemeData`s by `app_theme.dart`. IBM Plex Sans Arabic is bundled (no runtime
font download), and Lucide icons are vendored as one font and addressed by
codepoint in `lib/ui/widgets/design/lu_icons.dart`.

`0.9.0` ships the first screens of the overhaul: **Login** and the
**Profile/Settings** screen, including a new day/night switch, with the OTA
strip, the update dialog and "ما الجديد" restyled to the same system.

## Development

The `android/` platform folder is generated, not committed. On a machine with
the Flutter SDK:

```bash
./tool/bootstrap.sh      # android/, icons, mushaf fonts, .env, pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

The mushaf is 100% local: the text/page ranges are committed in
`third_party/quran_data`, and `tool/fetch_mushaf_assets.sh` fetches the QCF TTF
page fonts from a pinned reference commit (gitignored). Dev builds fetch only
the first 10 pages (~4.6 MB); set `FULL_MUSHAF_BUILD=true` to fetch all 604
(~208 MB) for a production build. Bootstrap and CI run it before `flutter pub
get`; pages past the dev limit show a "not bundled in the dev build" placeholder.

## Checks (same as CI)

```bash
dart format lib test
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

## Docs

- [`docs/SETUP.md`](docs/SETUP.md) — cloud projects, Google sign-in, Firebase/FCM,
  release signing, and on-device startup diagnostics.
- [`docs/RELEASING.md`](docs/RELEASING.md) — the automated signed-APK release and
  the in-app update flow.
- [`docs/OTA.md`](docs/OTA.md) — over-the-air patches: how they coexist with the
  APK updater, the patch runbook, baselines and signing keys.
- [`supabase/README.md`](supabase/README.md) — the database schema and the two
  scheduled jobs.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`SECURITY.md`](SECURITY.md) ·
  [`PRODUCT.md`](PRODUCT.md)
