-- Phase 6 follow-up — the certificate payload the app draws.
--
-- The owner wants a professional, good-looking certificate the app can draw
-- and share as an image. Drawing and sharing stay in the app (a design-phase
-- job, and the only free-plan way: no server image generation), so the server's
-- duty is to hand it complete facts. Two things were missing:
--
--   * when this khatmah *started* (a certificate needs a date range, in Hijri
--     and Gregorian — the app converts, Postgres has no Hijri calendar);
--   * how much each participant actually read, so the certificate can name them
--     with their pages instead of just a list of names.
--
-- The member list is also taken from the khatmah's own window now, not from the
-- roster at the closing moment: someone who read for months and then left still
-- belongs on the certificate.

alter table public.groups
  add column khatmah_started_at timestamptz not null default now();

-- Khatmah 1 of an existing group began when the group did.
update public.groups set khatmah_started_at = created_at;

-- ===========================================================================
-- Closing the khatmah, with the full certificate payload
-- ===========================================================================
create or replace function public.settle_khatmah(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  g public.groups;
  remaining int;
  started date;
  participants int;
  members jsonb;
  payload jsonb;
begin
  select * into g from public.groups where id = p_group;
  if g.id is null or g.status <> 'active' then
    return;
  end if;

  remaining := 604 - g.current_group_page;
  if remaining < 0 or remaining > 10 then
    return;
  end if;

  if remaining = 0 then
    started := (g.khatmah_started_at at time zone 'Asia/Damascus')::date;

    -- Everyone who had a wird at any point during this khatmah, with the pages
    -- they read in it. Someone who left mid-khatmah keeps the credit.
    select coalesce(jsonb_agg(x order by x ->> 'name'), '[]'::jsonb),
           count(*)
      into members, participants
    from (
      select jsonb_build_object(
        'name', pr.display_name,
        'pages_read', coalesce((
          select sum(l.pages_read)
          from public.points_ledger l
          where l.user_id = d.user_id
            and l.group_id = p_group
            and l.source = 'daily'
            and l.day between started and p_day
        ), 0),
        'completed', coalesce(mem.personal_page_pointer, 0) >= 604
      ) as x
      from (
        select distinct a.user_id
        from public.daily_assignments a
        where a.group_id = p_group
          and a.assignment_date between started and p_day
      ) d
      join public.profiles pr on pr.id = d.user_id
      left join public.group_members mem
        on mem.group_id = p_group and mem.user_id = d.user_id
    ) t;

    payload := jsonb_build_object(
      'group', g.name,
      'khatmah', g.khatmah_number,
      'pages', 604,
      'pages_per_day', g.pages_per_day,
      'started_day', started,
      'finished_day', p_day,
      'finished_at', now(),
      'member_count', participants,
      'members', members
    );

    insert into public.khatmahs (
      group_id, number, group_name, pages, member_count, finished_day,
      finished_at, certificate
    )
    values (
      p_group, g.khatmah_number, g.name, 604, participants, p_day,
      now(), payload
    )
    on conflict (group_id, number) do nothing;

    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'khatmah_finished',
      'khatmah_finished:' || p_group || ':' || g.khatmah_number || ':'
        || m.user_id,
      p_day,
      jsonb_build_object(
        'group', g.name,
        'khatmah', g.khatmah_number,
        'members', participants
      )
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
    on conflict (dedupe_key) do nothing;
  else
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'khatmah_approaching',
      'khatmah_approaching:' || p_group || ':' || g.khatmah_number || ':'
        || m.user_id,
      p_day,
      jsonb_build_object(
        'group', g.name,
        'khatmah', g.khatmah_number,
        'remaining', remaining
      )
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
    on conflict (dedupe_key) do nothing;
  end if;
end;
$fn$;

-- ===========================================================================
-- A new khatmah starts today
-- ===========================================================================
create or replace function public.restart_khatmah(p_group uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  g public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into g
  from public.groups
  where id = p_group and status = 'active'
  for update;
  if g.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  if g.current_group_page < 604 then
    raise exception 'khatmah_not_finished' using errcode = 'P0001';
  end if;

  update public.group_members
    set personal_page_pointer = 0
    where group_id = p_group and not is_banned;

  update public.groups
    set current_group_page = 0,
        khatmah_number = khatmah_number + 1,
        khatmah_started_at = now()
    where id = p_group
    returning * into g;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where group_id = p_group and status = 'active';

  delete from public.daily_assignments
    where group_id = p_group and assignment_date = today
      and status = 'pending';

  return g;
end;
$fn$;