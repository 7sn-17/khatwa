-- Stage B.2 — the group day view carries the caller's nudges for each member.
--
-- «شجّعه» used to be a client-only state: the screen remembered who it nudged
-- this session and drew «شجّعته» from that set, and a sender who had already
-- used both nudges only found out when the server refused a third tap. The
-- honest state is the server's, and it rides the roster read the screen already
-- makes — no new call, no polling.
--
-- `group_day_view` gains ONE output column, `nudges_today`: how many times the
-- CALLER has nudged THAT member today (Damascus day), 0 when never. The rule is
-- the one inside `nudge_member` (Phase 4), mirrored here exactly:
--   count(*) of notifications_log rows of type 'nudge', for that group and that
--   recipient, on today, whose `data ->> 'from_user'` is the caller.
--
-- That forces a security change. The nudge rows belong to the RECIPIENT, whose
-- RLS a member cannot read, so a plain invoker could not count them. The
-- function becomes SECURITY DEFINER — which bypasses RLS — and therefore must
-- guard itself: `public.is_group_member(p_group)` in the WHERE clause means a
-- non-member reads ZERO rows, never someone else's roster. `search_path` stays
-- pinned to '' so the definer context cannot be hijacked by a schema shim. A
-- changed OUT list cannot be `create or replace`d, so the function is dropped
-- and recreated, and the grants are re-issued exactly as before.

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
  finished_at text,
  nudges_today integer
)
language sql
stable
security definer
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
      as finished_at,
    (
      select count(*) from public.notifications_log n
      where n.type = 'nudge'
        and n.group_id = p_group
        and n.user_id = m.user_id
        and n.day = (now() at time zone 'Asia/Damascus')::date
        and n.data ->> 'from_user' = auth.uid()::text
    )::int as nudges_today
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  join public.groups g on g.id = m.group_id
  left join public.daily_assignments a
    on a.group_id = m.group_id and a.user_id = m.user_id
   and a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  where m.group_id = p_group
    and not m.is_banned
    and public.is_group_member(p_group)
  order by (case when m.role = 'admin' then 0 else 1 end), m.joined_at;
$fn$;

-- A freshly created function starts executable by PUBLIC (and only the
-- `authenticated` grant is wanted), so the client roles are revoked first —
-- the same `from anon, public` shape the previous revision uses.
revoke all on function public.group_day_view(uuid) from public, anon;

grant execute on function public.group_day_view(uuid) to authenticated;

-- This one is SECURITY DEFINER, so say so on the function itself: it bypasses
-- RLS on purpose (the nudge rows are the recipient's), and it guards its own
-- membership read.
comment on function public.group_day_view(uuid) is $c$
What a member's tab shows for one group today (PRD §8.3), plus nudges_today:
how many times the CALLER nudged that member today (Damascus day). SECURITY
DEFINER, because the nudge rows belong to the recipient and a member cannot
read them under RLS; the WHERE clause then requires
public.is_group_member(p_group), so a non-member reads ZERO rows rather than
another group's roster. search_path is pinned to '' so the definer context
cannot be hijacked.
$c$;
