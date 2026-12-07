# Backend (Supabase)

Project `khatwa` — ref `nauuumdjpdqnqgcdtwkb`, region `eu-central-1`.
Supabase is the only source of truth (PRD §4). Firebase is FCM/Analytics/
Crashlytics only; never Firestore, never Firebase Auth.

## Layout

- `migrations/` — the authoritative schema, applied to the remote project.
  Files are named `<remote-version>_<name>.sql`; keep them in sync with what is
  deployed.
- `functions/delete-account/` — the Edge Function that deletes a user's account
  (transfers admin first). Deployed to Supabase.

## Applying changes

With the Supabase CLI on a machine that has it:

```bash
supabase link --project-ref nauuumdjpdqnqgcdtwkb
supabase db push                     # apply migrations/
supabase functions deploy delete-account
```

Or use the Supabase MCP tools (`apply_migration`, `deploy_edge_function`) from
an agent session — that is how the Phase 1.1 migrations were applied.

## Phase 1.1 schema

Tables (PRD §14): `profiles`, `groups`, `group_members`, `daily_assignments`,
`completions`, `streaks`, `daily_stats`. All have RLS enabled: a user reads only
their own groups and co-members, and writes only their own rows. Group creation,
joining and leaving go through `SECURITY DEFINER` RPCs added in later phases, so
those tables intentionally have no direct `INSERT` policy.

The `profiles` row is created automatically from the Google identity by the
`on_auth_user_created` trigger; the app also upserts it as a safety net.
