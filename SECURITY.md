# Security Policy

## Reporting

This repository is private. Report vulnerabilities privately to the product
owner (`@7sn-17`) — do not open a public issue, and never paste secrets, tokens
or personal data into an issue or pull request.

## Secrets

This repo is designed to contain **no secrets**:

- Real values live in the gitignored `.env` and `android/key.properties`.
- The release keystore lives **outside** the repo (`~/keys/khatwa/`).
- Never commit the Supabase `service_role` key, Firebase service-account JSON,
  `google-services.json`, keystores, or signing passwords.

The values that *are* safe to expose are client-side identifiers: the Supabase
URL + publishable key and the Firebase SDK config. They ship inside the app and
are protected by Row Level Security and Firebase key restrictions, not secrecy.

## Backend authorization

Supabase RLS is the security boundary. Every table must have RLS enabled with
policies scoped to the authenticated user, so a client can only read/write its
own rows and its own groups (PRD §15.5).