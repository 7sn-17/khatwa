# Khatwa — خطوة

A daily **group Quran wird** app: a group chooses a daily number of pages, the
app hands out the wird, members mark it done, and personal + group streaks keep
everyone going.

Read the requirements in [`PRD.md`](PRD.md) (product + backend) and the phase
plan in [`tasks.md`](tasks.md). Agent guidance is in [`AGENTS.md`](AGENTS.md).

- Platform: **Android only** for launch.
- Language: **Arabic only** now, English-ready i18n from day one.
- Backend: **Supabase** (single source of truth); **Firebase** for FCM /
  Analytics / Crashlytics only. Free tier only. No Cloudflare, no domain.

## Layout

```
lib/
  core/     cross-cutting: config, constants, theme, router
  data/     DATA layer  — Supabase client, models, repositories
  logic/    LOGIC layer — providers/controllers, services
  ui/       INTERFACE layer — screens & widgets (no backend calls)
  l10n/     .arb sources (generated dart is gitignored)
```

A screen can be replaced without touching `data/` or `logic/`.

## Development

The `android/` platform folder is generated (not committed). On a machine with
the Flutter SDK:

```bash
./tool/bootstrap.sh      # generates android/, resolves deps, makes .env
dart run build_runner build --delete-conflicting-outputs
flutter run
```

See [`docs/SETUP.md`](docs/SETUP.md) for the cloud projects, Google sign-in,
FCM and signing steps, and [`docs/RELEASING.md`](docs/RELEASING.md) for the
automated APK release and in-app update flow.

## Checks (same as CI)

```bash
dart format lib test
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```
