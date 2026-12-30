-- 2026-12-31 — Mazayada, page dwell, notifications and admin adjustment audit.
--
--  * Mazayada points are uncapped (one point for every extra page; the pages
--    board is uncapped too). The 30-page/60-page daily ceilings are removed.
--  * Live reading session handling accepts pages already credited live (the
--    reader records after 25s), marks them non-live for session undo, updates
--    the account pointer, and notifies only real increases/new sessions.
--  * Notifications distinguish first bid from an increase/new session and
--    dedupe retries/replays.
--  * Undo keeps live pages while dropping completion/session credits.
--  * Admin adjustment: optional reason, explicit reading position, safe
--    corrections that preserve points/streak/reading history, and returned
--    before/after values for the confirmation UI.

alter table public.bids
  add column if not exists notice_seq integer not null default 0;

-- ---------------------------------------------------------------------------
-- 1. Mazayada notices: first bid, increase, new session; no decrease notice
-- ---------------------------------------------------------------------------
drop function if exists public.enqueue_friend_bid(uuid, integer);

create or replace function public.enqueue_friend_bid(
  p_assignment uuid,
  p_pages integer,
  p_addition boolean default false,
  p_event_key text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  bidder text;
  prior_bids integer;
  push boolean;
begin
  select * into a
  from public.daily_assignments
  where id = p_assignment;
  if a.id is null then
    return;
  end if;

  select p.display_name into bidder
  from public.profiles p where p.id = a.user_id;

  select count(*) into prior_bids
  from public.bids o
  where o.group_id = a.group_id
    and o.day = a.assignment_date
    and o.user_id <> a.user_id
    and o.status in ('active', 'completed');

  push := public.push_allowed(a.group_id, 'friend_bid', prior_bids);

  -- The recipient is part of the key; build it in the SELECT below.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id, a.group_id, 'friend_bid',
    'friend_bid:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':' || m.user_id
      || case
           when p_event_key is not null
             then ':e:' || p_event_key
           else ''
         end,
    a.assignment_date,
    jsonb_build_object(
      'name', bidder,
      'extra_pages', p_pages,
      'is_addition', p_addition
    ),
    push
  from public.group_members m
  where m.group_id = a.group_id and m.user_id <> a.user_id and not m.is_banned
    and public.notification_allowed(m.user_id, 'friend_bid')
  on conflict (dedupe_key) do nothing;
end;
$fn$;

revoke all on function public.enqueue_friend_bid(uuid, integer, boolean, text)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. place_bid: check changes, notify increase/new session, no decrease notice
-- ---------------------------------------------------------------------------
create or replace function public.place_bid(p_assignment uuid, p_extra_pages integer)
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
    floor_page + 1, floor_page + extra, 'active', now(), null,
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

comment on function public.place_bid(uuid, integer) is
  'The sheet''s commitment: opens the next mazayada session after the pointer or reshapes the open one. A first bid notifies its pages, an increase notifies only the added amount, a new session after a completed one notifies as an increase; decreases/cancels send nothing.';

-- ---------------------------------------------------------------------------
-- 3. complete_mazayada: account pointer moves with the group pointer
-- ---------------------------------------------------------------------------
create or replace function public.complete_mazayada(p_assignment uuid)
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
      set status = 'completed', completed_at = now(), updated_at = now()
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
  return open_count;
end;
$fn$;

comment on function public.complete_mazayada(uuid) is
  'Confirms every open mazayada on the caller''s assignment: they become facts, their pages are credited, the personal pointer moves past the furthest, and the day is recomputed. Idempotent.';

-- ---------------------------------------------------------------------------
-- 4. record_mazayada_session: live-credited pages, active pledge shrink,
--    pointer sync and increase notice
-- ---------------------------------------------------------------------------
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
  day_start timestamptz := ((now() at time zone 'Asia/Damascus')::date
    at time zone 'Asia/Damascus');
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
  if a.assignment_date <> today then
    raise exception 'not_today' using errcode = 'P0001';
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

  started := coalesce(p_started_at, now());
  if started < day_start then
    started := day_start;
  end if;
  if started > now() then
    started := now();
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

comment on function public.record_mazayada_session(uuid, integer[], timestamptz, text) is
  'Records one measured mazayada session (including pages already credited live during this session), shrinks an open pledge, cancels an overtaken one, moves both pointers, recomputes the day and queues only a real increase/new-session notice. Idempotent per key.';

-- ---------------------------------------------------------------------------
-- 5. Undo: keep live pages, drop completion/session credits, restore pointer
-- ---------------------------------------------------------------------------
create or replace function public.on_completion_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  up public.user_progress;
  live_max integer := 0;
  base_pointer integer := 0;
  current_pointer integer := 0;
begin
  select * into a from public.daily_assignments where id = old.assignment_id;
  if a.id is null then
    return old;
  end if;

  update public.daily_assignments
    set status = 'pending', completed_at = null
    where id = a.id and status = 'completed';

  update public.bids
    set status = 'active', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is null;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is not null;

  up := public.ensure_user_progress(a.user_id);

  -- Drop the credit claims of completion/session pages (non-live), keeping
  -- the page_reads history rows; the live pages keep their credits and counts.
  delete from public.page_credits pc
  using public.page_reads pr
  where pc.user_id = a.user_id
    and pc.cycle_id = up.cycle_id
    and pr.user_id = pc.user_id
    and pr.cycle_id = pc.cycle_id
    and pr.page = pc.page
    and pr.day = a.assignment_date
    and not pr.is_live;

  select coalesce(max(pr.page), 0) into live_max
  from public.page_reads pr
  where pr.user_id = a.user_id
    and pr.cycle_id = up.cycle_id
    and pr.is_live;

  select coalesce(m.personal_page_pointer, up.page_pointer, 0)
    into current_pointer
  from public.group_members m
  where m.group_id = a.group_id and m.user_id = a.user_id;
  current_pointer := coalesce(
    current_pointer,
    (select page_pointer from public.user_progress where user_id = a.user_id),
    0
  );
  base_pointer := greatest(
    coalesce(a.start_pointer, a.start_page - 1, 0),
    live_max
  );
  -- An undo can only move the pointer back: a lower pointer (for example
  -- after an admin reset) is never raised by deleting a completion.
  if current_pointer < base_pointer then
    base_pointer := current_pointer;
  end if;
  update public.group_members
    set personal_page_pointer = base_pointer
    where group_id = a.group_id and user_id = a.user_id;
  update public.user_progress
    set page_pointer = base_pointer, updated_at = now()
    where user_id = a.user_id;

  perform public.recompute_streaks(a.group_id);
  perform public.recompute_day_points(a.group_id, a.assignment_date);
  return old;
end;
$fn$;

create or replace function public.undo_wird(p_assignment uuid)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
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
  return a;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 6. Points/pages: every mazayada page and every counted page, no daily cap
-- ---------------------------------------------------------------------------
create or replace function public.recompute_user_day(p_user uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  wird_done boolean := false;
  frozen_only boolean := false;
  finish_at timestamptz;
  canonical_group uuid;
  finish_rank integer;
  cycle uuid;
  wird_pages_distinct integer := 0;
  billable_wird_pages integer := 0;
  extra_pages_distinct integer := 0;
  counted_pages integer := 0;
  wird_points_value integer := 0;
  extra_points_value integer := 0;
  adhkar_points_value integer := 0;
  streak_points_value integer := 0;
  reward_points_value integer := 0;
  referral_points_value integer := 0;
  daily_total integer := 0;
  total_value integer := 0;
  streak_value integer := 0;
  fajr_hour double precision;
  asr_hour double precision;
  rec record;
  cat_done integer;
  cat_total integer;
  half_at timestamptz;
  complete_at timestamptz;
  half_local time;
  complete_local time;
  morning_points integer := 0;
  evening_points integer := 0;
  extra_group_points integer := 0;
begin
  if p_user is null or p_day is null then
    return;
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select up.cycle_id into cycle
  from public.ensure_user_progress(p_user) up;

  select
    bool_or(a.status = 'completed'),
    bool_or(a.status = 'frozen'),
    min(a.completed_at) filter (where a.status = 'completed')
  into wird_done, frozen_only, finish_at
  from public.daily_assignments a
  left join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.user_id = p_user and a.assignment_date = p_day
    and (a.group_id is null or (m.user_id is not null and not m.is_banned));

  wird_done := coalesce(wird_done, false);
  frozen_only := coalesce(frozen_only, false) and not wird_done;

  select a.group_id into canonical_group
  from public.daily_assignments a
  left join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.user_id = p_user and a.assignment_date = p_day
    and (a.group_id is null or (m.user_id is not null and not m.is_banned))
  order by (a.status = 'completed') desc, a.completed_at nulls last,
           a.group_id nulls last
  limit 1;

  if not frozen_only then
    select count(distinct pr.page)
    into wird_pages_distinct
    from public.page_reads pr
    join public.daily_assignments a
      on a.user_id = pr.user_id
     and a.assignment_date = pr.day
     and pr.cycle_id = cycle
     and pr.page between
       least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       and a.end_page
     and (
       a.status = 'completed'
       or (a.status = 'pending' and pr.is_live)
     )
    left join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
    where pr.user_id = p_user
      and pr.day = p_day
      and (a.group_id is null or (m.user_id is not null and not m.is_banned));

    -- Billable pages for points: today's due portion (or the member's own
    -- next pages when ahead), never backlog/late pages. Backlog pages still
    -- count in the pages total above, but earn no page points (2026-12-28).
    select count(distinct pr.page)
    into billable_wird_pages
    from public.page_reads pr
    join public.daily_assignments a
      on a.user_id = pr.user_id
     and a.assignment_date = pr.day
     and pr.cycle_id = cycle
     and pr.page between greatest(
       coalesce(
         a.due_start_page,
         least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
       ),
       least(a.start_page, coalesce(a.start_pointer + 1, a.start_page))
     ) and a.end_page
     and (
       a.status = 'completed'
       or (a.status = 'pending' and pr.is_live)
     )
    left join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
    where pr.user_id = p_user
      and pr.day = p_day
      and (a.group_id is null or (m.user_id is not null and not m.is_banned));

    select count(*)::int
    into extra_pages_distinct
    from (
      select pr.page
      from public.page_reads pr
      join public.bids b
        on b.user_id = pr.user_id
       and b.day = pr.day
       and b.status = 'completed'
      join public.daily_assignments a
        on a.id = b.assignment_id and a.status = 'completed'
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.cycle_id = cycle
        and pr.page between b.bid_start_page and b.bid_end_page
        and not exists (
          select 1
          from public.page_reads pr2
          join public.daily_assignments a2
            on a2.user_id = pr2.user_id
           and a2.assignment_date = pr2.day
           and a2.status = 'completed'
          where pr2.user_id = p_user
            and pr2.day = p_day
            and pr2.cycle_id = cycle
            and pr2.page = pr.page
            and pr2.page between
              least(a2.start_page, coalesce(a2.start_pointer + 1, a2.start_page))
              and a2.end_page
        )
      union
      select pr.page
      from public.page_reads pr
      join public.daily_assignments a
        on a.user_id = pr.user_id
       and a.assignment_date = pr.day
       and pr.cycle_id = cycle
      where pr.user_id = p_user
        and pr.day = p_day
        and pr.is_live
        and not exists (
          select 1
          from public.daily_assignments a2
          where a2.user_id = pr.user_id
            and a2.assignment_date = pr.day
            and a2.status in ('pending', 'completed')
            and pr.page between
              least(a2.start_page, coalesce(a2.start_pointer + 1, a2.start_page))
              and a2.end_page
        )
    ) x;

    if wird_done then
      extra_points_value := extra_pages_distinct;
    end if;

    counted_pages := wird_pages_distinct + extra_pages_distinct;
    wird_points_value := least(2 * least(billable_wird_pages, 20), 40);

    if wird_done then
      select coalesce(up.personal_streak, 0)::int into streak_value
      from public.ensure_user_progress(p_user) up;
      streak_points_value := ceil(
        sqrt(greatest(streak_value, 1)::double precision)
      )::int;
    end if;

    fajr_hour := public.damascus_fajr_hour(p_day);
    asr_hour := public.damascus_asr_hour(p_day);

    for rec in
      select
        c.category,
        count(*)::int as done,
        max(c.total_items)::int as total,
        max(c.completed_at) as last_done,
        (array_agg(c.completed_at order by c.completed_at, c.item_id))[
          ((max(c.total_items) + 1) / 2)::int
        ] as half_at
      from public.adhkar_item_completions c
      where c.user_id = p_user and c.day = p_day
      group by c.category
    loop
      cat_done := rec.done;
      cat_total := rec.total;
      half_at := rec.half_at;
      complete_at := case when cat_done >= cat_total then rec.last_done end;

      if rec.category in ('morning', 'evening') then
        half_local := (half_at at time zone 'Asia/Damascus')::time;
        complete_local := case when complete_at is null then null
          else (complete_at at time zone 'Asia/Damascus')::time end;

        if rec.category = 'morning' then
          if complete_local is not null
             and extract(epoch from complete_local) >= fajr_hour * 3600
             and complete_local < time '12:00' then
            morning_points := 10;
          elsif half_local is not null
             and extract(epoch from half_local) >= fajr_hour * 3600
             and half_local < time '12:00' then
            morning_points := greatest(morning_points, 5);
          end if;
        else
          if complete_local is not null
             and extract(epoch from complete_local) >= asr_hour * 3600 then
            evening_points := 10;
          elsif half_local is not null
             and extract(epoch from half_local) >= asr_hour * 3600 then
            evening_points := greatest(evening_points, 5);
          end if;
        end if;
      elsif rec.category in ('sleep', 'after_prayer')
            and cat_done >= cat_total then
        extra_group_points := 5;
      end if;
    end loop;

    adhkar_points_value := least(
      morning_points + evening_points + extra_group_points, 25
    );
  end if;

  select coalesce(sum(w.points), 0)::int into reward_points_value
  from public.weekly_bonuses w
  where w.user_id = p_user and w.week_start + 6 = p_day;
  reward_points_value := reward_points_value + coalesce((
    select sum(k.points)::int from public.khatmah_bonuses k
    where k.user_id = p_user and k.day = p_day
  ), 0);

  select coalesce(sum(l.total_points), 0)::int into referral_points_value
  from public.points_ledger l
  where l.user_id = p_user and l.day = p_day and l.source = 'referral';

  daily_total := wird_points_value + extra_points_value
    + adhkar_points_value + streak_points_value + reward_points_value;
  total_value := daily_total + referral_points_value;

  delete from public.leaderboard_days d
  where d.user_id = p_user and d.day = p_day;

  if wird_done and canonical_group is not null then
    select count(*)::int + 1 into finish_rank
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.group_id = canonical_group
      and a.assignment_date = p_day
      and a.status = 'completed'
      and a.completed_at < coalesce(finish_at, now());

    insert into public.leaderboard_days (
      group_id, day, user_id, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, bid_pages
    )
    select
      a.group_id, p_day, p_user, counted_pages,
      wird_points_value + extra_points_value, 0, reward_points_value,
      daily_total,
      (
        select count(*)::int + 1
        from public.daily_assignments a2
        join public.group_members m2
          on m2.group_id = a2.group_id and m2.user_id = a2.user_id
         and not m2.is_banned
        where a2.group_id = a.group_id
          and a2.assignment_date = p_day
          and a2.status = 'completed'
          and a2.completed_at < coalesce(a.completed_at, now())
      ),
      a.completed_at,
      coalesce((
        select sum(b.extra_pages)::int from public.bids b
        where b.assignment_id = a.id and b.status = 'completed'
      ), 0)
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    where a.user_id = p_user and a.assignment_date = p_day
      and a.status = 'completed'
      and a.group_id = canonical_group
    limit 1
    on conflict (group_id, day, user_id) do update
      set pages_read = excluded.pages_read,
          pages_points = excluded.pages_points,
          speed_points = excluded.speed_points,
          bonus_points = excluded.bonus_points,
          total_points = excluded.total_points,
          finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at,
          bid_pages = excluded.bid_pages;
  end if;

  delete from public.points_ledger l
  where l.user_id = p_user and l.day = p_day and l.source = 'daily';

  if daily_total > 0 or counted_pages > 0 or adhkar_points_value > 0 then
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, wird_points,
      bid_points, extra_pages, adhkar_points, streak_points, reward_points,
      speed_points, bonus_points, total_points, finish_rank, finished_at,
      source
    )
    values (
      p_user, canonical_group, p_day, counted_pages,
      wird_points_value + extra_points_value, wird_points_value,
      extra_points_value, extra_pages_distinct, adhkar_points_value,
      streak_points_value, reward_points_value,
      0, reward_points_value, daily_total, finish_rank, finish_at, 'daily'
    );
  end if;

  if total_value = 0 and counted_pages = 0 then
    delete from public.global_points_days g
    where g.user_id = p_user and g.day = p_day;
  else
    insert into public.global_points_days (
      user_id, day, points, pages, wird_pages, wird_points, extra_pages,
      extra_points, adhkar_points, streak_points, reward_points,
      referral_points
    )
    values (
      p_user, p_day, total_value, counted_pages, wird_pages_distinct,
      wird_points_value, extra_pages_distinct, extra_points_value,
      adhkar_points_value, streak_points_value, reward_points_value,
      referral_points_value
    )
    on conflict (user_id, day) do update
      set points = excluded.points,
          pages = excluded.pages,
          wird_pages = excluded.wird_pages,
          wird_points = excluded.wird_points,
          extra_pages = excluded.extra_pages,
          extra_points = excluded.extra_points,
          adhkar_points = excluded.adhkar_points,
          streak_points = excluded.streak_points,
          reward_points = excluded.reward_points,
          referral_points = excluded.referral_points;
  end if;

  perform public.sync_global_totals_counters(p_user);
  perform public.enqueue_freeze_available(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();
end;
$fn$;


revoke all on function public.recompute_user_day(uuid, date)
  from public, anon, authenticated;

comment on function public.recompute_day_points(uuid, date) is
  'Rebuilds the global per-member day score: wird 2 per due page up to 20, every extra/mazayada page 1 point with no daily cap, adhkar up to 25, streak sqrt, rewards; pages are uncapped.';

-- ---------------------------------------------------------------------------
-- 7. group_bids: expose the open bid's own range and pages for the sheet
-- ---------------------------------------------------------------------------
drop function if exists public.group_bids(uuid);

create function public.group_bids(p_group uuid)
returns table (
  bid_id uuid,
  bidder_id uuid,
  display_name text,
  avatar_url text,
  extra_pages integer,
  counted_pages integer,
  bid_status text,
  finished_at timestamptz,
  bid_start_page integer,
  bid_end_page integer,
  is_me boolean,
  is_transfer boolean,
  active_bid_id uuid,
  active_pages integer,
  active_start_page integer,
  active_end_page integer
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid()
      and not gm.is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  with today as (
    select (now() at time zone 'Asia/Damascus')::date as d
  ),
  bid_rows as (
    select
      (array_agg(b.id order by (b.status = 'active') desc, b.created_at desc))[1]
        as bid_id,
      b.user_id as bidder_id,
      p.display_name,
      p.avatar_url,
      sum(b.extra_pages)::integer as extra_pages,
      coalesce(sum(b.extra_pages) filter (where b.status = 'completed'), 0)::integer
        as counted_pages,
      case when bool_or(b.status = 'active') then 'active' else 'completed' end
        as bid_status,
      max(b.completed_at) as finished_at,
      min(b.bid_start_page)::integer as bid_start_page,
      max(b.bid_end_page)::integer as bid_end_page,
      b.user_id = auth.uid() as is_me,
      false as is_transfer,
      (array_agg(b.id order by b.created_at desc)
        filter (where b.status = 'active'))[1] as active_bid_id,
      coalesce(sum(b.extra_pages) filter (where b.status = 'active'), 0)::integer
        as active_pages,
      min(b.bid_start_page) filter (where b.status = 'active')::integer
        as active_start_page,
      max(b.bid_end_page) filter (where b.status = 'active')::integer
        as active_end_page
    from public.bids b
    join public.profiles p on p.id = b.user_id
    cross join today
    where b.group_id = p_group
      and b.day = today.d
      and b.status in ('active', 'completed')
      and not exists (
        select 1 from public.transfer_advances t
        where t.group_id = p_group and t.user_id = b.user_id
          and t.day = today.d
      )
    group by b.user_id, p.display_name, p.avatar_url
  ),
  transfer_rows as (
    select
      t.user_id as bid_id,
      t.user_id as bidder_id,
      p.display_name,
      p.avatar_url,
      t.pages as extra_pages,
      t.pages as counted_pages,
      'completed'::text as bid_status,
      t.created_at as finished_at,
      t.start_page as bid_start_page,
      t.end_page as bid_end_page,
      t.user_id = auth.uid() as is_me,
      true as is_transfer,
      null::uuid as active_bid_id,
      0::integer as active_pages,
      null::integer as active_start_page,
      null::integer as active_end_page
    from public.transfer_advances t
    join public.profiles p on p.id = t.user_id
    cross join today
    where t.group_id = p_group
      and t.day = today.d
      and not exists (
        select 1 from public.bids b
        where b.group_id = p_group and b.user_id = t.user_id
          and b.day = today.d and b.status in ('active', 'completed')
      )
  ),
  all_rows as (
    select * from bid_rows
    union all
    select * from transfer_rows
  )
  select
    a.bid_id, a.bidder_id, a.display_name, a.avatar_url, a.extra_pages,
    a.counted_pages, a.bid_status, a.finished_at, a.bid_start_page,
    a.bid_end_page, a.is_me, a.is_transfer,
    a.active_bid_id, a.active_pages, a.active_start_page, a.active_end_page
  from all_rows a
  order by (a.bid_status = 'completed') desc, a.extra_pages desc, a.bidder_id;
end;
$fn$;

comment on function public.group_bids(uuid) is
  'Today''s mazayada, one row per bidder: every session summed, counted_pages for the confirmed part, active_* for the open session, bid_status active while any is open; members only.';

revoke all on function public.group_bids(uuid) from public, anon;
grant execute on function public.group_bids(uuid) to authenticated;

-- Keep the original adjustment engine as an internal helper (called when no
-- explicit reading position was supplied, preserving old-client behaviour).
do $legacy$
begin
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'admin_adjust_user_totals'
      and pg_get_function_identity_arguments(p.oid)
        = 'p_user uuid, p_reason text, p_pages_target bigint, p_points_target bigint, p_auto_points boolean'
  ) then
    alter function public.admin_adjust_user_totals(
      uuid, text, bigint, bigint, boolean
    ) rename to admin_adjust_user_totals_legacy;
  end if;
end;
$legacy$;

drop function if exists public.admin_adjust_user_totals(uuid, text, bigint, bigint, boolean);

create or replace function public.admin_adjust_user_totals_legacy(
  p_user uuid,
  p_reason text,
  p_pages_target bigint default null,
  p_points_target bigint default null,
  p_auto_points boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  reason text := coalesce(nullif(btrim(coalesce(p_reason, '')), ''), '');
  today date := (now() at time zone 'Asia/Damascus')::date;
  base_points_before bigint;
  base_pages_before bigint;
  adj_points_before bigint;
  adj_pages_before bigint;
  points_before bigint;
  pages_before bigint;
  points_after bigint;
  pages_after bigint;
  pages_removed bigint := 0;
  pages_added bigint := 0;
  reduce_by bigint;
  residual_pages bigint := 0;
  consume bigint;
  delta_points bigint;
  delta_pages bigint;
  settled_points bigint;
  settled_pages bigint;
  res jsonb;
  entries jsonb := '[]'::jsonb;
  current_points bigint;
  page_points_remaining bigint;
  base_pages_after bigint;
  points_drop bigint := 0;
  desired_pointer integer;
  old_pointer integer;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if p_pages_target is not null and p_pages_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_points_target is not null and p_points_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_auto_points and p_points_target is not null then
    raise exception 'invalid_adjustment' using errcode = '22023';
  end if;

  select coalesce(sum(d.points), 0), coalesce(sum(d.pages), 0)
    into points_before, pages_before
  from public.adjusted_global_points_days d
  where d.user_id = p_user;

  select coalesce(sum(g.points), 0), coalesce(sum(g.pages), 0)
    into base_points_before, base_pages_before
  from public.global_points_days g where g.user_id = p_user;
  adj_points_before := points_before - base_points_before;
  adj_pages_before := pages_before - base_pages_before;

  if p_auto_points
     and (p_pages_target is null or p_pages_target >= pages_before) then
    raise exception 'auto_points_requires_page_reduction'
      using errcode = '22023';
  end if;
  if p_pages_target is null and not p_auto_points
     and (p_points_target is null or p_points_target = points_before) then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;
  if p_pages_target is not null
     and p_pages_target = pages_before and not p_auto_points
     and (p_points_target is null or p_points_target = points_before) then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;

  old_pointer := coalesce((
    select up.page_pointer from public.user_progress up where up.user_id = p_user
  ), 0);

  if p_pages_target is not null and p_pages_target < pages_before then
    reduce_by := pages_before - p_pages_target;
    consume := public.admin_consume_positive_pages(p_user, reduce_by);
    reduce_by := reduce_by - consume;
    if reduce_by > 0 then
      if reduce_by > 2147483647 then
        raise exception 'invalid_target' using errcode = '22023';
      end if;
      pages_removed := public.remove_latest_credited_pages(
        p_user, reduce_by::integer
      );
      residual_pages := greatest(reduce_by - pages_removed, 0);
      if residual_pages > 0 then
        res := public.admin_distribute_day_deltas(
          p_user, 0, residual_pages, reason, me, today, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
        if (res ->> 'pages_applied')::bigint < residual_pages then
          res := public.admin_distribute_day_deltas(
            p_user, 0, residual_pages - (res ->> 'pages_applied')::bigint,
            reason, me, null, today
          );
          entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
        end if;
      end if;
    end if;
    pages_after := p_pages_target;
    desired_pointer := case
      when p_pages_target <= 604 then p_pages_target::integer
      else least(greatest(old_pointer - (pages_before - p_pages_target), 0), 604)
    end;
  elsif p_pages_target is not null and p_pages_target > pages_before then
    pages_added := p_pages_target - pages_before;
    insert into public.member_adjustments (
      user_id, day, points_delta, pages_delta, reason, created_by
    ) values (p_user, today, 0, pages_added, reason, me);
    entries := entries || jsonb_build_array(jsonb_build_object(
      'day', today, 'points', 0, 'pages', pages_added
    ));
    pages_after := p_pages_target;
    desired_pointer := case
      when p_pages_target <= 604 then p_pages_target::integer
      else least(greatest(old_pointer + pages_added, 0), 604)
    end;
  else
    pages_after := pages_before;
  end if;

  if p_pages_target is not null and p_pages_target <> pages_before then
    perform public.admin_apply_reading_pointer(
      p_user, desired_pointer,
      case when p_pages_target < pages_before then 'decrease' else 'increase' end
    );
    if p_pages_target < pages_before and exists (
      select 1 from public.daily_assignments a
      where a.user_id = p_user and a.assignment_date = today
    ) then
      perform public.recompute_user_day(p_user, today);
    end if;
  end if;

  select coalesce(sum(d.points), 0) into current_points
  from public.adjusted_global_points_days d where d.user_id = p_user;

  if p_auto_points then
    select coalesce(sum(g.wird_points + g.extra_points), 0),
           coalesce(sum(g.pages), 0)
      into page_points_remaining, base_pages_after
    from public.global_points_days g where g.user_id = p_user;
    if residual_pages > 0 and page_points_remaining > 0 and base_pages_after > 0 then
      points_drop := least(
        page_points_remaining,
        ceil(residual_pages::numeric * page_points_remaining::numeric
          / base_pages_after::numeric)::bigint
      );
      res := public.admin_distribute_day_deltas(
        p_user, points_drop, 0, reason, me, today, today
      );
      entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      if (res ->> 'points_applied')::bigint < points_drop then
        res := public.admin_distribute_day_deltas(
          p_user, points_drop - (res ->> 'points_applied')::bigint,
          0, reason, me, null, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      end if;
    end if;
    select coalesce(sum(d.points), 0) into points_after
    from public.adjusted_global_points_days d where d.user_id = p_user;
  elsif p_points_target is not null then
    points_after := p_points_target;
    delta_points := points_after - current_points;
    if delta_points > 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (p_user, today, delta_points, 0, reason, me);
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', today, 'points', delta_points, 'pages', 0
      ));
    elsif delta_points < 0 then
      res := public.admin_distribute_day_deltas(
        p_user, -delta_points, 0, reason, me, today, today
      );
      entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      if (res ->> 'points_applied')::bigint < -delta_points then
        res := public.admin_distribute_day_deltas(
          p_user, (-delta_points) - (res ->> 'points_applied')::bigint,
          0, reason, me, null, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      end if;
    end if;
  else
    -- No points target: preserve the member's points total across a pages
    -- change (pages and points are independent).
    points_after := points_before;
    delta_points := points_after - current_points;
    if delta_points <> 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (p_user, today, delta_points, 0, reason, me);
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', today, 'points', delta_points, 'pages', 0
      ));
    end if;
  end if;

  if points_after < 0 or pages_after < 0 then
    raise exception 'negative_total' using errcode = '22023';
  end if;

  perform public.refresh_global_total_for(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();

  select t.points, t.pages into settled_points, settled_pages
  from public.member_points_pages(p_user) t;
  if coalesce(settled_points, -1) <> points_after
     or coalesce(settled_pages, -1) <> pages_after then
    raise exception 'adjustment_failed' using errcode = 'P0001';
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_totals_adjusted', p_user, jsonb_build_object(
    'reason', reason,
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_target', p_pages_target,
    'points_target', p_points_target,
    'auto_points', p_auto_points,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'adjustment_points', points_after - points_before,
    'adjustment_pages', pages_after - pages_before,
    'days', entries
  ));

  return jsonb_build_object(
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'adjustment_points', points_after - points_before,
    'adjustment_pages', pages_after - pages_before,
    'days', entries
  );
