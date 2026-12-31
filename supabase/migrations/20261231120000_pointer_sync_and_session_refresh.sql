-- 2026-12-31 — pointer consistency and late-session refresh.
--
-- complete_wird/complete_bid advance the account pointer too (not only the
-- group membership pointer), and a late offline measured mazayada on a past day
-- refreshes today's pending assignment when its pointer moved.

create or replace function public.on_completion_inserted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
begin
  select * into a from public.daily_assignments where id = new.assignment_id;
  if a.id is null then
    return new;
  end if;

  update public.daily_assignments
    set status = 'completed',
        completed_at = coalesce(completed_at, new.completed_at_server)
    where id = a.id
      and status not in ('completed', 'frozen');

  if found then
    update public.group_members
      set personal_page_pointer = greatest(personal_page_pointer, a.end_page)
      where group_id = a.group_id and user_id = a.user_id;
    perform public.ensure_user_progress(a.user_id);
    update public.user_progress
      set page_pointer = greatest(page_pointer, a.end_page),
          updated_at = now()
      where user_id = a.user_id;

    perform public.credit_assignment_pages(a.id);
    perform public.recompute_streaks(a.group_id);
    perform public.enqueue_friend_finished(a.id);
    perform public.recompute_day_points(a.group_id, a.assignment_date);
  end if;

  return new;
end;
$fn$;

revoke all on function public.on_completion_inserted()
  from public, anon, authenticated;

create or replace function public.complete_bid(p_bid uuid)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  b public.bids;
  a public.daily_assignments;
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
    return b;
  end if;
  if b.status <> 'active' then
    raise exception 'bid_not_active' using errcode = 'P0001';
  end if;
  if b.day <> today then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  select * into a from public.daily_assignments where id = b.assignment_id;
  if a.status <> 'completed' then
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  update public.bids
    set status = 'completed', completed_at = now(), updated_at = now()
    where id = b.id
    returning * into b;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, b.bid_end_page)
    where group_id = b.group_id and user_id = me;
  perform public.ensure_user_progress(me);
  update public.user_progress
    set page_pointer = greatest(page_pointer, b.bid_end_page),
        updated_at = now()
    where user_id = me;

  perform public.credit_bid_pages(b.id);
  perform public.recompute_day_points(b.group_id, b.day);

  return b;
end;
$fn$;

revoke all on function public.complete_bid(uuid) from public, anon;
grant execute on function public.complete_bid(uuid) to authenticated;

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
  if a.assignment_date < today then
    perform public.refresh_today_assignments(a.group_id);
  end if;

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
