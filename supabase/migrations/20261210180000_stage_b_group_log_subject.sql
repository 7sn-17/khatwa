-- Stage B — the group log names the member the event is about.
--
-- `group_log` returned the actor's name only. Most events are *about* someone
-- (`member_joined`, `member_kicked`, `freeze_used`, `bid_placed`, a join
-- request): the member's id is in `data`, but a sheet cannot turn an id into a
-- name for someone who has left the group — they are not in the day view any
-- more. So the read resolves it server-side, once, in the same query.
--
-- `subject_name` is null for events with no subject (a rename, a settings flip).

-- Adding an OUT column changes the row type, so the function is replaced rather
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
    e.id,
    e.kind,
    e.actor_id,
    p.display_name,
    sp.display_name,
    e.data,
    e.created_at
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