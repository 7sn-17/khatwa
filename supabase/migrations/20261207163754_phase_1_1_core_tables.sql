-- Phase 1.1 — core schema (PRD §14).
-- Advanced tables (bids, points_ledger, freezes, notifications_log, reports)
-- arrive in their own phases.

-- Keep updated_at fresh on the tables that have it.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $fn$
begin
  new.updated_at = now();
  return new;
end;
$fn$;

-- profiles (PRD §14.1) --------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 60),
  avatar_url text,
  total_points_lifetime bigint not null default 0 check (total_points_lifetime >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

-- Auto-create the profile from the Google identity on first sign-in.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.profiles (id, display_name, avatar_url)
  values (
    new.id,
    coalesce(
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      nullif(new.raw_user_meta_data ->> 'name', ''),
      split_part(coalesce(new.email, ''), '@', 1),
      ''
    ),
    coalesce(
      nullif(new.raw_user_meta_data ->> 'avatar_url', ''),
      nullif(new.raw_user_meta_data ->> 'picture', '')
    )
  )
  on conflict (id) do nothing;
  return new;
end;
$fn$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- groups (PRD §14.2) ----------------------------------------------------------
create table public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 60),
  type text not null default 'private' check (type in ('private', 'public')),
  invite_code text not null check (invite_code ~ '^[0-9]{6}$'),
  pages_per_day integer not null check (pages_per_day between 1 and 604),
  -- 0 means "nothing assigned yet"; the first wird starts at page 1.
  current_group_page integer not null default 0 check (current_group_page between 0 and 604),
  admin_id uuid references public.profiles (id) on delete set null,
  status text not null default 'active' check (status in ('active', 'finished', 'deleted')),
  created_at timestamptz not null default now(),
  constraint groups_invite_code_key unique (invite_code)
);

-- group_members (PRD §14.3) ---------------------------------------------------
create table public.group_members (
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null default 'member' check (role in ('admin', 'member')),
  joined_at timestamptz not null default now(),
  -- The last page this user has read (PRD §14.3). Independent of the group's
  -- own pointer, so bidding can advance it without giving days off (§10.2).
  personal_page_pointer integer not null default 0 check (personal_page_pointer between 0 and 604),
  personal_streak integer not null default 0 check (personal_streak >= 0),
  is_banned boolean not null default false,
  primary key (group_id, user_id)
);

create index group_members_user_id_idx on public.group_members (user_id);

-- daily_assignments (PRD §14.4) ----------------------------------------------
create table public.daily_assignments (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  assignment_date date not null,
  start_page integer not null check (start_page between 1 and 604),
  end_page integer not null check (end_page between 1 and 604),
  status text not null default 'pending' check (status in ('pending', 'completed', 'missed', 'frozen')),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  constraint daily_assignments_pages_order check (end_page >= start_page),
  constraint daily_assignments_unique_member_day unique (group_id, user_id, assignment_date)
);

create index daily_assignments_group_date_idx on public.daily_assignments (group_id, assignment_date);
create index daily_assignments_user_date_idx on public.daily_assignments (user_id, assignment_date);

-- completions (PRD §14.5) -----------------------------------------------------
create table public.completions (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null references public.daily_assignments (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  idempotency_key text not null check (char_length(idempotency_key) between 8 and 128),
  completed_at_server timestamptz not null default now(),
  completed_at_client timestamptz,
  created_at timestamptz not null default now(),
  constraint completions_assignment_key unique (assignment_id),
  constraint completions_idempotency_key_key unique (idempotency_key)
);

create index completions_user_id_idx on public.completions (user_id);

-- streaks (PRD §14.8) ---------------------------------------------------------
create table public.streaks (
  user_id uuid not null references public.profiles (id) on delete cascade,
  group_id uuid not null references public.groups (id) on delete cascade,
  personal_streak integer not null default 0 check (personal_streak >= 0),
  group_streak integer not null default 0 check (group_streak >= 0),
  last_personal_completed_date date,
  last_group_success_date date,
  updated_at timestamptz not null default now(),
  primary key (user_id, group_id)
);

create index streaks_group_id_idx on public.streaks (group_id);

-- daily_stats (PRD §14.12) — one aggregate row per day, written by the jobs.
create table public.daily_stats (
  stat_date date primary key,
  total_users integer not null default 0,
  total_groups integer not null default 0,
  total_completions integer not null default 0,
  total_bids integer not null default 0,
  total_streaks_broken integer not null default 0,
  computed_at timestamptz not null default now()
);
