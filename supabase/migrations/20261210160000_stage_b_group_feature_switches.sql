-- Per-group feature switches (PRD §6.4): encouragement, bidding, freeze and the
-- group ranking.
--
-- These were prototype toggles with nothing behind them. The owner asked for
-- them to be real, and that is also the free-tier right thing: a group that does
-- not want bidding (or freezing, or encouragement, or a ranking) switches the
-- feature off, and then it is **refused by the server** as well as hidden by the
-- app — a disabled feature costs no notification, no leaderboard and no write.
--
-- Every column defaults to `true`, so every existing group keeps today's
-- behaviour and no other migration has to change.
--
-- Enforcement is a guard **trigger** rather than a check inside each RPC: the
-- write a disabled feature would have produced is refused at the table, so the
-- rule holds for any code path that forgets to ask — including a future one.

-- ===========================================================================
-- 1. The switches
-- ===========================================================================
alter table public.groups
  add column if not exists encourage_on boolean not null default true,
  add column if not exists bidding_on boolean not null default true,
  add column if not exists freeze_on boolean not null default true,
  add column if not exists ranking_on boolean not null default true;

comment on column public.groups.encourage_on is
  'false = no encouragement in this group: nudge_member is refused and the app hides «شجّعه».';
comment on column public.groups.bidding_on is
  'false = no bidding in this group: a bid cannot be placed or re-activated.';
comment on column public.groups.freeze_on is
  'false = a freeze cannot be used on this group (buying one is personal and stays).';
comment on column public.groups.ranking_on is
  'false = no group ranking: the tab is hidden and group_leaderboard refuses.';

-- Reads one group's flag. Internal: the guards and the RPCs use it, the client
-- reads the columns straight off the group row it already fetches.
create or replace function public.group_feature_is_on(
  p_group uuid,
  p_feature text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(
    case p_feature
      when 'encourage' then g.encourage_on
      when 'bidding' then g.bidding_on
      when 'freeze' then g.freeze_on
      when 'ranking' then g.ranking_on
      else true
    end,
    true
  )
  from public.groups g
  where g.id = p_group;
$fn$;

-- ===========================================================================
-- 2. Guards — the write a disabled feature would produce is refused
-- ===========================================================================

-- A bid that is (or stays) active. Completing or cancelling one is always
-- allowed, so switching bidding off never strands a bid someone already placed.
create or replace function public.assert_bidding_on()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.status = 'active'
     and not public.group_feature_is_on(new.group_id, 'bidding') then
    raise exception 'bidding_off' using errcode = 'P0001';
  end if;
  return new;
end;
$fn$;

-- The encouragement notification is the feature: without it there is nothing
-- for the member to receive, and nothing to spend a push on.
create or replace function public.assert_encourage_on()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.type = 'nudge'
     and new.group_id is not null
     and not public.group_feature_is_on(new.group_id, 'encourage') then
    raise exception 'encourage_off' using errcode = 'P0001';
  end if;
  return new;
end;
$fn$;

-- Using a freeze on this group. Buying one stays personal and untouched: it is
-- the member's own resource, bought once a month, and another group may allow it.
-- Only an update can use a freeze (`use_freeze` flips an existing row from
-- `active` to `used`), so the trigger never has to read `old` on an insert.
create or replace function public.assert_freeze_on()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.used_on is not null
     and new.used_on is distinct from old.used_on
     and new.group_id is not null
     and not public.group_feature_is_on(new.group_id, 'freeze') then
    raise exception 'freeze_off' using errcode = 'P0001';
  end if;
  return new;
end;
$fn$;

drop trigger if exists bids_feature_guard on public.bids;
create trigger bids_feature_guard
  before insert or update on public.bids
  for each row execute function public.assert_bidding_on();

drop trigger if exists notifications_feature_guard on public.notifications_log;
create trigger notifications_feature_guard
  before insert on public.notifications_log
  for each row execute function public.assert_encourage_on();

drop trigger if exists freezes_feature_guard on public.freezes;
create trigger freezes_feature_guard
  before update on public.freezes
  for each row execute function public.assert_freeze_on();

-- ===========================================================================
-- 3. The admin's switch (admin only)
-- ===========================================================================
create or replace function public.set_group_settings(
  p_group uuid,
  p_encourage boolean default null,
  p_bidding boolean default null,
  p_freeze boolean default null,
  p_ranking boolean default null
)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  updated public.groups;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  update public.groups
    set encourage_on = coalesce(p_encourage, encourage_on),
        bidding_on = coalesce(p_bidding, bidding_on),
        freeze_on = coalesce(p_freeze, freeze_on),
        ranking_on = coalesce(p_ranking, ranking_on)
    where id = p_group and status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  return updated;
end;
$fn$;

-- ===========================================================================
-- 4. Privileges
-- ===========================================================================
revoke all on function public.group_feature_is_on(uuid, text) from public;
revoke all on function public.set_group_settings(
  uuid, boolean, boolean, boolean, boolean
) from public;
grant execute on function public.set_group_settings(
  uuid, boolean, boolean, boolean, boolean
) to authenticated;
