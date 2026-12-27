-- Round 3 (owner, 2026-12-27):
--   1. Dense ranking: tied members share a rank and the next distinct rank is
--      the next number (1,1,1,2), not 1,1,1,4. Applied to get_ranking_board,
--      my_ranking_position and snapshot_ranking_places.
--   2. Verification badge changes notify the member through the normal
--      notifications outbox (inbox + phone push), with type verification_badge.

-- ---- 1. Dense ranking -------------------------------------------------------

create or replace function public.get_ranking_board(
  p_classification text,
  p_period text default 'weekly',
  p_limit integer default 100,
  p_offset integer default 0,
  p_day date default null
)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  value bigint,
  movement integer,
  active_days integer,
  pages bigint,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
  bounds record;
  baseline_day date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  select * into bounds from public.season_bounds(per, d);
  -- Movement is measured from the season baseline. All-time compares with
  -- the earliest recorded place snapshot (app start); weekly/monthly use the
  -- current season's start-day snapshot, or the earliest snapshot inside the
  -- season when that exact start day has no snapshot yet (for example the
  -- first month after ranking launched). Never silently compare with the live
  -- place, which falsely reported «ثابت».
  baseline_day := case
    when per = 'all_time' then coalesce((
      select min(rp.day) from public.ranking_places rp
      where rp.classification = p_classification
        and rp.period = 'all_time'
    ), d - 1)
    else coalesce(
      (
        select rp.day from public.ranking_places rp
        where rp.classification = p_classification
          and rp.period = per
          and rp.day = bounds.start_day
        limit 1
      ),
      (
        select min(rp.day) from public.ranking_places rp
        where rp.classification = p_classification
          and rp.period = per
          and rp.day >= bounds.start_day
          and rp.day < d
      )
    )
  end;

  return query
  with vals as (
    select * from public.ranking_values(d, p_classification, per)
  ),
  ranked as (
    select
      v.user_id, v.value, v.active_days, v.pages,
      dense_rank() over (
        order by v.value desc, v.active_days desc, v.pages desc
      )::int as place
    from vals v
    where v.value > 0
  )
  select
    r.user_id,
    p.display_name,
    p.avatar_url,
    r.place,
    r.value,
    coalesce((
      select rp.place from public.ranking_places rp
      where rp.day = baseline_day
        and rp.classification = p_classification
        and rp.period = per
        and rp.user_id = r.user_id
    ), r.place) - r.place as movement,
    r.active_days,
    r.pages,
    r.user_id = me as is_me
  from ranked r
  join public.profiles p on p.id = r.user_id
  order by r.place, r.value desc, r.active_days desc, r.pages desc, r.user_id
  limit least(greatest(coalesce(p_limit, 100), 1), 200)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;

comment on function public.get_ranking_board(text, text, integer, integer, date)
  is 'The app-wide ranking board for a classification (pages, points, khatmahs, streak, invitations) and fixed season (weekly Sat-Fri, monthly, all_time). Places use dense_rank over (value, active_days, pages): tied members share a rank and the next distinct rank is the next number (1,1,1,2). Weekly and monthly movement compares the live place with the current season start-day snapshot (or earliest snapshot inside the season when the start day has none); all-time compares with the earliest recorded snapshot (app start).';

create or replace function public.my_ranking_position(
  p_classification text,
  p_period text default 'weekly',
  p_day date default null
)
returns table (
  place integer,
  value bigint,
  participants integer,
  active_days integer,
  pages bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  return query
  with vals as (
    select * from public.ranking_values(d, p_classification, per)
  ),
  ranked as (
    select
      v.*,
      dense_rank() over (
        order by v.value desc, v.active_days desc, v.pages desc
      )::int as place
    from vals v
    where v.value > 0
  ),
  total as (
    select count(*)::int as participants from ranked
  ),
  mine as (
    select r.* from ranked r where r.user_id = me
  )
  select
    coalesce(
      (select m.place from mine m),
      (select count(distinct r.place)::int from ranked r) + 1
    ),
    coalesce((select m.value from mine m), 0::bigint),
    (select t.participants from total t),
    coalesce((select m.active_days from mine m), 0),
    coalesce((select m.pages from mine m), 0::bigint);
end;
$fn$;

create or replace function public.snapshot_ranking_places(p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  c text;
  per text;
begin
  foreach c in array array[
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ] loop
    foreach per in array array['weekly', 'monthly', 'all_time'] loop
      if c = 'streak' and per <> 'all_time' then
        continue;
      end if;
      delete from public.ranking_places rp
      where rp.day = p_day and rp.classification = c and rp.period = per;
      insert into public.ranking_places (
        day, classification, period, user_id, place
      )
      select p_day, c, per, x.user_id, x.place
      from (
        select
          v.user_id,
          dense_rank() over (
            order by v.value desc, v.active_days desc, v.pages desc
          )::int as place
        from public.ranking_values(p_day, c, per) v
        where v.value > 0
      ) x
      on conflict (day, classification, period, user_id) do nothing;
    end loop;
  end loop;
end;
$fn$;

-- ---- 2. Verification badge notification type + admin write ----------------

alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type = any (array[
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
    'member_limit_request_rejected', 'member_warning', 'group_announcement',
    'app_warning', 'weekly_summary', 'achievement', 'app_announcement',
    'app_broadcast_push', 'group_deleted', 'referral_joined',
    'admin_new_suggestion', 'suggestion_like', 'suggestion_admin_reply',
    'penalty', 'streak_broken', 'group_broken', 'verification_badge'
  ]));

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

  -- Notify the member when their visible badge changes (never for the owner,
  -- whose effective badge is always gold). The notification goes through the
  -- normal outbox, so it lands in the inbox and is pushed to the phone.
  if old_badge is distinct from norm and not target.is_verified_owner then
    perform public.enqueue_notification(
      p_user,
      null,
      'verification_badge',
      'verification_badge:' || gen_random_uuid()::text,
      jsonb_build_object('badge', norm, 'previous', old_badge),
      (now() at time zone 'Asia/Damascus')::date
    );
  end if;

  return query
  select p_user, target.is_verified_owner, norm;
end;
$fn$;

revoke all on function public.admin_set_verification_badge(uuid, text)
  from public, anon;
grant execute on function public.admin_set_verification_badge(uuid, text)
  to authenticated;

comment on function public.admin_set_verification_badge(uuid, text) is
  'App-admin-only manual assignment/removal of gray (admin/moderator) or blue (trusted/supporter) verification badges. Gold is never assignable here. Audited as verification_badge_set and notifies the affected member through the notifications outbox when the badge changes.';
