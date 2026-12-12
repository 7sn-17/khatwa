-- ============================================================================
-- Pre-launch audit hardening (2026-12-12).
--
-- `complete_wird` accepted any `p_client_time` old enough to fall on the
-- assignment's own day. That is what the offline queue needs (PRD §16.15: a
-- finish claimed before midnight keeps its day), but it also let a client
-- **reopen a closed day**: send a backdated time for an assignment from days
-- ago and it was marked completed, scoring that day's pages and repairing the
-- personal and group streak. The PRD is explicit that the phone's clock is not
-- trusted (PRD §15.5, §16.3).
--
-- The guard: a finish may belong to **today or yesterday** (Damascus). Yesterday
-- exists for the offline queue's own overnight sync; anything older is a closed
-- day and is refused with `wrong_day` — the sentence the app already shows for
-- "this day has ended". `_sync` in the app drops an entry the server refuses, so
-- a queued finish older than that is discarded instead of retried forever.
--
-- Everything else in the function is unchanged.
-- ============================================================================
create or replace function public.complete_wird(
  p_assignment uuid,
  p_idempotency_key text,
  p_client_time timestamp with time zone default null
)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
  effective timestamptz;
  inserted integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_idempotency_key is null
     or char_length(p_idempotency_key) not between 8 and 128 then
    raise exception 'invalid_key' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.status = 'completed' then
    return a;
  end if;

  effective := coalesce(least(p_client_time, now()), now());

  -- A closed day cannot be reopened by a client-supplied time: the offline queue
  -- needs yesterday at most, and an older claim is a rewrite of history.
  if a.assignment_date
       < (now() at time zone 'Asia/Damascus')::date - 1 then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;
  if (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server,
    completed_at_client
  )
  values (a.id, me, p_idempotency_key, now(), p_client_time)
  on conflict (assignment_id) do nothing;
  get diagnostics inserted = row_count;

  select * into a from public.daily_assignments where id = a.id;

  if exists (
    select 1 from public.group_day_results r
    where r.group_id = a.group_id and r.day = a.assignment_date
  ) then
    perform public.finalize_group_day(a.group_id, a.assignment_date, false);
    if exists (
      select 1 from public.group_day_results r
      where r.group_id = a.group_id and r.day = a.assignment_date + 1
    ) then
      perform public.finalize_group_day(a.group_id, a.assignment_date + 1, false);
    end if;
    perform public.recompute_streaks(a.group_id);
  end if;

  if inserted > 0 then
    perform public.prune_notifications();
    perform public.poke_notifier();
  end if;

  return a;
end;
$fn$;

revoke all on function public.complete_wird(uuid, text, timestamptz)
  from public, anon;
grant execute on function public.complete_wird(uuid, text, timestamptz)
  to authenticated;

comment on function public.complete_wird(uuid, text, timestamptz) is
  'Marks the caller''s own assignment finished, idempotent per assignment. The '
  'day is the assignment''s own and no older than yesterday (Damascus); a '
  'client-supplied time may place the finish on that day but can never reopen '
  'an older one.';