-- Stage B.1 — the group day view carries each member's finish time.
--
-- The members tab and the ranking show «أنهى HH:MM» beside a finished member.
-- That clock is a Damascus fact, and the device clock is never the authority
-- (AGENTS.md): a phone in another timezone, or with a wrong clock, would print
-- the wrong time. So the read resolves it server-side from the assignment's
-- `completed_at`, in the Damascus zone, as 'HH24:MI' — and null while the
-- member has not finished.
--
-- Adding an OUT column changes the row type, so the function is dropped and
-- recreated rather than replaced. It keeps everything else: the same body, the
-- same ordering, `language sql stable set search_path = ''`, and it stays an
-- invoker (NOT security definer) so RLS answers for the caller.

drop function if exists public.group_day_view(uuid);

create or replace function public.group_day_view(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  personal_streak integer,
  group_streak integer,
  has_assignment boolean,
  status text,
  start_page integer,
  end_page integer,
  group_froze_on date,
  finished_at text
)
language sql
stable
set search_path = ''
as $fn$
  select
    m.user_id,
    p.display_name,
    p.avatar_url,
    m.role,
    m.personal_streak,
    g.group_streak,
    a.id is not null as has_assignment,
    a.status,
    a.start_page,
    a.end_page,
    (
      select max(r.day) from public.group_day_results r
      where r.group_id = p_group and r.froze
    ) as group_froze_on,
    to_char(a.completed_at at time zone 'Asia/Damascus', 'HH24:MI')
      as finished_at
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  join public.groups g on g.id = m.group_id
  left join public.daily_assignments a
    on a.group_id = m.group_id and a.user_id = m.user_id
   and a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  where m.group_id = p_group and not m.is_banned
  order by (case when m.role = 'admin' then 0 else 1 end), m.joined_at;
$fn$;

-- A freshly created function starts executable by PUBLIC (and only the
-- `authenticated` grant is wanted), so the client roles are revoked first —
-- the same `from anon, public` shape `phase_1_5_function_privileges` uses.
revoke all on function public.group_day_view(uuid) from anon, public;

grant execute on function public.group_day_view(uuid) to authenticated;
