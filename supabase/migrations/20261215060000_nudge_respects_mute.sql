-- A penalty's first real effect: a muted member cannot nudge.
--
-- `20261215050000_reports_penalties.sql` made a penalty a row and an effect in
-- one transaction, and gave the acting paths one question to ask: `is_muted`.
-- `nudge_member` is the first (and only) path that asked nothing, so a mute was
-- a record with no teeth. This adds the question, in the one place a nudge
-- begins.
--
-- The whole function is recreated rather than patched: a `create or replace` is
-- the only way to change a function body, and reproducing it here keeps the
-- definition in one readable piece. Nothing else about the nudge changes.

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

  -- The sender's own standing, asked before anything else they could not have
  -- known: a member the admins have muted does not get to encourage others.
  -- `is_muted` covers a group mute and an app-wide one, and only while the
  -- decision is live.
  if public.is_muted(p_group, me) then
    raise exception 'you_are_muted' using errcode = 'P0001';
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
