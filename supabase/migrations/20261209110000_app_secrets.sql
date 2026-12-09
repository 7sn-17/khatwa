-- App secrets that only the server may read (ImageKit signing, etc.).
--
-- The table is intentionally unreachable from the app: RLS is on with **no
-- policies**, and every privilege is revoked from `anon` and `authenticated`.
-- Only the service role (used inside Edge Functions) can read it. The real
-- values are inserted out-of-band with the service role and are never stored
-- in this repository (which is public).
--
-- Edge Function `imagekit-auth` reads `imagekit_private_key`,
-- `imagekit_public_key` and `imagekit_url_endpoint` from here to mint a
-- short-lived upload signature; the private key never leaves the server.

create table if not exists public.app_secrets (
  secret_name text primary key,
  secret_value text not null,
  updated_at timestamptz not null default now()
);

alter table public.app_secrets enable row level security;

revoke all on table public.app_secrets from anon, authenticated;
grant all on table public.app_secrets to service_role;

comment on table public.app_secrets is
  'Server-only secrets (service role only). Never exposed to the client.';