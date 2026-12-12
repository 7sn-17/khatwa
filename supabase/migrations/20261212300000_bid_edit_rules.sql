-- A bid is the member's own commitment: raise it, lower it, cancel it, as often
-- as they like, all day. What they may never do is rewrite one that already
-- counted (owner, 2026-12-12).
--
-- `place_bid` was already an upsert, so raising and lowering worked — but it
-- also silently turned a **completed** bid back into an active one. A member
-- could read 5 pages, complete the bid (points, pointer, finish time), then
-- re-bid 15 and complete again: the day's numbers are derived from the bid row,
-- so the row stopped describing what was read. Same for lowering a completed
-- bid after the fact. That is the loophole.
--
-- The honest way to change a bid that already counts is `undo_wird`: it removes
-- the day's completion, returns the bid to `active`, and recomputes the day —
-- so the member edits and finishes again, and the ledger never disagrees with
-- the facts.
--
-- Everything else stays as it was: one bid per assignment/day (so the points,
-- the `friend_bid` notice and the pointer all keep a single source), the pages
-- clamped to what the khatmah still holds, and the release-time commit only.

create or replace function public.place_bid(p_assignment uuid, p_extra_pages integer)
returns bids
language plpgsql
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  remaining integer;
  extra integer;
  bidder text;
  prior_bids integer;
  members integer;
  push boolean;
  b public.bids;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.assignment_date <> today then
    raise exception 'not_today' using errcode = 'P0001';
  end if;

  -- A bid that already counts is a fact. Editing it would rewrite what was
  -- read; `undo_wird` is the way back.
  select * into b
  from public.bids
  where assignment_id = a.id
  for update;
  if b.id is not null and b.status = 'completed' then
    raise exception 'bid_already_completed' using errcode = 'P0001';
  end if;

  -- No `already_finished` guard here: bidding is future reading, not days off,
  -- and a member who has already read today's pages can still commit to extra
  -- ones. Completing the bid still requires the wird finished (`complete_bid`
  -- says `finish_wird_first`), which is the direction that makes sense.

  -- Never past the end of the khatmah (§16.20).
  remaining := 604 - a.end_page;
  if remaining < 1 then
    raise exception 'khatmah_complete' using errcode = 'P0001';
  end if;

  extra := least(greatest(coalesce(p_extra_pages, 0), 1), remaining);
  if extra < 1 then
    raise exception 'invalid_extra_pages' using errcode = '22023';
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, completed_at, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, extra,
    a.end_page + 1, a.end_page + extra, 'active', null, now()
  )
  on conflict (assignment_id) do update
    set extra_pages = excluded.extra_pages,
        bid_start_page = excluded.bid_start_page,
        bid_end_page = excluded.bid_end_page,
        status = 'active',
        completed_at = null,
        updated_at = now()
  returning * into b;

  select display_name into bidder from public.profiles where id = me;

  -- How many other members have already bid today: the bid's ordinal. Reading
  -- it before the notice is written is what makes "the first three today" mean
  -- what it says, and the dedupe key still guarantees one notice per bidder per
  -- day, however many times they change the number.
  select count(*) into prior_bids
  from public.bids o
  where o.group_id = a.group_id
    and o.day = a.assignment_date
    and o.user_id <> me;

  select g.member_count into members from public.groups g where g.id = a.group_id;
  push := public.push_allowed(a.group_id, 'friend_bid', prior_bids);

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id, a.group_id, 'friend_bid',
    'friend_bid:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object('name', bidder, 'extra_pages', b.extra_pages),
    push
  from public.group_members m
  where m.group_id = a.group_id and m.user_id <> me and not m.is_banned
    and public.notification_allowed(m.user_id, 'friend_bid')
  on conflict (dedupe_key) do nothing;

  return b;
end;
$function$;

-- Undoing the wird now also takes back the bid's completion, so a member who
-- completed a bid by mistake can edit it (the day is recomputed, so the ledger,
-- the pointer's next step and the boards all follow).
create or replace function public.undo_wird(p_assignment uuid)
returns daily_assignments
language plpgsql
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
  reverted integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;

  if (now() at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'undo_after_midnight' using errcode = 'P0001';
  end if;

  delete from public.completions
    where assignment_id = a.id and user_id = me;

  update public.bids
    set status = 'active', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed';
  get diagnostics reverted = row_count;

  if reverted > 0 then
    perform public.recompute_day_points(a.group_id, a.assignment_date);
  end if;

  select * into a from public.daily_assignments where id = a.id;
  return a;
end;
$function$;