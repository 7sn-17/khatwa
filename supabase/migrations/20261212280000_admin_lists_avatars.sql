-- The admin's two lists can show the member's photo.
--
-- The Members roster already draws every member's stored picture (`admin_members`
-- returns `avatar_url`), but the join requests and the reports did not: the
-- report RPC returned names only, and the request card threw away the URL the
-- RPC had already sent. A report is about a person, so the admin should see the
-- same face there as on the roster.
--
-- Changing the OUT columns needs a drop; the grants are re-issued exactly as
-- before (`authenticated` only, never `anon`).

drop function if exists public.group_reports(uuid, text);

create or replace function public.group_reports(
  p_group uuid,
  p_status text default 'open'
)
returns table (
  id uuid,
  reporter_id uuid,
  reporter_name text,
  reporter_avatar_url text,
  reported_id uuid,
  reported_name text,
  reported_avatar_url text,
  reason text,
  details text,
  status text,
  created_at timestamptz,
  minutes_ago integer,
  day_offset integer
)
language plpgsql
stable security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return query
  select r.id, r.reporter_id, rp.display_name, rp.avatar_url,
         r.reported_id, pd.display_name, pd.avatar_url,
         r.reason, r.details, r.status, r.created_at,
         greatest(0, (extract(epoch from ((now() at time zone 'Asia/Damascus')
           - (r.created_at at time zone 'Asia/Damascus'))) / 60)::int),
         ((now() at time zone 'Asia/Damascus')::date
           - (r.created_at at time zone 'Asia/Damascus')::date)
  from public.reports r
  join public.profiles rp on rp.id = r.reporter_id
  join public.profiles pd on pd.id = r.reported_id
  where r.group_id = p_group and (p_status is null or r.status = p_status)
  order by r.created_at desc limit 100;
end;
$fn$;

revoke all on function public.group_reports(uuid, text) from public, anon;
grant execute on function public.group_reports(uuid, text) to authenticated;