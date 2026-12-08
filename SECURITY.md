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
create/join/leave/delete, wird completion, undo, page changes), not direct table
writes. Since Phase 1.8 the table **grants** match that, not just the policies:
`anon` holds no table privilege, `authenticated` holds only `SELECT` on the
readable tables plus `INSERT`/`UPDATE` of `display_name`/`avatar_url` on
`profiles`, and no client role can `TRUNCATE` a `public` table (TRUNCATE ignores
RLS). The job internals (`job_state`, `notify_state`, `usage_*`,
`feature_flags`, `server_config`, `device_tokens`) grant nothing to a client.
The server decides "today" and recomputes the streaks, so a changed device clock
or a client-supplied count cannot cheat them.