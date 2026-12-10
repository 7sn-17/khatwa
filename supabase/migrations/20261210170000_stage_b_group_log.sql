-- Stage B — the group log, for real (PRD §6.6).
--
-- The Group Log sheet was reading a demo store: the events it showed were made
-- up on the phone. There was no table behind it. This adds one, and records the
-- events **in triggers** rather than by hand, so no write path can forget one —
-- and so the log keeps working as the RPCs change.
--
-- Cost: one small insert per real change (a join, a settings flip, a bid). A
-- day's wird and the streak counters are *not* logged — they are not events a
-- member reads, and logging them would be the expensive mistake.
--
-- Reads go through `group_log`, which checks membership and pages by time.

-- ===========================================================================
-- 1. The table
-- ===========================================================================
create table if not exists public.group_events (
  id bigint generated always as identity primary key,
  group_id uuid not null references public.groups (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  kind text not null check (kind in (
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'member_unbanned', 'admin_transfer', 'group_renamed', 'pages_changed',
    'privacy_changed', 'code_regenerated', 'group_settings', 'group_ended',
    'freeze_used', 'streak_broken', 'bid_placed', 'bid_cancelled',
    'join_requested', 'join_approved', 'join_rejected'
  )),
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists group_events_group_idx
  on public.group_events (group_id, created_at desc, id desc);

alter table public.group_events enable row level security;
revoke all on public.group_events from anon, authenticated;

comment on table public.group_events is
  'The group log (PRD §6.6), written by triggers. Reads only through group_log().';

-- ===========================================================================
-- 2. Recording
-- ===========================================================================

-- One helper so every trigger writes the same shape.
create or replace function public.log_group_event(
  p_group uuid,
  p_kind text,
  p_data jsonb default '{}'::jsonb,
  p_actor uuid default null
)
returns void
language sql
security definer
set search_path = ''
as $fn$
  insert into public.group_events (group_id, actor_id, kind, data)
  values (p_group, coalesce(p_actor, auth.uid()), p_kind, p_data);
$fn$;

-- ---- membership ----------------------------------------------------------
-- A join, a leave, a removal, a ban, an unban, and a hand-over of admin.
--
-- A delete cannot say whether the member left or was removed, so the actor tells
-- us: `leave_group` deletes the member's own row (actor = target), while
-- `kick_member` / `ban_member` act on someone else's.
create or replace function public.log_member_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    perform public.log_group_event(
      new.group_id, 'member_joined',
      jsonb_build_object('user_id', new.user_id, 'role', new.role),
      new.user_id
    );
  elsif tg_op = 'DELETE' then
    -- The group may be going away with the member (a group delete, or the last
    -- member leaving): there is nothing left to log against.
    if not exists (select 1 from public.groups g where g.id = old.group_id) then
      return null;
    end if;
    perform public.log_group_event(
      old.group_id,
      case when me is null or me = old.user_id
           then 'member_left' else 'member_kicked' end,
      jsonb_build_object('user_id', old.user_id, 'role', old.role)
    );
  elsif old.is_banned is distinct from new.is_banned then
    perform public.log_group_event(
      new.group_id,
      case when new.is_banned then 'member_banned' else 'member_unbanned' end,
      jsonb_build_object('user_id', new.user_id)
    );
  end if;

  if tg_op = 'UPDATE' and old.role is distinct from new.role
     and new.role = 'admin' then
    perform public.log_group_event(
      new.group_id, 'admin_transfer',
      jsonb_build_object('from', old.user_id, 'to', new.user_id)
    );
  end if;

  return null;
end;
$fn$;

drop trigger if exists group_members_log on public.group_members;
create trigger group_members_log
  after insert or update or delete on public.group_members
  for each row execute function public.log_member_event();

-- ---- the group's own settings -------------------------------------------
-- Only the aspects a member reads. The daily pointer and the streak counter move
-- on their own and are deliberately not events.
create or replace function public.log_group_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if old.name is distinct from new.name then
    perform public.log_group_event(
      new.id, 'group_renamed',
      jsonb_build_object('from', old.name, 'to', new.name)
    );
  end if;
  if old.pages_per_day is distinct from new.pages_per_day then
    perform public.log_group_event(
      new.id, 'pages_changed',
      jsonb_build_object('from', old.pages_per_day, 'to', new.pages_per_day)
    );
  end if;
  if old.type is distinct from new.type
     or old.join_policy is distinct from new.join_policy then
    perform public.log_group_event(
      new.id, 'privacy_changed',
      jsonb_build_object(
        'type', new.type, 'join_policy', new.join_policy
      )
    );
  end if;
  if old.invite_code is distinct from new.invite_code then
    perform public.log_group_event(new.id, 'code_regenerated');
  end if;
  if old.admin_id is distinct from new.admin_id then
    perform public.log_group_event(
      new.id, 'admin_transfer',
      jsonb_build_object('from', old.admin_id, 'to', new.admin_id)
    );
  end if;
  if old.encourage_on is distinct from new.encourage_on
     or old.bidding_on is distinct from new.bidding_on
     or old.freeze_on is distinct from new.freeze_on
     or old.ranking_on is distinct from new.ranking_on then
    perform public.log_group_event(
      new.id, 'group_settings',
      jsonb_build_object(
        'encourage', new.encourage_on,
        'bidding', new.bidding_on,
        'freeze', new.freeze_on,
        'ranking', new.ranking_on
      )
    );
  end if;
  if old.status is distinct from new.status and new.status = 'finished' then
    perform public.log_group_event(new.id, 'group_ended');
  end if;
  return null;
end;
$fn$;

drop trigger if exists groups_log on public.groups;
create trigger groups_log
  after update on public.groups
  for each row execute function public.log_group_change();

-- ---- the features --------------------------------------------------------
create or replace function public.log_freeze_use()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.used_on is not null and new.used_on is distinct from old.used_on
     and new.group_id is not null then
    perform public.log_group_event(
      new.group_id, 'freeze_used',
      jsonb_build_object('user_id', new.user_id, 'day', new.used_on)
    );
  end if;
  return null;
end;
$fn$;

drop trigger if exists freezes_log on public.freezes;
create trigger freezes_log
  after update on public.freezes
  for each row execute function public.log_freeze_use();

create or replace function public.log_bid_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if tg_op = 'INSERT' then
    perform public.log_group_event(
      new.group_id, 'bid_placed',
      jsonb_build_object(
        'user_id', new.user_id, 'pages', new.extra_pages, 'day', new.day
      ),
      new.user_id
    );
  elsif old.status is distinct from new.status
        and new.status = 'cancelled' then
    perform public.log_group_event(
      new.group_id, 'bid_cancelled',
      jsonb_build_object('user_id', new.user_id, 'pages', new.extra_pages)
    );
  end if;
  return null;
end;
$fn$;

drop trigger if exists bids_log on public.bids;
create trigger bids_log
  after insert or update on public.bids
  for each row execute function public.log_bid_event();

-- A broken group streak is a day the group lost, and the day's result row
-- already records exactly that.
create or replace function public.log_streak_broken()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.broken and (tg_op = 'INSERT' or not old.broken) then
    perform public.log_group_event(
      new.group_id, 'streak_broken',
      jsonb_build_object('day', new.day, 'missed', new.missed_count)
    );
  end if;
  return null;
end;
$fn$;

drop trigger if exists group_day_results_log on public.group_day_results;
create trigger group_day_results_log
  after insert or update on public.group_day_results
  for each row execute function public.log_streak_broken();

-- ---- joining by approval -------------------------------------------------
create or replace function public.log_join_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if tg_op = 'INSERT' then
    perform public.log_group_event(
      new.group_id, 'join_requested',
      jsonb_build_object('user_id', new.user_id),
      new.user_id
    );
  elsif old.status is distinct from new.status then
    perform public.log_group_event(
      new.group_id,
      case new.status
        when 'approved' then 'join_approved'
        when 'rejected' then 'join_rejected'
        else 'join_requested'
      end,
      jsonb_build_object('user_id', new.user_id)
    );
  end if;
  return null;
end;
$fn$;

drop trigger if exists join_requests_log on public.join_requests;
create trigger join_requests_log
  after insert or update on public.join_requests
  for each row execute function public.log_join_request();

-- ===========================================================================
-- 3. Reading (members only, paged by time)
-- ===========================================================================
create or replace function public.group_log(
  p_group uuid,
  p_before timestamptz default null,
  p_limit int default 30,
  p_kind text default null
)
returns table (
  id bigint,
  kind text,
  actor_id uuid,
  actor_name text,
  data jsonb,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  select
    e.id, e.kind, e.actor_id, p.display_name, e.data, e.created_at
  from public.group_events e
  left join public.profiles p on p.id = e.actor_id
  where e.group_id = p_group
    and (p_kind is null or e.kind = p_kind)
    and (p_before is null or e.created_at < p_before)
  order by e.created_at desc, e.id desc
  limit least(greatest(coalesce(p_limit, 30), 1), 50);
end;
$fn$;

-- ===========================================================================
-- 4. Retention — the log is a feature, not an archive (free tier)
-- ===========================================================================
create or replace function public.prune_group_events(p_days int default 180)
returns bigint
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  removed bigint;
begin
  delete from public.group_events
    where created_at < now() - make_interval(days => greatest(coalesce(p_days, 180), 30));
  get diagnostics removed = row_count;
  return removed;
end;
$fn$;

-- ===========================================================================
-- 5. Privileges
-- ===========================================================================
revoke all on function public.log_group_event(uuid, text, jsonb, uuid) from public;
revoke all on function public.log_member_event() from public;
revoke all on function public.log_group_change() from public;
revoke all on function public.log_freeze_use() from public;
revoke all on function public.log_bid_event() from public;
revoke all on function public.log_streak_broken() from public;
revoke all on function public.log_join_request() from public;
revoke all on function public.group_log(uuid, timestamptz, int, text) from public;
revoke all on function public.prune_group_events(int) from public;
grant execute on function public.group_log(uuid, timestamptz, int, text) to authenticated;
