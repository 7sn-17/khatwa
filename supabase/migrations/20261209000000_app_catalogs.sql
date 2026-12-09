-- Mirrored update catalogs: the last step of the in-app update fallback.
--
-- The app reads `update.json` (the newest full release) and `patch.json` (the
-- published OTA hotfixes) from GitHub Releases first, then jsDelivr, then
-- `raw.githubusercontent.com`, and only asks this table when github.com itself
-- is unreachable — the one source that does not depend on GitHub at all.
--
-- **Only these two tiny JSON documents live here.** The APK (~26 MB) and the
-- `.fptc` patch files (~3.5 MB) are never mirrored into Supabase: the free-tier
-- egress budget is 5 GB/month and a handful of installs would exhaust it. The
-- binaries stay on GitHub Releases; this table holds a few kilobytes of
-- metadata that only tells a client *where* to download them.
--
-- Rows are written by CI with the service role (see `.github/workflows/ci.yml`
-- and `patch.yml`). Clients can only read.

create table if not exists public.app_catalogs (
  kind text primary key check (kind in ('update', 'patch')),
  payload jsonb not null,
  updated_at timestamptz not null default now()
);

alter table public.app_catalogs enable row level security;

-- Public by design: it is the same release metadata the app already shows.
-- There is deliberately no insert/update policy, so only the service role
-- (which bypasses RLS) can write.
drop policy if exists app_catalogs_public_read on public.app_catalogs;
create policy app_catalogs_public_read
  on public.app_catalogs
  for select
  to anon, authenticated
  using (true);

grant select on public.app_catalogs to anon, authenticated;
