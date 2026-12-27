-- Verification badges (owner, 2026-12-27):
--   gold  — the app owner only (profiles.is_verified_owner, existing flag)
--   gray  — admin/moderator, assigned manually from the app-admin dashboard
--   blue  — trusted user / supporter, assigned manually from the app-admin dashboard
--
-- The flag is server-side only. Direct client writes are refused by a trigger,
-- the admin RPC has the forbidden guard and audits every change, and the one
-- authenticated read returns only member ids and their effective badge (gold
-- takes precedence if a manual flag is also present). Older builds keep their
-- verified_owner() read untouched.

alter table public.profiles
  add column if not exists verification_badge text not null default 'none';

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
    if new.verification_badge is distinct from 'none'
       and current_user not in ('postgres', 'supabase_admin', 'service_role') then
      raise exception 'verification_badge_protected' using errcode = '42501';
    end if;
  elsif new.verification_badge is distinct from old.verification_badge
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

-- Effective badges for every visible verification mark. Kept small: only
-- members carrying a badge are returned, and no email or private data travels.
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
  select
    p.id,
    case
      when p.is_verified_owner then 'gold'
      else p.verification_badge
    end as badge
  from public.profiles p
  where p.is_verified_owner
     or p.verification_badge in ('gray', 'blue')
  order by p.is_verified_owner desc, p.created_at, p.id;
$fn$;

revoke all on function public.verified_badges() from public, anon;
grant execute on function public.verified_badges() to authenticated;

comment on function public.verified_badges() is
  'Server-side verification tiers: gold (owner only), gray (admin/moderator, manual), blue (trusted/supporter, manual). Gold wins when a manual flag is also stored.';

-- App-admin write: assign/remove a manual gray/blue badge (or none).
create or replace function public.admin_set_verification_badge(
  p_user uuid,
  p_badge text
)
returns table (
  user_id uuid,
  is_verified_owner boolean,
  verification_badge text
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target public.profiles;
  norm text := lower(coalesce(btrim(p_badge), 'none'));
  old_badge text;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if norm not in ('none', 'gray', 'blue') then
    raise exception 'invalid_badge' using errcode = '22023';
  end if;

  select * into target from public.profiles where id = p_user for update;
  if target.id is null then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  old_badge := target.verification_badge;
  update public.profiles
     set verification_badge = norm
   where id = p_user;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    'verification_badge_set',
    p_user,
    jsonb_build_object('from', old_badge, 'to', norm)
  );

  return query
  select p_user, target.is_verified_owner, norm;
end;
$fn$;

revoke all on function public.admin_set_verification_badge(uuid, text)
  from public, anon;
grant execute on function public.admin_set_verification_badge(uuid, text)
  to authenticated;

comment on function public.admin_set_verification_badge(uuid, text) is
  'App-admin-only manual assignment/removal of gray (admin/moderator) or blue (trusted/supporter) verification badges. Gold is never assignable here. Audited as verification_badge_set.';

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
    'global_report_resolved', 'verification_badge_set'
  ]));

-- The admin users list now carries the raw manual badge and the owner flag so
-- the dashboard can draw/toggle the right controls without guessing.
drop function if exists public.admin_users_list(text, integer, integer);
create function public.admin_users_list(
  p_search text default null,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid,
  display_name text,
  email text,
  avatar_url text,
  is_app_admin boolean,
  is_banned boolean,
  groups_count integer,
  pages_read bigint,
  created_at timestamptz,
  is_verified_owner boolean,
  verification_badge text
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  q text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  with page as (
    select pr.id, pr.display_name, u.email::text as email, pr.avatar_url,
           pr.is_app_admin, pr.created_at,
           pr.is_verified_owner, pr.verification_badge
    from public.profiles pr
    left join auth.users u on u.id = pr.id
    where (
      q is null
      or pr.display_name ilike '%' || q || '%'
      or coalesce(u.email, '') ilike '%' || q || '%'
    )
    -- Newest account first (first account creation), not last sign-in.
    order by pr.created_at desc, pr.id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0)
  ),
  group_counts as (
    select m.user_id, count(*)::int as n
    from public.group_members m
    where m.user_id in (select pg1.id from page pg1) and not m.is_banned
    group by m.user_id
  ),
  page_pages as (
    select l.user_id, coalesce(sum(l.pages_read), 0)::bigint as n
    from public.points_ledger l
    where l.user_id in (select pg2.id from page pg2) and l.source = 'daily'
    group by l.user_id
  ),
  page_adjustments as (
    select a.user_id, coalesce(sum(a.pages_delta), 0)::bigint as n
    from public.member_adjustments a
    where a.user_id in (select pg3.id from page pg3)
    group by a.user_id
  )
  select pg.id, pg.display_name, pg.email, pg.avatar_url, pg.is_app_admin,
         exists (select 1 from public.blocked_users b where b.user_id = pg.id),
         coalesce(gc.n, 0),
         greatest(
           coalesce(pp.n, 0) + coalesce(pa.n, 0),
           0::bigint
         ),
         pg.created_at,
         pg.is_verified_owner,
         pg.verification_badge
  from page pg
  left join group_counts gc on gc.user_id = pg.id
  left join page_pages pp on pp.user_id = pg.id
  left join page_adjustments pa on pa.user_id = pg.id;
end;
$fn$;

revoke all on function public.admin_users_list(text, integer, integer)
  from public, anon;
grant execute on function public.admin_users_list(text, integer, integer)
  to authenticated;
