-- Verification badge settings and automatic blue badge for the all-time
-- points leader (owner, 2026-12-29).
--
--   * App admins can edit the name and description of the three verification
--     tiers from a new dashboard section; every client reads the live server
--     copy when it shows the badge explanation.
--   * The blue badge is also granted automatically to whoever holds
--     `khatwa_leader` (the all-time points leader, including ties), and moves
--     when the leader changes. The app admin can switch this automatic grant
--     off and back on.
--   * Automatic blue is additive: the owner keeps gold plus blue, an admin
--     keeps gray plus blue, and a manually assigned blue is never duplicated.
--     Manual flags stay exactly as before.

alter table public.profiles
  add column if not exists verification_badge_auto boolean not null default false;

alter table public.profiles
  drop constraint if exists profiles_verification_badge_check;
alter table public.profiles
  add constraint profiles_verification_badge_check
  check (verification_badge in ('none', 'gray', 'blue'));

create or replace function public.protect_verification_badge()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $fn$
begin
  if tg_op = 'INSERT' then
    if (new.verification_badge is distinct from 'none'
        or new.verification_badge_auto)
       and current_user not in ('postgres', 'supabase_admin', 'service_role') then
      raise exception 'verification_badge_protected' using errcode = '42501';
    end if;
  elsif (new.verification_badge is distinct from old.verification_badge
         or new.verification_badge_auto is distinct from old.verification_badge_auto)
        and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'verification_badge_protected' using errcode = '42501';
  end if;
  return new;
end;
$fn$;

revoke all on function public.protect_verification_badge()
  from public, anon, authenticated;

drop trigger if exists profiles_protect_verification_badge on public.profiles;
create trigger profiles_protect_verification_badge
  before insert or update on public.profiles
  for each row execute function public.protect_verification_badge();

create table if not exists public.verification_badge_config (
  id boolean primary key default true check (id),
  auto_blue_enabled boolean not null default true,
  gold_name text not null default 'شارة مالك التطبيق ومطوّره',
  gold_description text not null default
    'الشارة الذهبية تظهر بجانب اسم مالك التطبيق ومطوّره للدلالة على الحساب الرسمي.',
  gray_name text not null default 'فريق الإدارة',
  gray_description text not null default
    'تظهر هذه الشارة بجانب أسماء أعضاء فريق إدارة التطبيق والمشرفين عليه.',
  blue_name text not null default 'شارة توثيق',
  blue_description text not null default
    'تظهر هذه الشارة بجانب اسم الحساب للدلالة على أنه حساب موثّق.',
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);

alter table public.verification_badge_config enable row level security;
revoke all on table public.verification_badge_config
  from public, anon, authenticated;

insert into public.verification_badge_config (id)
values (true)
on conflict (id) do nothing;

