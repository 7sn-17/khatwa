-- 2026-12-31 — full offline mode: delayed actions apply on their real day.
--
-- A member offline may finish the wird, undo it, bid/change/cancel, confirm or
-- record a mazayada session, read pages and complete adhkar. When the queue
-- syncs later (even after midnight or several days), the server validates the
-- client timestamp (never future, bounded offline window), applies the action
-- to its own assignment day, repairs a frozen/missed day with its absent
-- penalty/freeze, credits pages/points/streak on that day, and refreshes
-- today's pending assignment when the pointer moved.

create or replace function public.offline_client_time(p_client_time timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  n timestamptz := now();
begin
  if p_client_time is null then
    return n;
  end if;
  if p_client_time > n + interval '15 minutes' then
    raise exception 'invalid_client_time' using errcode = '22023';
  end if;
  return least(p_client_time, n);
end;
$fn$;

revoke all on function public.offline_client_time(timestamptz)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Late offline completion: up to 7 days, real day/time, repairs midnight state
-- ---------------------------------------------------------------------------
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
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  effective timestamptz;
  inserted integer;
  late_offline boolean := false;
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

  effective := public.offline_client_time(p_client_time);
  if a.assignment_date < today - 7 then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;
  if p_client_time is null and a.assignment_date <> today then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;
  if (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;
  late_offline := p_client_time is not null and a.assignment_date < today;

  if a.status = 'frozen' and not late_offline then
    raise exception 'day_frozen' using errcode = 'P0001';
  end if;

  if a.status = 'frozen' then
    -- Midnight had consumed a freeze for this day before the offline finish
    -- arrived. Return the freeze and put the day back to pending so the
    -- completion trigger can mark it completed and clear the absence penalty.
    update public.user_progress
      set freeze_available = freeze_available + 1,
          updated_at = now()
      where user_id = me;
    update public.daily_assignments
      set status = 'pending', completed_at = null
      where id = a.id and status = 'frozen';
    perform public.clear_absence_penalty(me, a.assignment_date);
    delete from public.notifications_log
      where user_id = me and type = 'freeze_used'
        and day = a.assignment_date;
  end if;

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server,
    completed_at_client
  )
  values (a.id, me, p_idempotency_key, effective, p_client_time)
  on conflict (assignment_id) do nothing;
  get diagnostics inserted = row_count;

  select * into a from public.daily_assignments where id = a.id;

  -- A late offline finish on a day that had already been settled clears its
  -- absence penalty and the group day is re-finalized from the real facts.
  if inserted > 0 then
    perform public.clear_absence_penalty(me, a.assignment_date);
    if a.assignment_date < today then
      perform public.refresh_today_assignments(a.group_id);
    end if;
  end if;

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
    if a.assignment_date < today then
      perform public.snapshot_ranking_places(a.assignment_date);
    end if;
  end if;

  return a;
end;
$fn$;

comment on function public.complete_wird(uuid, text, timestamptz) is
  'Marks the caller''s own assignment finished. Online: today only, frozen refused. Offline-synced (client time): up to 7 days old on its own assignment day, restoring a freeze/absent penalty consumed at midnight and re-finalizing that day.';

-- ---------------------------------------------------------------------------
-- Undo: online today only; offline sync applies to its own real day (7 days)
-- ---------------------------------------------------------------------------
drop function if exists public.undo_wird(uuid);

create or replace function public.undo_wird(
  p_assignment uuid,
  p_client_time timestamp with time zone default null
)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  effective timestamptz;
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

  if p_client_time is null then
    if today <> a.assignment_date then
      raise exception 'undo_after_midnight' using errcode = 'P0001';
    end if;
  else
    effective := public.offline_client_time(p_client_time);
    if a.assignment_date < today - 7
       or (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
      raise exception 'undo_after_midnight' using errcode = 'P0001';
    end if;
  end if;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is not null;

  delete from public.completions
    where assignment_id = a.id and user_id = me;

  update public.bids
    set status = 'active', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is null;

  select * into a from public.daily_assignments where id = a.id;

  if a.assignment_date < today then
    perform public.refresh_today_assignments(a.group_id);
    if exists (
      select 1 from public.group_day_results r
      where r.group_id = a.group_id and r.day = a.assignment_date
    ) then
      perform public.finalize_group_day(a.group_id, a.assignment_date, false);
    end if;
    perform public.recompute_streaks(a.group_id);
    perform public.snapshot_ranking_places(a.assignment_date);
  end if;

  return a;
end;
$fn$;

revoke all on function public.undo_wird(uuid, timestamptz) from public, anon;
grant execute on function public.undo_wird(uuid, timestamptz) to authenticated;

-- ---------------------------------------------------------------------------
-- Cancel bid: time-aware, idempotent
-- ---------------------------------------------------------------------------
drop function if exists public.cancel_bid(uuid);

create or replace function public.cancel_bid(
  p_bid uuid,
  p_client_time timestamp with time zone default null
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  effective timestamptz;
  b public.bids;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into b
  from public.bids
  where id = p_bid and user_id = me
  for update;
  if b.id is null then
    raise exception 'not_your_bid' using errcode = '42501';
  end if;
  if b.status = 'completed' then
    raise exception 'undo_wird_first' using errcode = 'P0001';
  end if;
  if b.status = 'cancelled' then
    return b;
  end if;
  if p_client_time is null then
    if b.day <> today then
      raise exception 'wrong_day' using errcode = 'P0001';
    end if;
  else
    effective := public.offline_client_time(p_client_time);
    if b.day < today - 7
       or (effective at time zone 'Asia/Damascus')::date <> b.day then
      raise exception 'wrong_day' using errcode = 'P0001';
    end if;
  end if;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where id = b.id
    returning * into b;
  return b;
end;
$fn$;

revoke all on function public.cancel_bid(uuid, timestamptz) from public, anon;
grant execute on function public.cancel_bid(uuid, timestamptz) to authenticated;

-- ---------------------------------------------------------------------------
-- Time-aware offline-capable actions
-- ---------------------------------------------------------------------------
drop function if exists public.place_bid(uuid, integer);

create or replace function public.place_bid(
  p_assignment uuid,
  p_extra_pages integer,
  p_client_time timestamp with time zone default null
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  m public.group_members;
  floor_page integer;
  remaining integer;
  extra integer;
  old_extra integer;
  had_prior boolean := false;
  b public.bids;
  effective timestamptz := now();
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
  if p_client_time is null then
    if a.assignment_date <> today then
      raise exception 'not_today' using errcode = 'P0001';
    end if;
  else
    effective := public.offline_client_time(p_client_time);
    if a.assignment_date < today - 7
       or (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
      raise exception 'not_today' using errcode = 'P0001';
    end if;
  end if;

  select * into m
  from public.group_members
  where group_id = a.group_id and user_id = me;

  floor_page := greatest(a.end_page, coalesce(m.personal_page_pointer, a.end_page));
  remaining := 604 - floor_page;
  if remaining < 1 then
    raise exception 'khatmah_complete' using errcode = 'P0001';
  end if;

  select * into b
  from public.bids
  where assignment_id = a.id and status = 'active'
  order by created_at desc
  limit 1
  for update;

  if b.id is not null then
    old_extra := b.extra_pages;
    extra := least(
      greatest(coalesce(p_extra_pages, 0), 1),
      604 - b.bid_start_page + 1
    );
    if extra = old_extra then
      return b;
    end if;
    update public.bids
      set extra_pages = extra,
          bid_end_page = b.bid_start_page + extra - 1,
          notice_seq = b.notice_seq + case when extra > old_extra then 1 else 0 end,
          updated_at = now()
      where id = b.id
      returning * into b;
    if extra > old_extra then
      perform public.enqueue_friend_bid(
        a.id,
        extra - old_extra,
        true,
        b.id::text || ':' || b.notice_seq::text
      );
    end if;
    return b;
  end if;

  select exists (
    select 1 from public.bids x
    where x.assignment_id = a.id and x.status = 'completed'
  ) into had_prior;

  extra := least(greatest(coalesce(p_extra_pages, 0), 1), remaining);
  if extra < 1 then
    raise exception 'invalid_extra_pages' using errcode = '22023';
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, started_at, completed_at,
    notice_seq, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, extra,
    floor_page + 1, floor_page + extra, 'active', effective, null,
    1, now()
  )
  returning * into b;

  perform public.enqueue_friend_bid(
    a.id,
    extra,
    had_prior,
    b.id::text || ':' || b.notice_seq::text
  );
  return b;
end;
$fn$;

revoke all on function public.place_bid(uuid, integer, timestamptz) from public, anon;
grant execute on function public.place_bid(uuid, integer, timestamptz) to authenticated;

drop function if exists public.complete_mazayada(uuid);

create or replace function public.complete_mazayada(
  p_assignment uuid,
  p_client_time timestamp with time zone default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  open_count integer;
  furthest integer;
  r record;
  effective timestamptz := now();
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
  if p_client_time is null then
    if a.assignment_date <> today then
      raise exception 'not_today' using errcode = 'P0001';
    end if;
  else
    effective := public.offline_client_time(p_client_time);
    if a.assignment_date < today - 7
       or (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
      raise exception 'not_today' using errcode = 'P0001';
    end if;
  end if;
  if a.status <> 'completed' then
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  select count(*), max(bid_end_page) into open_count, furthest
  from public.bids
  where assignment_id = a.id and status = 'active';

  if coalesce(open_count, 0) = 0 then
    return 0;
  end if;

  for r in
    update public.bids
      set status = 'completed', completed_at = effective, updated_at = now()
      where assignment_id = a.id and status = 'active'
      returning id
  loop
    perform public.credit_bid_pages(r.id);
  end loop;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, furthest)
    where group_id = a.group_id and user_id = me;
  insert into public.user_progress (user_id, page_pointer, updated_at)
  values (me, furthest, now())
  on conflict (user_id) do update
    set page_pointer = greatest(public.user_progress.page_pointer, furthest),
        updated_at = now();

  perform public.recompute_day_points(a.group_id, a.assignment_date);
  if a.assignment_date < today then
    perform public.refresh_today_assignments(a.group_id);
  end if;
  return open_count;
end;
$fn$;

revoke all on function public.complete_mazayada(uuid, timestamptz) from public, anon;
grant execute on function public.complete_mazayada(uuid, timestamptz) to authenticated;

create or replace function public.record_mazayada_session(
  p_assignment uuid,
  p_pages integer[],
  p_started_at timestamp with time zone,
  p_idempotency_key text
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  day_start timestamptz;
  a public.daily_assignments;
  m public.group_members;
  up public.user_progress;
  existing public.bids;
  floor_page integer;
  counted integer[];
  n integer;
  started timestamptz;
  b public.bids;
  active_rec record;
  prior_active_end integer := 0;
  had_active boolean := false;
  had_completed boolean := false;
  notify_pages integer := 0;
  notify_addition boolean := false;
  notify_key text;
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
  if a.assignment_date < today - 7 then
    raise exception 'not_today' using errcode = 'P0001';
  end if;
  started := public.offline_client_time(p_started_at);
  day_start := a.assignment_date at time zone 'Asia/Damascus';
  if (started at time zone 'Asia/Damascus')::date <> a.assignment_date then
    -- Old clients may send a timestamp before today's midnight; on today's
    -- assignment it is clamped to the day start as before. An offline session
    -- for a past day must carry that day's own timestamp.
    if a.assignment_date = today and started < day_start then
      started := day_start;
    else
      raise exception 'not_today' using errcode = 'P0001';
    end if;
  end if;
  if a.status <> 'completed' then
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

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
  up := public.ensure_user_progress(me);

  -- Completed sessions (measured rows and confirmed pledges) already own the
  -- pages up to their furthest end. Live progress may already have credited a
  -- page from this session, so the pointer itself must not exclude it.
  select greatest(
    a.end_page,
    coalesce((
      select max(xb.bid_end_page)
      from public.bids xb
      where xb.assignment_id = a.id and xb.status = 'completed'
    ), a.end_page)
  ) into floor_page;

  select array_agg(p order by p) into counted
  from (
    select distinct p
    from unnest(coalesce(p_pages, '{}'::integer[])) as p
    where p > floor_page and p between 1 and 604
  ) new_pages;
  n := coalesce(array_length(counted, 1), 0);
  if n < 1 then
    raise exception 'nothing_new' using errcode = 'P0001';
  end if;

  -- Existing open pledges: shrink past what was just read, cancel if overtaken.
  select exists (
    select 1 from public.bids xb
    where xb.assignment_id = a.id and xb.status = 'active'
  ) into had_active;
  if had_active then
    select max(xb.bid_end_page) into prior_active_end
    from public.bids xb
    where xb.assignment_id = a.id and xb.status = 'active';
  end if;

  for active_rec in
    select * from public.bids xb
    where xb.assignment_id = a.id and xb.status = 'active'
    order by xb.created_at
    for update
  loop
    if active_rec.bid_start_page <= counted[n] then
      if active_rec.bid_end_page <= counted[n] then
        update public.bids
          set status = 'cancelled', completed_at = null, updated_at = now()
          where id = active_rec.id;
      else
        update public.bids
          set bid_start_page = counted[n] + 1,
              extra_pages = active_rec.bid_end_page - counted[n],
              updated_at = now()
          where id = active_rec.id;
      end if;
    end if;
  end loop;

  if started < day_start then
    started := day_start;
  end if;

  select exists (
    select 1 from public.bids xb
    where xb.assignment_id = a.id and xb.status = 'completed'
  ) into had_completed;

  -- A measured session inside an already-notified open pledge adds no new
  -- announcement. Pages beyond that pledge (or a session with no pledge) do.
  if had_active then
    if counted[n] > coalesce(prior_active_end, 0) then
      notify_pages := counted[n] - coalesce(prior_active_end, 0);
      notify_addition := true;
    end if;
  else
    notify_pages := n;
    notify_addition := had_completed;
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, started_at, completed_at,
    idempotency_key, notice_seq, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, n,
    counted[1], counted[n], 'completed', started, now(),
    p_idempotency_key, case when notify_pages > 0 then 1 else 0 end, now()
  )
  returning * into b;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, counted[n])
    where group_id = a.group_id and user_id = me;
  update public.user_progress
    set page_pointer = greatest(page_pointer, counted[n]),
        updated_at = now()
    where user_id = me;

  insert into public.page_credits (
    user_id, cycle_id, page, day, group_id, credited_at
  )
  select me, up.cycle_id, p, a.assignment_date, a.group_id, b.completed_at
  from unnest(counted) as p
  where p between 1 and 604
  on conflict (user_id, cycle_id, page) do nothing;

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, cycle_id,
    is_live
  )
  select
    me, a.assignment_date, p, a.group_id, started, b.completed_at,
    up.cycle_id, false
  from unnest(counted) as p
  where p between 1 and 604
  on conflict (user_id, day, page, cycle_id) do update
    set is_live = false;

  perform public.recompute_day_points(a.group_id, a.assignment_date);

  if notify_pages > 0 then
    notify_key := b.id::text || ':' || b.notice_seq::text;
    perform public.enqueue_friend_bid(
      a.id, notify_pages, notify_addition, notify_key
    );
  end if;
  return b;
end;
$fn$;

revoke all on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  from public, anon;
grant execute on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  to authenticated;

create or replace function public.record_reading_page(
  p_assignment uuid,
  p_page integer,
  p_seen_at timestamp with time zone default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  up public.user_progress;
  v_seen timestamptz := public.offline_client_time(p_seen_at);
  claimed integer := 0;
  inserted integer := 0;
  changed boolean := false;
  floor_page integer;
  next_pointer integer;
  next_start integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_page is null or p_page not between 1 and 604 then
    raise exception 'invalid_page' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.status not in ('pending', 'completed', 'missed', 'frozen') then
    return false;
  end if;
  if a.assignment_date > today or a.assignment_date < today - 7 then
    return false;
  end if;
  if (v_seen at time zone 'Asia/Damascus')::date <> a.assignment_date then
    return false;
  end if;

  up := public.ensure_user_progress(me);
  floor_page := least(a.start_page,
                      coalesce(a.start_pointer + 1, a.start_page));

  -- One credit per page per reading cycle: claim the credit first so a page
  -- already credited in this cycle (another day, group, trusted finish or
  -- re-sync) never gets a second page_reads row today.
  insert into public.page_credits (
    user_id, cycle_id, page, day, group_id, credited_at
  )
  values (
    me, up.cycle_id, p_page, a.assignment_date, a.group_id, now()
  )
  on conflict (user_id, cycle_id, page) do nothing;
  get diagnostics claimed = row_count;

  if claimed > 0 then
    insert into public.page_reads (
      user_id, day, page, group_id, first_shown_at, counted_at, is_live,
      cycle_id
    )
    values (
      me, a.assignment_date, p_page, a.group_id, v_seen, now(), true,
      up.cycle_id
    )
    on conflict (user_id, day, page, cycle_id) do update
      set is_live = true
      where public.page_reads.is_live = false;
    get diagnostics inserted = row_count;
  end if;

  -- The furthest legitimately reached page only ever moves forward.
  next_pointer := greatest(up.page_pointer, p_page);
  if next_pointer > up.page_pointer then
    update public.group_members
       set personal_page_pointer = greatest(personal_page_pointer, p_page)
     where group_id = a.group_id and user_id = me;
    update public.user_progress
       set page_pointer = greatest(page_pointer, p_page),
           updated_at = now()
     where user_id = me;
    changed := true;
  end if;

  -- The displayed backlog start follows the reader's current page both ways;
  -- newest shown page wins (offline/out-of-order sync cannot resurrect an
  -- older page over a newer one). Reading past the end only advances the
  -- pointer (bidding territory) and never stretches the assignment range.
  if a.status = 'pending' and p_page <= a.end_page
     and (a.current_page_at is null or v_seen >= a.current_page_at) then
    next_start := greatest(p_page, floor_page);
    if a.current_page is distinct from p_page
       or a.start_page is distinct from next_start
       or a.current_page_at is null then
      update public.daily_assignments
         set current_page = p_page,
             current_page_at = v_seen,
             start_page = next_start
       where id = a.id and status = 'pending';
      changed := true;
    end if;
  end if;

  if inserted > 0 or changed then
    perform public.recompute_day_points(a.group_id, a.assignment_date);
    if a.assignment_date < today then
      perform public.refresh_today_assignments(a.group_id);
    end if;
  end if;
  return inserted > 0 or changed;
end;
$fn$;

revoke all on function public.record_reading_page(uuid, integer, timestamptz)
  from public, anon;
grant execute on function public.record_reading_page(uuid, integer, timestamptz)
  to authenticated;

create or replace function public.record_adhkar_item(
  p_category text,
  p_item_id text,
  p_repeat integer,
  p_total_items integer,
  p_started_at timestamptz,
  p_completed_at timestamptz default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  started_at timestamptz := p_started_at;
  completed_at timestamptz := coalesce(p_completed_at, now());
  v_day date;
  v_done integer;
  v_total integer;
  v_expected integer;
  inserted integer := 0;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_category is null or p_category not in (
    'morning', 'evening', 'sleep', 'after_prayer', 'waking', 'duas'
  ) then
    raise exception 'invalid_category' using errcode = '22023';
  end if;
  if p_item_id is null or char_length(btrim(p_item_id)) not between 1 and 120 then
    raise exception 'invalid_item' using errcode = '22023';
  end if;
  if p_repeat is null or p_repeat not between 1 and 200 then
    raise exception 'invalid_repeat' using errcode = '22023';
  end if;
  if p_total_items is null or p_total_items not between 1 and 200 then
    raise exception 'invalid_total' using errcode = '22023';
  end if;

  completed_at := public.offline_client_time(p_completed_at);
  if completed_at < now() - interval '7 days' then
    raise exception 'too_old' using errcode = 'P0001';
  end if;
  if started_at is null or started_at > completed_at then
    started_at := completed_at;
  end if;
  -- A client-supplied start older than the offline window cannot be used to
  -- defeat the human-speed check.
  if started_at < completed_at - interval '7 days' then
    started_at := completed_at;
  end if;

  if p_repeat > 1
     and completed_at - started_at < ((p_repeat - 1) * interval '250 milliseconds') then
    raise exception 'too_fast' using errcode = 'P0001';
  end if;

  v_expected := public.adhkar_category_total(p_category);
  v_total := coalesce(v_expected, p_total_items);
  v_day := (completed_at at time zone 'Asia/Damascus')::date;

  insert into public.adhkar_item_completions (
    user_id, day, category, item_id, repeat_count, total_items,
    started_at, completed_at
  )
  values (
    me, v_day, p_category, btrim(p_item_id), p_repeat, v_total,
    started_at, completed_at
  )
  on conflict (user_id, day, category, item_id) do nothing;
  get diagnostics inserted = row_count;

  if inserted > 0
     and p_category in ('morning', 'evening', 'sleep', 'after_prayer') then
    select count(*)::int, max(c.total_items)::int
      into v_done, v_total
    from public.adhkar_item_completions c
    where c.user_id = me and c.day = v_day and c.category = p_category;
    if v_done = v_total or v_done = ((v_total + 1) / 2) then
      perform public.recompute_user_day(me, v_day);
      -- A late offline adhkar completion for yesterday changes yesterday's
      -- final places; refresh its snapshot for today's movement arrows.
      if v_day < (now() at time zone 'Asia/Damascus')::date then
        perform public.snapshot_ranking_places(v_day);
      end if;
    end if;
  end if;
  return inserted > 0;
end;
$fn$;

revoke all on function public.record_adhkar_item(text, text, integer, integer, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.record_adhkar_item(text, text, integer, integer, timestamptz, timestamptz)
  to authenticated;
