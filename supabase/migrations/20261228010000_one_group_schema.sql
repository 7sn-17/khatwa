-- One-group system — schema: personal progress is the user's, not a group's.
--
-- A member belongs to exactly one active group. Pages read, points, streak,
-- completed khatmas and the personal reading pointer survive leaving, joining,
-- migration and a group being deleted. Reading cycles make a new khatmah a
-- genuinely new reading (604 + 5 = 609) while the same cycle never re-credits
-- an already-credited page across a transfer or bidder exception.

-- ===========================================================================
-- 1. Personal progress (the user's own, independent of any group)
-- ===========================================================================
create table if not exists public.user_progress (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  page_pointer integer not null default 0
    check (page_pointer between 0 and 604),
  personal_streak integer not null default 0 check (personal_streak >= 0),
  last_completed_day date,
  cycle_id uuid not null default gen_random_uuid(),
  updated_at timestamp with time zone not null default now()
);

revoke all on table public.user_progress from public, anon, authenticated;

create or replace function public.ensure_user_progress(p_user uuid)
returns public.user_progress
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  row_out public.user_progress;
begin
  if p_user is null then
    raise exception 'user_required' using errcode = '22023';
  end if;
  insert into public.user_progress (user_id)
  values (p_user)
  on conflict (user_id) do nothing;
  select * into row_out from public.user_progress where user_id = p_user;
  return row_out;
end;
$fn$;

revoke all on function public.ensure_user_progress(uuid)
  from public, anon, authenticated;

-- Every existing profile gets a progress row. Users who were in several groups
-- keep their furthest pointer and their longest streak: that is the progress
-- the multi-group model risked losing.
insert into public.user_progress (user_id, page_pointer, personal_streak)
select
  p.id,
  coalesce(max(m.personal_page_pointer), 0),
  coalesce(max(m.personal_streak), 0)
from public.profiles p
left join public.group_members m on m.user_id = p.id
group by p.id
on conflict (user_id) do nothing;

-- Group membership mirrors personal progress into user_progress; deleting a
-- membership never clears it.
create or replace function public.group_members_sync_user_progress()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if tg_op = 'DELETE' then
    return old;
  end if;
  insert into public.user_progress (
    user_id, page_pointer, personal_streak, updated_at
  )
  values (new.user_id, new.personal_page_pointer, new.personal_streak, now())
  on conflict (user_id) do update
    set page_pointer = excluded.page_pointer,
        personal_streak = excluded.personal_streak,
        updated_at = now();
  return new;
end;
$fn$;

drop trigger if exists group_members_sync_user_progress on public.group_members;
create trigger group_members_sync_user_progress
  after insert or update of personal_page_pointer, personal_streak
  on public.group_members
  for each row execute function public.group_members_sync_user_progress();

-- ===========================================================================
-- 2. Preserve personal records when a group is deleted
-- ===========================================================================
alter table public.points_ledger
  drop constraint if exists points_ledger_group_id_fkey;
alter table public.points_ledger
  add constraint points_ledger_group_id_fkey
  foreign key (group_id) references public.groups(id) on delete set null;

alter table public.daily_assignments
  alter column group_id drop not null;
alter table public.daily_assignments
  drop constraint if exists daily_assignments_group_id_fkey;
alter table public.daily_assignments
  add constraint daily_assignments_group_id_fkey
  foreign key (group_id) references public.groups(id) on delete set null;

alter table public.bids
  alter column group_id drop not null;
alter table public.bids
  drop constraint if exists bids_group_id_fkey;
alter table public.bids
  add constraint bids_group_id_fkey
  foreign key (group_id) references public.groups(id) on delete set null;

alter table public.khatmahs
  alter column group_id drop not null;
alter table public.khatmahs
  drop constraint if exists khatmahs_group_id_fkey;
alter table public.khatmahs
  add constraint khatmahs_group_id_fkey
  foreign key (group_id) references public.groups(id) on delete set null;

-- leaderboard_days stays group-scoped (its primary key is group-scoped); the
-- personal totals it feeds live in global_points_days and are untouched.

-- ===========================================================================
-- 3. Reading cycles on page_reads + the one-credit-per-page-per-cycle ledger
-- ===========================================================================
create table if not exists public.page_credits (
  user_id uuid not null references public.profiles(id) on delete cascade,
  cycle_id uuid not null,
  page integer not null check (page between 1 and 604),
  day date not null,
  group_id uuid references public.groups(id) on delete set null,
  credited_at timestamp with time zone not null default now(),
  primary key (user_id, cycle_id, page)
);

revoke all on table public.page_credits from public, anon, authenticated;

alter table public.page_reads
  add column if not exists cycle_id uuid;

update public.page_reads pr
   set cycle_id = up.cycle_id
  from public.user_progress up
 where up.user_id = pr.user_id
   and pr.cycle_id is null;

update public.page_reads pr
   set cycle_id = (public.ensure_user_progress(pr.user_id)).cycle_id
 where pr.cycle_id is null;

alter table public.page_reads
  alter column cycle_id set not null;
alter table public.page_reads
  alter column cycle_id set default '00000000-0000-0000-0000-000000000000'::uuid;

do $pk$
declare
  pk_name text;
begin
  select c.conname into pk_name
  from pg_constraint c
  where c.conrelid = 'public.page_reads'::regclass
    and c.contype = 'p';
  if pk_name is not null then
    execute format('alter table public.page_reads drop constraint %I', pk_name);
  end if;
end;
$pk$;

alter table public.page_reads
  add constraint page_reads_pkey primary key (user_id, day, page, cycle_id);

create index if not exists page_reads_cycle_user_idx
  on public.page_reads (user_id, cycle_id, day);

create or replace function public.page_reads_set_cycle()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  current_cycle uuid;
begin
  if new.cycle_id is null
     or new.cycle_id = '00000000-0000-0000-0000-000000000000'::uuid then
    select up.cycle_id into current_cycle
    from public.ensure_user_progress(new.user_id) up;
    new.cycle_id := current_cycle;
  end if;
  return new;
end;
$fn$;

drop trigger if exists page_reads_set_cycle on public.page_reads;
create trigger page_reads_set_cycle
  before insert on public.page_reads
  for each row execute function public.page_reads_set_cycle();

-- Direct inserts (tests, live reading) also claim the page in the cycle ledger.
create or replace function public.page_reads_claim_credit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.page_credits (
    user_id, cycle_id, page, day, group_id, credited_at
  )
  values (
    new.user_id, new.cycle_id, new.page, new.day, new.group_id,
    coalesce(new.counted_at, now())
  )
  on conflict (user_id, cycle_id, page) do nothing;
  return new;
end;
$fn$;

drop trigger if exists page_reads_claim_credit on public.page_reads;
create trigger page_reads_claim_credit
  after insert on public.page_reads
  for each row execute function public.page_reads_claim_credit();

-- Existing progress in the current cycle is already credited: pages up to the
-- pointer must never earn points a second time after a transfer or migration.
insert into public.page_credits (
  user_id, cycle_id, page, day, group_id, credited_at
)
select
  up.user_id,
  up.cycle_id,
  gs.page,
  coalesce(up.last_completed_day, (now() at time zone 'Asia/Damascus')::date),
  null,
  now()
from public.user_progress up
cross join lateral generate_series(1, up.page_pointer) as gs(page)
on conflict (user_id, cycle_id, page) do nothing;

-- Keep global totals' streak from falling to zero when a membership is removed.
create or replace function public.sync_global_totals_counters(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  current_streak integer;
  invited integer;
begin
  if p_user is null
     or not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select coalesce(up.personal_streak, 0)::int into current_streak
  from public.ensure_user_progress(p_user) up;

  select count(*)::int into invited
  from public.referrals r
  where r.inviter_id = p_user and r.status = 'confirmed';

  insert into public.global_totals (
    user_id, streak, best_streak, invitations, active_days
  )
  values (
    p_user, current_streak, current_streak, invited,
    coalesce((select count(*) from public.global_points_days d
              where d.user_id = p_user
                and (d.points > 0 or d.pages > 0)), 0)::int
  )
  on conflict (user_id) do update
    set streak = excluded.streak,
        best_streak = greatest(
          public.global_totals.best_streak, excluded.best_streak
        ),
        invitations = excluded.invitations,
        active_days = excluded.active_days,
        updated_at = now();
end;
$fn$;

create or replace function public.refresh_global_total_for(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  new_points bigint;
  new_pages bigint;
begin
  if p_user is null
     or not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select t.points, t.pages into new_points, new_pages
  from public.member_points_pages(p_user) t;

  insert into public.global_totals (
    user_id, points, pages, khatmahs, active_days, best_streak, streak,
    updated_at
  )
  select
    p_user,
    coalesce(new_points, 0),
    coalesce(new_pages, 0),
    coalesce((
      select count(*) from public.khatmah_members k
      where k.user_id = p_user
    ), 0)::int,
    coalesce((
      select count(*) from public.global_points_days d
      where d.user_id = p_user and (d.points > 0 or d.pages > 0)
    ), 0)::int,
    greatest(
      coalesce((
        select gt.best_streak from public.global_totals gt
        where gt.user_id = p_user
      ), 0),
      coalesce((
        select up.personal_streak from public.user_progress up
        where up.user_id = p_user
      ), 0)
    ),
    coalesce((
      select up.personal_streak from public.user_progress up
      where up.user_id = p_user
    ), 0),
    now()
  on conflict (user_id) do update
    set points = excluded.points,
        pages = excluded.pages,
        khatmahs = excluded.khatmahs,
        active_days = excluded.active_days,
        streak = excluded.streak,
        best_streak = greatest(
          public.global_totals.best_streak, excluded.best_streak
        ),
        updated_at = excluded.updated_at;
end;
$fn$;
