-- Stage D — the two admin lists carry the server's «how long ago».
--
-- The Members and Supervision tabs show when a request arrived and when a report
-- was filed. That label must come from the server's Damascus clock, like the
-- group log and the notification inbox, not from the phone: a device with a
-- wrong clock (or in another timezone) must not relabel a real event.
--
-- `minutes_ago` and `day_offset` are added to the existing return shapes, which
-- is why the functions are recreated rather than replaced (a changed OUT list
-- cannot be `create or replace`d).

drop function if exists public.group_join_requests(uuid);

create function public.group_join_requests(p_group uuid)
returns table (
  id uuid,
  user_id uuid,
  display_name text,
  avatar_url text,
  requested_at timestamptz,
  minutes_ago integer,
  day_offset integer,
  member_of integer,
  at_group_limit boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  return query
  select
    r.id,
    r.user_id,
    p.display_name,
    p.avatar_url,
    r.requested_at,
    greatest(0, (extract(epoch from (
      (now() at time zone 'Asia/Damascus')
        - (r.requested_at at time zone 'Asia/Damascus')
    )) / 60)::int),
    ((now() at time zone 'Asia/Damascus')::date
      - (r.requested_at at time zone 'Asia/Damascus')::date),
    coalesce((
      select count(*)
      from public.group_members m
      join public.groups g on g.id = m.group_id
      where m.user_id = r.user_id and m.role = 'member'
        and g.status = 'active' and not m.is_banned
    ), 0)::int,
    coalesce((
      select count(*)
      from public.group_members m
      join public.groups g on g.id = m.group_id
      where m.user_id = r.user_id and m.role = 'member'
        and g.status = 'active' and not m.is_banned
    ), 0) >= 5
  from public.join_requests r
  join public.profiles p on p.id = r.user_id
  where r.group_id = p_group and r.status = 'pending'
  order by r.requested_at asc;
end;
$function$;

revoke all on function public.group_join_requests(uuid) from public, anon;
grant execute on function public.group_join_requests(uuid) to authenticated;

drop function if exists public.group_reports(uuid, text);

create function public.group_reports(p_group uuid, p_status text default 'open')
returns table (
  id uuid,
  reporter_id uuid,
  reporter_name text,
  reported_id uuid,
  reported_name text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  minutes_ago integer,
  day_offset integer
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not public.is_group_admin(p_group) and not public.is_app_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  return query
  select
    r.id,
    r.reporter_id,
    rp.display_name,
    r.reported_id,
    pd.display_name,
    r.reason,
    r.details,
    r.status,
    r.created_at,
    greatest(0, (extract(epoch from (
      (now() at time zone 'Asia/Damascus')
        - (r.created_at at time zone 'Asia/Damascus')
    )) / 60)::int),
    ((now() at time zone 'Asia/Damascus')::date
      - (r.created_at at time zone 'Asia/Damascus')::date)
  from public.reports r
  join public.profiles rp on rp.id = r.reporter_id
  join public.profiles pd on pd.id = r.reported_id
  where r.group_id = p_group
    and (p_status is null or r.status = p_status)
  order by r.created_at desc
  limit 100;
end;
$function$;

revoke all on function public.group_reports(uuid, text) from public, anon;
grant execute on function public.group_reports(uuid, text) to authenticated;