end;
$fn$;
revoke all on function public.admin_adjust_user_totals_legacy(
  uuid, text, bigint, bigint, boolean
) from public, anon;
revoke all on function public.admin_adjust_user_totals_legacy(
  uuid, text, bigint, bigint, boolean
) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 8. Safe admin reading-pointer correction (preserves history/points/streak)
-- ---------------------------------------------------------------------------
create or replace function public.admin_apply_safe_pointer(
  p_user uuid,
  p_pointer integer
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  desired integer := least(greatest(coalesce(p_pointer, 0), 0), 604);
  today date := (now() at time zone 'Asia/Damascus')::date;
  a record;
  khatmah_start integer;
  group_pages integer;
  next_page integer;
begin
  perform public.ensure_user_progress(p_user);

  update public.user_progress
    set page_pointer = desired, updated_at = now()
    where user_id = p_user;
  update public.group_members
    set personal_page_pointer = desired
    where user_id = p_user;

  if desired between 1 and 604 then
    insert into public.reading_positions (user_id, page, updated_at, synced_at)
    values (p_user, desired, now(), now())
    on conflict (user_id) do update
      set page = excluded.page, updated_at = now(), synced_at = now();
  else
    delete from public.reading_positions where user_id = p_user;
  end if;

  for a in
    select *
    from public.daily_assignments
    where user_id = p_user and assignment_date = today and status = 'pending'
    order by group_id
    for update
  loop
    select g.khatmah_start_page, g.pages_per_day
      into khatmah_start, group_pages
    from public.groups g where g.id = a.group_id;
    khatmah_start := greatest(coalesce(khatmah_start, 1), 1);
    group_pages := greatest(coalesce(group_pages, 1), 1);
    next_page := greatest(desired + 1, khatmah_start);
    if next_page between 1 and 604 then
      if next_page > a.end_page then
        update public.daily_assignments
          set start_page = next_page,
              end_page = least(greatest(a.end_page, next_page + group_pages - 1), 604),
              start_pointer = desired,
              current_page = next_page,
              current_page_at = now()
          where id = a.id;
      else
        update public.daily_assignments
          set start_page = least(a.start_page, next_page),
              start_pointer = desired,
              current_page = next_page,
              current_page_at = now()
          where id = a.id;
      end if;
    else
      update public.daily_assignments
        set start_pointer = desired,
            current_page = least(greatest(desired + 1, 1), 604),
            current_page_at = now()
        where id = a.id;
    end if;
  end loop;
  return desired;
end;
$fn$;

revoke all on function public.admin_apply_safe_pointer(uuid, integer)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 9. Admin adjust totals: optional reason + optional explicit reading position
-- ---------------------------------------------------------------------------
create or replace function public.admin_adjust_user_totals(
  p_user uuid,
  p_reason text,
  p_pages_target bigint default null,
  p_points_target bigint default null,
  p_auto_points boolean default false,
  p_reading_page integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  reason text := coalesce(nullif(btrim(coalesce(p_reason, '')), ''), '');
  today date := (now() at time zone 'Asia/Damascus')::date;
  points_before bigint;
  pages_before bigint;
  points_after bigint;
  pages_after bigint;
  current_points bigint;
  delta_points bigint;
  pages_reduction bigint := 0;
  pages_applied bigint := 0;
  pages_added bigint := 0;
  pages_removed bigint := 0;
  points_drop bigint := 0;
  points_applied bigint := 0;
  entries jsonb := '[]'::jsonb;
  res jsonb;
  old_pointer integer := 0;
  pointer_before integer := 0;
  pointer_after integer := 0;
  page_points_remaining bigint := 0;
  base_pages_before bigint := 0;
  settled_points bigint;
  settled_pages bigint;
  pages_changed boolean;
  points_changed boolean;
  pointer_changed boolean;
  pointer_specified boolean := p_reading_page is not null;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if p_pages_target is not null and p_pages_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_points_target is not null and p_points_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_auto_points and p_points_target is not null then
    raise exception 'invalid_adjustment' using errcode = '22023';
  end if;
  if p_reading_page is not null and p_reading_page not between 0 and 604 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;

  select coalesce(sum(d.points), 0), coalesce(sum(d.pages), 0)
    into points_before, pages_before
  from public.adjusted_global_points_days d
  where d.user_id = p_user;

  select coalesce(up.page_pointer, 0) into old_pointer
  from public.user_progress up where up.user_id = p_user;
  pointer_before := coalesce(old_pointer, 0);
  pointer_after := pointer_before;

  if not pointer_specified then
    -- Preserve the original behaviour for old clients/tests.
    res := public.admin_adjust_user_totals_legacy(
      p_user, p_reason, p_pages_target, p_points_target, p_auto_points
    );
    select coalesce(up.page_pointer, 0) into pointer_after
    from public.user_progress up where up.user_id = p_user;
    return res || jsonb_build_object(
      'reading_page_before', pointer_before,
      'reading_page_after', coalesce(pointer_after, 0),
      'next_page_after', case
        when coalesce(pointer_after, 0) < 604 then coalesce(pointer_after, 0) + 1
        else null end,
      'pointer_adjusted', true,
      'safe_pointer', false
    );
  end if;

  if p_auto_points
     and (p_pages_target is null or p_pages_target >= pages_before) then
    raise exception 'auto_points_requires_page_reduction'
      using errcode = '22023';
  end if;

  pages_changed := p_pages_target is not null and p_pages_target <> pages_before;
  points_changed := p_points_target is not null and p_points_target <> points_before;
  pointer_changed := p_reading_page <> pointer_before;
  if not pages_changed and not points_changed and not pointer_changed
     and not p_auto_points then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;

  pointer_after := p_reading_page;
  pages_after := coalesce(p_pages_target, pages_before);

  -- Pages: a durable adjustment, never deleting page_reads or completions.
  if pages_changed then
    if p_pages_target < pages_before then
      pages_reduction := pages_before - p_pages_target;
      res := public.admin_distribute_day_deltas(
        p_user, 0, pages_reduction, coalesce(reason, ''), me, today, today
      );
      entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      pages_applied := coalesce((res ->> 'pages_applied')::bigint, 0);
      if pages_applied < pages_reduction then
        res := public.admin_distribute_day_deltas(
          p_user, 0, pages_reduction - pages_applied,
          coalesce(reason, ''), me, null, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
        pages_applied := pages_applied
          + coalesce((res ->> 'pages_applied')::bigint, 0);
      end if;
      if pages_applied < pages_reduction then
        raise exception 'adjustment_failed' using errcode = 'P0001';
      end if;
    else
      pages_added := p_pages_target - pages_before;
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (p_user, today, 0, pages_added, reason, me);
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', today, 'points', 0, 'pages', pages_added
      ));
    end if;
  end if;

  perform public.admin_apply_safe_pointer(p_user, pointer_after);

  -- Points: explicit, automatic from the page reduction, or preserved.
  if p_auto_points then
    select coalesce(sum(g.wird_points + g.extra_points), 0),
           coalesce(sum(g.pages), 0)
      into page_points_remaining, base_pages_before
    from public.global_points_days g where g.user_id = p_user;
    if pages_reduction > 0 and page_points_remaining > 0 then
      points_drop := least(
        page_points_remaining,
        ceil(pages_reduction::numeric * page_points_remaining::numeric
          / greatest(base_pages_before, 1)::numeric)::bigint
      );
      res := public.admin_distribute_day_deltas(
        p_user, points_drop, 0, coalesce(reason, ''), me, today, today
      );
      entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      points_applied := coalesce((res ->> 'points_applied')::bigint, 0);
      if points_applied < points_drop then
        res := public.admin_distribute_day_deltas(
          p_user, points_drop - points_applied, 0,
          coalesce(reason, ''), me, null, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
        points_applied := points_applied
          + coalesce((res ->> 'points_applied')::bigint, 0);
      end if;
    end if;
    select coalesce(sum(d.points), 0) into points_after
    from public.adjusted_global_points_days d where d.user_id = p_user;
  elsif p_points_target is not null then
    points_after := p_points_target;
    select coalesce(sum(d.points), 0) into current_points
    from public.adjusted_global_points_days d where d.user_id = p_user;
    delta_points := points_after - current_points;
    if delta_points > 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (p_user, today, delta_points, 0, reason, me);
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', today, 'points', delta_points, 'pages', 0
      ));
    elsif delta_points < 0 then
      res := public.admin_distribute_day_deltas(
        p_user, -delta_points, 0, coalesce(reason, ''), me, today, today
      );
      entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      points_applied := coalesce((res ->> 'points_applied')::bigint, 0);
      if points_applied < -delta_points then
        res := public.admin_distribute_day_deltas(
          p_user, (-delta_points) - points_applied, 0,
          coalesce(reason, ''), me, null, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
        points_applied := points_applied
          + coalesce((res ->> 'points_applied')::bigint, 0);
      end if;
      if points_applied < -delta_points then
        raise exception 'adjustment_failed' using errcode = 'P0001';
      end if;
    end if;
  else
    points_after := points_before;
    select coalesce(sum(d.points), 0) into current_points
    from public.adjusted_global_points_days d where d.user_id = p_user;
    delta_points := points_after - current_points;
    if delta_points > 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (p_user, today, delta_points, 0, reason, me);
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', today, 'points', delta_points, 'pages', 0
      ));
    end if;
  end if;

  if points_after < 0 or pages_after < 0 then
    raise exception 'negative_total' using errcode = '22023';
  end if;

  perform public.refresh_global_total_for(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();

  select coalesce(up.page_pointer, 0) into pointer_after
  from public.user_progress up where up.user_id = p_user;
  select t.points, t.pages into settled_points, settled_pages
  from public.member_points_pages(p_user) t;
  if coalesce(settled_points, -1) <> points_after
     or coalesce(settled_pages, -1) <> pages_after then
    raise exception 'adjustment_failed' using errcode = 'P0001';
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_totals_adjusted', p_user, jsonb_build_object(
    'reason', reason,
    'mode', 'safe_pointer',
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_target', p_pages_target,
    'points_target', p_points_target,
    'auto_points', p_auto_points,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'pages_adjusted', pages_reduction,
    'points_adjusted', points_drop,
    'reading_page_before', pointer_before,
    'reading_page_after', pointer_after,
    'adjustment_points', points_after - points_before,
    'adjustment_pages', pages_after - pages_before,
    'days', entries
  ));

  return jsonb_build_object(
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'adjustment_points', points_after - points_before,
    'adjustment_pages', pages_after - pages_before,
    'reading_page_before', pointer_before,
    'reading_page_after', pointer_after,
    'next_page_after', case
      when pointer_after < 604 then pointer_after + 1 else null end,
    'pointer_adjusted', true,
    'safe_pointer', true,
    'days', entries
  );
