# Contributing

Khatwa is a free, non-commercial app. Read `PRD.md` (requirements) and
`tasks.md` (sequence) before changing behavior, and `AGENTS.md` for agent rules.

## Workflow

1. Branch from `dev` (`main` is the stable branch; PRs target `dev`).
2. Keep the layering: **ui → logic → data**. UI never imports `data/` or
   `supabase_flutter`.
3. No secrets: never commit `.env`, `google-services.json`, service-account
   JSONs, or keystores. See the confidentiality section in `AGENTS.md`.
4. Stay in phase: advanced features (bidding, points, freeze, public groups,
   reporting, ImageKit, certificate) are later phases.

## Before pushing

```bash
dart format lib test
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

CI runs the same checks on `main` and `dev`.