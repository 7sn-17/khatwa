-- Supabase-equivalent shim for the isolated SQL-suite harness.
--
-- The repo's migrations target a real Supabase project: they reference the
-- `auth` schema, the `anon` / `authenticated` / `service_role` roles, the
-- `pg_cron` jobs (`cron.schedule`) and `pg_net` (`net.http_post`). A bare
-- Postgres does not have any of those, so this file recreates the **minimum**
-- Supabase surface the migrations and the suites need.
--
-- It is loaded into a disposable, local, unix-socket-only Postgres that was
-- built from the repository — never a production project, never with
-- production credentials and never with production data. Two deliberate
-- safety properties:
--
--   * `net.http_post` / `net.http_get` are **no-ops** — they never open a
--     socket, so a notification poke can never reach `send-notifications` (and
--     therefore FCM). "Notification isolation" is structural here, not a flag.
--   * `cron.schedule` only records the job in `cron.job`; nothing is executed.
--
-- Keep this file in step with what the migrations reference. It is schema and
-- role plumbing only — no application logic, no data.

-- 1. Roles (Supabase's own set) ---------------------------------------------

do $do$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then
    create role authenticator noinherit login;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'supabase_admin') then
    create role supabase_admin noinherit login superuser;
  end if;
end
$do$;

grant usage on schema public to anon, authenticated, service_role;

-- 2. The `auth` schema -------------------------------------------------------
--
-- `auth.users` carries the columns the suites insert (instance_id, aud, role,
-- email, raw_*_meta_data, the timestamps…). `auth.uid()` is the JWT `sub`, read
-- from `request.jwt.claims` exactly as Supabase does; the suites set that with
-- `set_config('request.jwt.claims', …)` and then `set local role authenticated`.

create schema if not exists auth;

create table if not exists auth.users (
  instance_id uuid,
  id uuid primary key,
  aud varchar(255),
  role varchar(255),
  email varchar(255),
  encrypted_password varchar(255),
  email_confirmed_at timestamptz,
  invited_at timestamptz,
  confirmation_token varchar(255),
  confirmation_sent_at timestamptz,
  recovery_token varchar(255),
  recovery_sent_at timestamptz,
  email_change_token_new varchar(255),
  email_change varchar(255),
  email_change_sent_at timestamptz,
  last_sign_in_at timestamptz,
  raw_app_meta_data jsonb,
  raw_user_meta_data jsonb,
  is_super_admin boolean,
  created_at timestamptz,
  updated_at timestamptz,
  phone text,
  phone_confirmed_at timestamptz,
  is_anonymous boolean not null default false
);

create or replace function auth.uid()
returns uuid
language sql
stable
as $fn$
  select nullif(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub',
    ''
  )::uuid
$fn$;

create or replace function auth.jwt()
returns jsonb
language sql
stable
as $fn$
  select coalesce(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb,
    '{}'::jsonb
  )
$fn$;

create or replace function auth.role()
returns text
language sql
stable
as $fn$
  select coalesce(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role',
    current_setting('role', true)
  )
$fn$;

create or replace function auth.email()
returns text
language sql
stable
as $fn$
  select nullif(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'email',
    ''
  )
$fn$;

grant usage on schema auth to anon, authenticated, service_role;

-- 3. `pg_cron` — recorded, never executed ------------------------------------

create schema if not exists cron;

create table if not exists cron.job (
  jobid bigint generated always as identity primary key,
  schedule text not null,
  command text not null,
  nodename text not null default 'local',
  nodeport integer not null default 5432,
  database text not null default current_database(),
  username text not null default current_user,
  active boolean not null default true,
  jobname text
);

create or replace function cron.schedule(
  job_name text,
  schedule text,
  command text
)
returns bigint
language plpgsql
as $fn$
declare
  jid bigint;
begin
  insert into cron.job (jobname, schedule, command)
  values (job_name, schedule, command)
  returning jobid into jid;
  return jid;
end
$fn$;

create or replace function cron.schedule(schedule text, command text)
returns bigint
language plpgsql
as $fn$
declare
  jid bigint;
begin
  insert into cron.job (schedule, command)
  values (schedule, command)
  returning jobid into jid;
  return jid;
end
$fn$;

create or replace function cron.unschedule(job_name text)
returns boolean
language plpgsql
as $fn$
begin
  delete from cron.job where jobname = job_name;
  return true;
end
$fn$;

create or replace function cron.unschedule(job_id bigint)
returns boolean
language plpgsql
as $fn$
begin
  delete from cron.job where jobid = job_id;
  return true;
end
$fn$;

-- 4. `pg_net` — a structural no-op (no socket is ever opened) -----------------

create schema if not exists net;

create or replace function net.http_post(
  url text,
  headers jsonb default '{}'::jsonb,
  body jsonb default '{}'::jsonb,
  timeout_milliseconds integer default 5000
)
returns bigint
language sql
as $fn$ select 0::bigint $fn$;

create or replace function net.http_get(
  url text,
  headers jsonb default '{}'::jsonb,
  timeout_milliseconds integer default 5000
)
returns bigint
language sql
as $fn$ select 0::bigint $fn$;

-- 5. Extensions the migrations assume Supabase has pre-installed ---------------
--
-- `gen_random_uuid()` is core in PostgreSQL 13+; nothing else is referenced.

-- 6. Supabase's `supabase_migrations` schema (the CLI owns it in real life) ----

create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (
  version text primary key,
  statements text[],
  name text,
  created_by text,
  idempotency_key text,
  rollback text[]
);
