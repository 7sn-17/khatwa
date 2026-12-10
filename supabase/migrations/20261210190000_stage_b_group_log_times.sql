-- Stage B — the group log reads time from the server, not the device.
--
-- A log row is grouped under «اليوم» / «أمس» and carries a clock chip. Both are
-- Damascus facts, and the device clock is never the authority (AGENTS.md): a
-- phone in another timezone, or with a wrong clock, would group last night's
-- join under today. So the read returns them resolved:
--
--   day         the Damascus calendar day the event happened on (for grouping)
--   day_offset  how many days ago that was, from the server's Damascus today
--               (0 = today, 1 = yesterday, 2+ = an older day)
--   clock       the Damascus wall clock as 'HH24:MI' (the sheet formats it)
--
-- Adding OUT columns changes the row type, so the function is replaced rather
-- than redefined.

drop function if exists public.group_log(uuid, timestamptz, int, text);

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
  subject_name text,
  data jsonb,
  created_at timestamptz,
  day date,
  day_offset int,
  clock text
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  select
    e.id,
    e.kind,
    e.actor_id,
    p.display_name,
    sp.display_name,
    e.data,
    e.created_at,
    (e.created_at at time zone 'Asia/Damascus')::date,
    syria_today - (e.created_at at time zone 'Asia/Damascus')::date,
    to_char(e.created_at at time zone 'Asia/Damascus', 'HH24:MI')
  from public.group_events e
  left join public.profiles p on p.id = e.actor_id
  left join public.profiles sp
    on sp.id = case
      when e.data ? 'user_id' then (e.data ->> 'user_id')::uuid
      else null
    end
  where e.group_id = p_group
    and (p_kind is null or e.kind = p_kind)
    and (p_before is null or e.created_at < p_before)
  order by e.created_at desc, e.id desc
  limit least(greatest(coalesce(p_limit, 30), 1), 50);
end;
$fn$;

revoke all on function public.group_log(uuid, timestamptz, int, text) from public;
grant execute on function public.group_log(uuid, timestamptz, int, text)
  to authenticated;