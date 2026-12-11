-- Stage C — «شجّعه» becomes rare enough to mean something.
--
-- The old rule allowed the same sender to encourage the same member twice a day,
-- and allowed a member to be encouraged without limit by everyone else. Both are
-- noise: an encouragement is only worth reading when it is not the same person
-- tapping twice, and a member who has already been encouraged five times has
-- heard it.
--
-- Three refusals, each with its own name, so the app can answer with one clean
-- sentence of its own:
--
--   * `recipient_muted`       the recipient turned «التشجيعات» off;
--   * `already_nudged_today`  this sender already encouraged this member today;
--   * `recipient_daily_limit` this member has already been encouraged five times
--                             today (by everyone together).
--
-- The old `nudge_limit` exception disappears with the two-a-day rule; nothing
-- raises it any more, so leaving it behind would be a name nobody can hit.
--
-- The daily counts are read from `notifications_log` — the same rows the sender
-- then writes — so the rules are stated in terms of the notifications that were
-- really queued, not a second ledger that could drift. Both reads are on the
-- existing `(user_id, created_at)` index and the type + day are already in the
-- row, so no new index is needed.

create or replace function public.nudge_member(p_group uuid, p_user uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  sent integer;
  received integer;
  my_name text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_user = me then
    raise exception 'cannot_nudge_self' using errcode = 'P0001';
  end if;

  if not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = me and not is_banned
  ) or not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = p_user and not is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  -- The recipient's own switch, asked before anything else the sender could not
  -- have known. This is what «هذا العضو أوقف إشعارات التشجيع» means.
  if not public.notification_allowed(p_user, 'nudge') then
    raise exception 'recipient_muted' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.daily_assignments a
    where a.group_id = p_group and a.user_id = p_user
      and a.assignment_date = today
      and a.status in ('completed', 'frozen')
  ) then
    raise exception 'already_finished' using errcode = 'P0001';
  end if;

  -- One nudge from this sender to this member per Damascus day.
  select count(*) into sent
  from public.notifications_log n
  where n.type = 'nudge'
    and n.group_id = p_group
    and n.user_id = p_user
    and n.day = today
    and n.data ->> 'from_user' = me::text;

  if sent >= 1 then
    raise exception 'already_nudged_today' using errcode = 'P0001';
  end if;

  -- Five received in the group today, from everyone together.
  select count(*) into received
  from public.notifications_log n
  where n.type = 'nudge'
    and n.group_id = p_group
    and n.user_id = p_user
    and n.day = today;

  if received >= 5 then
    raise exception 'recipient_daily_limit' using errcode = 'P0001';
  end if;

  select display_name into my_name from public.profiles where id = me;

  -- The dedupe key no longer carries a counter: with one nudge a day the key is
  -- the fact itself, so a replayed tap cannot queue a second row (PRD §12.5).
  perform public.enqueue_notification(
    p_user, p_group, 'nudge',
    'nudge:' || p_group || ':' || me || ':' || p_user || ':' || today,
    jsonb_build_object('name', my_name, 'from_user', me),
    today
  );

  -- Nothing left to spend today: the app decides the button's state from
  -- group_day_view's own `nudges_today`, not from this number.
  return 0;
end;
$fn$;

revoke all on function public.nudge_member(uuid, uuid) from public, anon;
grant execute on function public.nudge_member(uuid, uuid) to authenticated;

comment on function public.nudge_member(uuid, uuid) is
  $c$
Encourages one member of the caller's group (PRD §8.4): a kind nudge that never
touches streaks or points. Refused with `recipient_muted` when the recipient
turned «التشجيعات» off, `already_nudged_today` when the caller already encouraged
that member today, and `recipient_daily_limit` when that member has already been
encouraged five times in the group today. Those refusals are deliberate, not
defensive: a nudge that cannot land is not queued at all.
  $c$;

-- ---------------------------------------------------------------------------
-- The roster tells the app whether the button can land.
-- ---------------------------------------------------------------------------
-- `can_nudge` is the recipient's own switch, read in the same pass as the
-- caller's `nudges_today` — one join, no extra call, and the button can show
-- that this member is not taking encouragement before it is tapped (the tap
-- still answers with the sentence, because that is what the member reads).
--
-- A changed OUT list cannot be `create or replace`d, so the function is dropped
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
  nudges_today integer,
  can_nudge boolean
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
    )::int as nudges_today,
    public.notification_allowed(m.user_id, 'nudge') as can_nudge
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

revoke all on function public.group_day_view(uuid) from public, anon;

grant execute on function public.group_day_view(uuid) to authenticated;

comment on function public.group_day_view(uuid) is
  $c$
What a member's tab shows for one group today (PRD §8.3), plus nudges_today (how
many times the CALLER nudged that member today, Damascus day) and can_nudge (the
recipient's own «التشجيعات» switch, so the button can show before it is tapped
that this member is not taking encouragement). SECURITY DEFINER, because the
nudge rows belong to the recipient and a member cannot read them under RLS; the
WHERE clause then requires public.is_group_member(p_group), so a non-member reads
ZERO rows rather than another group's roster. search_path is pinned to '' so the
definer context cannot be hijacked.
  $c$;