end;
$fn$;

revoke all on function public.admin_adjust_user_totals(
  uuid, text, bigint, bigint, boolean, integer
) from public, anon;
grant execute on function public.admin_adjust_user_totals(
  uuid, text, bigint, bigint, boolean, integer
) to authenticated;

-- ---------------------------------------------------------------------------
-- 10. Admin multi-day increase: optional reason + optional explicit pointer
-- ---------------------------------------------------------------------------
drop function if exists public.admin_adjust_member_days(uuid, text, jsonb);

create or replace function public.admin_adjust_member_days(
  p_user uuid,
  p_reason text,
  p_days jsonb,
  p_reading_page integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  reason text := coalesce(nullif(btrim(coalesce(p_reason, '')), ''), '');
  today date := (now() at time zone 'Asia/Damascus')::date;
  item jsonb;
  d date;
  pages_added bigint := 0;
  points_added bigint := 0;
  pages_before bigint;
  pages_after bigint;
  points_before bigint;
  points_after bigint;
  old_pointer integer := 0;
  pointer_before integer := 0;
  pointer_after integer := 0;
  desired_pointer integer := 0;
  day_count integer := 0;
  seen text[] := '{}'::text[];
  day_key text;
  v_pages bigint;
  v_points bigint;
  entries jsonb := '[]'::jsonb;
  pointer_specified boolean := p_reading_page is not null;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if p_reading_page is not null and p_reading_page not between 0 and 604 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_days is null or jsonb_typeof(p_days) <> 'array'
     or jsonb_array_length(p_days) = 0 then
    raise exception 'days_required' using errcode = '22023';
  end if;
  if jsonb_array_length(p_days) > 120 then
    raise exception 'too_many_days' using errcode = '22023';
  end if;

  select coalesce(sum(d.pages), 0), coalesce(sum(d.points), 0)
    into pages_before, points_before
  from public.adjusted_global_points_days d where d.user_id = p_user;
  select coalesce(up.page_pointer, 0) into old_pointer
  from public.user_progress up where up.user_id = p_user;
  pointer_before := coalesce(old_pointer, 0);
  pointer_after := pointer_before;
  pages_after := pages_before;
  points_after := points_before;

  for item in select value from jsonb_array_elements(p_days) loop
    day_key := coalesce(item ->> 'day', '');
    begin
      d := day_key::date;
    exception when others then
      raise exception 'invalid_day' using errcode = '22023';
    end;
    if d > today then
      raise exception 'future_day_not_allowed' using errcode = '22023';
    end if;
    if d < date '2020-01-01' then
      raise exception 'invalid_day' using errcode = '22023';
    end if;
    if day_key = any(seen) then
      raise exception 'duplicate_day' using errcode = '22023';
    end if;
    seen := array_append(seen, day_key);
    v_pages := coalesce((item ->> 'pages')::bigint, 0);
    v_points := coalesce((item ->> 'points')::bigint, 0);
    if v_pages < 0 or v_points < 0 then
      raise exception 'invalid_target' using errcode = '22023';
    end if;
    if v_pages = 0 and v_points = 0 then
      continue;
    end if;
    insert into public.member_adjustments (
      user_id, day, points_delta, pages_delta, reason, created_by
    ) values (p_user, d, v_points, v_pages, reason, me);
    pages_added := pages_added + v_pages;
    points_added := points_added + v_points;
    day_count := day_count + 1;
    entries := entries || jsonb_build_array(jsonb_build_object(
      'day', d, 'pages', v_pages, 'points', v_points
    ));
  end loop;

  if pages_added = 0 and points_added = 0
     and (not pointer_specified or p_reading_page = pointer_before) then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;

  select coalesce(sum(d.pages), 0), coalesce(sum(d.points), 0)
    into pages_after, points_after
  from public.adjusted_global_points_days d where d.user_id = p_user;

  if pointer_specified then
    perform public.admin_apply_safe_pointer(p_user, p_reading_page);
  elsif pages_added > 0 then
    desired_pointer := case
      when pages_after <= 604 then pages_after::integer
      else least(greatest(old_pointer + pages_added, 0), 604)
    end;
    perform public.admin_apply_reading_pointer(
      p_user, desired_pointer, 'increase'
    );
  end if;

  perform public.refresh_global_total_for(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();

  select coalesce(up.page_pointer, 0) into pointer_after
  from public.user_progress up where up.user_id = p_user;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_totals_adjusted', p_user, jsonb_build_object(
    'reason', reason,
    'mode', 'increase_days',
    'days', entries,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'points_before', points_before,
    'points_after', points_after,
    'pages_added', pages_added,
    'points_added', points_added,
    'reading_page_before', pointer_before,
    'reading_page_after', pointer_after,
    'day_count', day_count
  ));

  return jsonb_build_object(
    'pages_before', pages_before,
    'pages_after', pages_after,
    'points_before', points_before,
    'points_after', points_after,
    'pages_added', pages_added,
    'points_added', points_added,
    'reading_page_before', pointer_before,
    'reading_page_after', pointer_after,
    'next_page_after', case
      when pointer_after < 604 then pointer_after + 1 else null end,
    'pointer_adjusted', true,
    'safe_pointer', pointer_specified,
    'day_count', day_count,
    'days', entries
  );
end;
$fn$;

revoke all on function public.admin_adjust_member_days(
  uuid, text, jsonb, integer
) from public, anon;
grant execute on function public.admin_adjust_member_days(
  uuid, text, jsonb, integer
) to authenticated;