-- Effective badges: gold owner, manual gray/blue, and additive automatic blue.
-- Rows are ordered blue first so older builds (which keep one value per user)
-- retain the manual/owner tier when both are present; the new client collects
-- every row and sorts by tier order.
create or replace function public.verified_badges()
returns table (
  user_id uuid,
  badge text
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select b.user_id, b.badge
  from (
    select p.id as user_id, 'gold'::text as badge, 1 as ord
    from public.profiles p
    where p.is_verified_owner
    union all
    select p.id, p.verification_badge, 2
    from public.profiles p
    where not p.is_verified_owner
      and p.verification_badge in ('gray', 'blue')
    union all
    select p.id, 'blue', 3
    from public.profiles p
    where p.verification_badge_auto
      and (p.is_verified_owner
           or p.verification_badge is distinct from 'blue')
  ) b
  order by b.ord desc, b.user_id;
$fn$;

revoke all on function public.verified_badges() from public, anon;
grant execute on function public.verified_badges() to authenticated;

comment on function public.verified_badges() is
  'Server-side verification marks: gold (owner only), manual gray/blue, and additive automatic blue for the all-time points leader. A member can carry more than one effective badge.';

-- App-admin-only read/write for the editable badge copy and auto-blue switch.
create or replace function public.get_verification_badge_config()
returns table (
  auto_blue_enabled boolean,
  gold_name text,
  gold_description text,
  gray_name text,
  gray_description text,
  blue_name text,
  blue_description text,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    c.auto_blue_enabled,
    c.gold_name,
    c.gold_description,
    c.gray_name,
    c.gray_description,
    c.blue_name,
    c.blue_description,
    c.updated_at
  from public.verification_badge_config c
  where c.id;
$fn$;

revoke all on function public.get_verification_badge_config()
  from public, anon;
grant execute on function public.get_verification_badge_config()
  to authenticated;

create or replace function public.admin_update_verification_badge_config(
  p_badge text default null,
  p_name text default null,
  p_description text default null,
  p_auto_blue_enabled boolean default null
)
returns table (
  auto_blue_enabled boolean,
  gold_name text,
  gold_description text,
  gray_name text,
  gray_description text,
  blue_name text,
  blue_description text,
  updated_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  badge text := nullif(lower(btrim(coalesce(p_badge, ''))), '');
  clean_name text := nullif(btrim(coalesce(p_name, '')), '');
  clean_desc text := nullif(btrim(coalesce(p_description, '')), '');
  before_row public.verification_badge_config;
  after_row public.verification_badge_config;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if badge is not null and badge not in ('gold', 'gray', 'blue') then
    raise exception 'invalid_badge' using errcode = '22023';
  end if;
  if badge is null and (p_name is not null or p_description is not null) then
    raise exception 'invalid_badge' using errcode = '22023';
  end if;
  if p_name is not null and clean_name is null then
    raise exception 'title_required' using errcode = '22023';
  end if;
  if p_description is not null and clean_desc is null then
    raise exception 'body_required' using errcode = '22023';
  end if;
  if clean_name is not null and char_length(clean_name) > 60 then
    raise exception 'title_too_long' using errcode = '22023';
  end if;
  if clean_desc is not null and char_length(clean_desc) > 240 then
    raise exception 'body_too_long' using errcode = '22023';
  end if;

  select * into before_row
  from public.verification_badge_config
  where id
  for update;
  if not found then
    insert into public.verification_badge_config (id) values (true);
    select * into before_row
    from public.verification_badge_config
    where id
    for update;
  end if;

  update public.verification_badge_config c
  set
    auto_blue_enabled = coalesce(p_auto_blue_enabled, c.auto_blue_enabled),
    gold_name = case
      when badge = 'gold' and clean_name is not null then clean_name
      else c.gold_name
    end,
    gold_description = case
      when badge = 'gold' and clean_desc is not null then clean_desc
      else c.gold_description
    end,
    gray_name = case
      when badge = 'gray' and clean_name is not null then clean_name
      else c.gray_name
    end,
    gray_description = case
      when badge = 'gray' and clean_desc is not null then clean_desc
      else c.gray_description
    end,
    blue_name = case
      when badge = 'blue' and clean_name is not null then clean_name
      else c.blue_name
    end,
    blue_description = case
      when badge = 'blue' and clean_desc is not null then clean_desc
      else c.blue_description
    end,
    updated_at = now(),
    updated_by = me
  where c.id;

  select * into after_row from public.verification_badge_config where id;
  perform public.sync_leader_verification_badge();

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    'verification_badge_config_updated',
    null,
    jsonb_build_object(
      'badge', badge,
      'name', clean_name,
      'description', clean_desc,
      'auto_blue_enabled', p_auto_blue_enabled,
      'before', jsonb_build_object(
        'auto_blue_enabled', before_row.auto_blue_enabled,
        'gold_name', before_row.gold_name,
        'gold_description', before_row.gold_description,
        'gray_name', before_row.gray_name,
        'gray_description', before_row.gray_description,
        'blue_name', before_row.blue_name,
        'blue_description', before_row.blue_description
      ),
      'after', jsonb_build_object(
        'auto_blue_enabled', after_row.auto_blue_enabled,
        'gold_name', after_row.gold_name,
        'gold_description', after_row.gold_description,
        'gray_name', after_row.gray_name,
        'gray_description', after_row.gray_description,
        'blue_name', after_row.blue_name,
        'blue_description', after_row.blue_description
      )
    )
  );

  return query
  select
    after_row.auto_blue_enabled,
    after_row.gold_name,
    after_row.gold_description,
    after_row.gray_name,
    after_row.gray_description,
    after_row.blue_name,
    after_row.blue_description,
    after_row.updated_at;
end;
$fn$;

revoke all on function public.admin_update_verification_badge_config(
  text, text, text, boolean
) from public, anon;
grant execute on function public.admin_update_verification_badge_config(
  text, text, text, boolean
) to authenticated;

-- Sync the additive blue flag with the current all-time leader badge. Safe to
-- call repeatedly; only profiles whose auto flag changes are touched, and the
-- trigger function runs as the owner so protected columns stay server-owned.
create or replace function public.sync_leader_verification_badge()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  enabled boolean;
begin
  select c.auto_blue_enabled into enabled
  from public.verification_badge_config c
  where c.id;

  if coalesce(enabled, false) then
    update public.profiles p
    set verification_badge_auto = exists (
      select 1
      from public.badge_leaders bl
      where bl.badge_id = 'khatwa_leader' and bl.user_id = p.id
    )
    where p.verification_badge_auto is distinct from exists (
      select 1
      from public.badge_leaders bl
      where bl.badge_id = 'khatwa_leader' and bl.user_id = p.id
    );
  else
    update public.profiles p
    set verification_badge_auto = false
    where p.verification_badge_auto;
  end if;
end;
$fn$;

revoke all on function public.sync_leader_verification_badge()
  from public, anon, authenticated;

create or replace function public.badge_leaders_sync_verification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  perform public.sync_leader_verification_badge();
  return null;
end;
$fn$;

revoke all on function public.badge_leaders_sync_verification()
  from public, anon, authenticated;

drop trigger if exists badge_leaders_sync_verification_trg
  on public.badge_leaders;
create trigger badge_leaders_sync_verification_trg
  after insert or update or delete on public.badge_leaders
  for each statement execute function public.badge_leaders_sync_verification();

create or replace function public.evaluate_leader_badge()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  top_points bigint;
  top_days integer;
  top_pages bigint;
  new_ids uuid[] := '{}'::uuid[];
  old_ids uuid[] := '{}'::uuid[];
  u uuid;
begin
  select gt.points, gt.active_days, gt.pages
  into top_points, top_days, top_pages
  from public.global_totals gt
  join public.profiles p on p.id = gt.user_id
  where gt.points > 0
    and not exists (
      select 1 from public.blocked_users b where b.user_id = gt.user_id
    )
  order by gt.points desc, gt.active_days desc, gt.pages desc, gt.user_id
  limit 1;

  select coalesce(array_agg(x.user_id), '{}'::uuid[]) into new_ids
  from (
    select gt.user_id
    from public.global_totals gt
    join public.profiles p on p.id = gt.user_id
    where gt.points = coalesce(top_points, -1)
      and gt.active_days = coalesce(top_days, -1)
      and gt.pages = coalesce(top_pages, -1)
      and gt.points > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      )
  ) x;

  select coalesce(array_agg(bl.user_id), '{}'::uuid[]) into old_ids
  from public.badge_leaders bl
  where bl.badge_id = 'khatwa_leader';

  foreach u in array new_ids loop
    if not (u = any(old_ids)) then
      insert into public.badge_leaders (badge_id, user_id, updated_at)
      values ('khatwa_leader', u, now())
      on conflict (badge_id, user_id) do update set updated_at = now();
      perform public.award_badge(u, 'khatwa_leader');
    end if;
  end loop;

  delete from public.badge_leaders bl
  where bl.badge_id = 'khatwa_leader'
    and not (bl.user_id = any(new_ids));

  perform public.sync_leader_verification_badge();
end;
$fn$;

revoke all on function public.evaluate_leader_badge()
  from public, anon, authenticated;

-- Audit action for the new config writes.
alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action = any (array[
    'limit_approved', 'limit_rejected', 'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned', 'broadcast', 'warning_sent',
    'user_deleted', 'suggestion_deleted', 'suggestion_restored',
    'suggestion_replied', 'suggestion_reply_cleared',
    'user_points_reset', 'user_pages_reset', 'user_totals_adjusted',
    'report_resolved', 'penalty_applied', 'penalty_lifted',
    'global_report_resolved', 'verification_badge_set', 'report_deleted',
    'verification_badge_config_updated'
  ]));

-- The current leader gets the additive blue immediately after this migration;
-- later leader changes run the same sync through the badge_leaders trigger.
select public.sync_leader_verification_badge();
