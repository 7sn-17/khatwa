# Security Policy

## Reporting

This repository is public. Report vulnerabilities privately to the product
owner (`@7sn-17`) — do not open a public issue, and never paste secrets, tokens
or personal data into an issue or pull request.

## Secrets

This repo is designed to contain **no secrets**:

- Real values live in the gitignored `.env` and `android/key.properties`.
- The release keystore lives **outside** the repo (`~/keys/khatwa/`).
- Release secrets live only in **GitHub Actions secrets** (`ENV_FILE`,
  `GOOGLE_SERVICES_JSON`, `ANDROID_*`) and are written into the runner at build
  time; `google-services.json` is never committed.
- Never commit the Supabase `service_role` key, Firebase service-account JSON,
  `google-services.json`, keystores, or signing passwords.

The values that *are* safe to expose are client-side identifiers: the Supabase
URL + publishable key and the Firebase SDK config. They ship inside the app and
are protected by Row Level Security and Firebase key restrictions, not secrecy.

## Backend authorization

Supabase RLS is the security boundary. Every table must have RLS enabled with
policies scoped to the authenticated user, so a client can only read/write its
own rows and its own groups (PRD §15.5).

Writes that must be trusted go through `SECURITY DEFINER` RPCs (group
create/join/leave, wird completion, undo, page changes), not direct table
writes: `groups`, `group_members`, `daily_assignments`, `completions` and
`group_day_results` have no client `INSERT`/`UPDATE` policy, and the job
internals (`job_state`) grant nothing to `authenticated`. The server decides
"today" and recomputes the streaks, so a changed device clock or a
client-supplied count cannot cheat them.