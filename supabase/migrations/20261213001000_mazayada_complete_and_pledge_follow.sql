-- Two things the session model needs, and one hole it would otherwise leave.
--
-- **1. A pledge follows the reading.** The sheet's commitment (`place_bid`) can
-- be open when the member goes on to read in the reader and records a measured
-- session — the wird's completion card offers «مزايدة» while a bid is already
-- pledged. Those pages are in the pledge's range, so confirming the pledge
-- afterwards would count them a second time. The measured session therefore
-- shrinks the member's open pledge past what was read: the pages it just
-- recorded are no longer pledged, and a pledge the reading has overtaken is
-- finished by it (the measured row is the record of those pages). One page is
-- never pledged twice, and never counted twice.
--
-- **2. «أنهيت مزايدتي» is a day, not a row.** With several sessions a day, the
-- confirm step has to answer "everything I have open today" in one call —
-- otherwise a press confirms one session, the card still shows work left, and
-- the celebration claims more than was confirmed. `complete_mazayada` is
-- idempotent (a second call has nothing to do) and advances the member's pointer
-- to the furthest pledge it confirmed.
--
-- `complete_bid(uuid)` stays exactly as it was: the released app calls it, and
-- it keeps working (it confirms the one session it names).

create or replace function public.record_mazayada_session(
  p_assignment uuid,
  p_pages integer[],
  p_started_at timestamptz,
  p_idempotency_key text
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $function$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  day_start timestamptz := ((now() at time zone 'Asia/Damascus')::date
    at time zone 'Asia/Damascus');
  a public.daily_assignments;
  m public.group_members;
  existing public.bids;
  floor_page integer;
  counted integer[];
  n integer;
  started timestamptz;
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
  if a.status <> 'completed' then
    -- A mazayada is extra reading *after* the day's wird (§10.3).
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  -- A replay of the same session is a read, never a second record. The
  -- assignment row is locked above, so two calls for the same member and day
  -- serialize here.
  if p_idempotency_key is not null then
    select * into existing
    from public.bids
    where assignment_id = a.id
      and user_id = me
      and idempotency_key = p_idempotency_key;
    if existing.id is not null then
      return existing;
    end if;
  end if;

  select * into m
  from public.group_members
  where group_id = a.group_id and user_id = me;
  floor_page := greatest(a.end_page, coalesce(m.personal_page_pointer, a.end_page));

  -- The pages that are genuinely new: above the pointer, and real pages.
  select array_agg(p order by p) into counted
  from (
    select distinct p
    from unnest(coalesce(p_pages, '{}'::integer[])) as p
    where p > floor_page and p between 1 and 604
  ) new_pages;
  n := coalesce(array_length(counted, 1), 0);
  if n < 1 then
    -- Nothing was read beyond what is already counted. Not an error to shout
    -- about: the session simply has no record to make.
    raise exception 'nothing_new' using errcode = 'P0001';
  end if;

  -- The member's own open pledge shrinks past the pages just read (see the
  -- header): `extra_pages` and the window are all read from the row's old
  -- values, so the check constraints see one valid state.
  update public.bids
    set extra_pages = greatest(1, bid_end_page - counted[n]),
        bid_start_page = least(counted[n] + 1, 604),
        bid_end_page = least(greatest(counted[n] + 1, bid_end_page), 604),
        status = case
          when bid_end_page <= counted[n] then 'cancelled'
          else 'active'
        end,
        updated_at = now()
    where assignment_id = a.id
      and status = 'active'
      and bid_start_page <= counted[n];

  started := coalesce(p_started_at, now());
  if started < day_start then
    started := day_start;
  end if;
  if started > now() then
    started := now();
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, started_at, completed_at,
    idempotency_key, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, n,
    counted[1], counted[n], 'completed', started, now(),
    p_idempotency_key, now()
  )
  returning * into b;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, counted[n])
    where group_id = a.group_id and user_id = me;

  perform public.recompute_day_points(a.group_id, a.assignment_date);
  perform public.enqueue_friend_bid(a.id, n);
  return b;
end;
$function$;

comment on function public.record_mazayada_session(uuid, integer[], timestamptz, text) is
  'Records one measured mazayada session: the pages the reader showed, filtered to what is new (above the member''s own pointer), stored as one completed row on the Damascus day, shrinking any open pledge past what was read. Idempotent per (assignment, member, key).';

revoke all on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  from public, anon;
grant execute on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  to authenticated;

-- "I read my extra pages" — every session still open today, confirmed at once.
create or replace function public.complete_mazayada(p_assignment uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  open_count integer;
  furthest integer;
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
  if a.status <> 'completed' then
    -- The wird comes first; a bid without it has no value (§10.3).
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  select count(*), max(bid_end_page) into open_count, furthest
  from public.bids
  where assignment_id = a.id and status = 'active';

  if coalesce(open_count, 0) = 0 then
    return 0;
  end if;

  update public.bids
    set status = 'completed', completed_at = now(), updated_at = now()
    where assignment_id = a.id and status = 'active';

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, furthest)
    where group_id = a.group_id and user_id = me;

  perform public.recompute_day_points(a.group_id, a.assignment_date);
  return open_count;
end;
$function$;

comment on function public.complete_mazayada(uuid) is
  'Confirms every mazayada session still open on the caller''s assignment (the «أنهيت مزايدتي» step): they become facts together, the pointer moves past the furthest, and the day is recomputed. Idempotent — a second call has nothing to confirm.';

revoke all on function public.complete_mazayada(uuid) from public, anon;
grant execute on function public.complete_mazayada(uuid) to authenticated;
