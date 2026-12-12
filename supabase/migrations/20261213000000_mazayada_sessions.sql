-- Mazayada sessions: several independent records a day, no page paid twice
-- (owner, 2026-12-13).
--
-- **What a mazayada is.** Extra reading *after* the day's wird is finished. It
-- has two ways in, and both end in one row of `bids`:
--
--   * the **sheet** pledges a number of pages up front (`place_bid`) — the old
--     flow, unchanged in behaviour;
--   * the **reader** measures what was actually read. The member reaches the
--     end of their wird, the completion card offers «مزايدة», they keep
--     reading, and «إنهاء مزايدة» records the session
--     (`record_mazayada_session`). The pages are known at the *end*, so the row
--     is written once, with the truth, and never a placeholder.
--
-- **Why the one-row rule goes.** `bids_one_per_assignment` made a day hold a
-- single bid: raising and lowering it was fine, but a completed one could not be
-- followed by another session (that was the point of `bid_already_completed` —
-- rewriting a *completed* bid would rewrite what was read). A day now holds one
-- row per session, so the old guarantee is kept in a better form: a completed
-- session is never rewritten (no call can touch it), and a new session is simply
-- a new row. The loophole the old rule closed stays closed — the day's points
-- still come from `least(sum(bid_pages), 10)`, so reading more can never pay
-- more than ten, however many sessions it is split into.
--
-- **Nothing is paid twice, by construction.** A session may only count pages
-- *above the member's own pointer*: `personal_page_pointer` is advanced after
-- every completed session, so a page that has already been counted (or that
-- belongs to the wird) can never be counted again, whether the member re-reads
-- it, jumps back, or sends the same session twice (an `idempotency_key`, exactly
-- like `complete_wird`). The pages a reader session sends are the pages that
-- were really shown; the server filters them, counts what is new, and stores the
-- window it counted.
--
-- **What is deliberately not here.** No new notification kind (a session is
-- announced by the same `friend_bid` notice, once per member per day), no second
-- ranking path (`recompute_day_points` writes the same ledger), and no second
-- "extra reading" mode: every page beyond the wird through this flow belongs to
-- the mazayada.

-- ===========================================================================
-- 1. `bids` becomes the session store
-- ===========================================================================

alter table public.bids
  drop constraint if exists bids_one_per_assignment;

-- The read path looks the day's sessions up by assignment; the unique
-- constraint's own index used to serve that.
create index if not exists bids_assignment_idx on public.bids (assignment_id);

-- When the session began. `created_at` is when the write happened — the end of a
-- measured session — so the start needs its own column ("preserve the session's
-- start and end information"). Existing rows started when they were written.
alter table public.bids
  add column if not exists started_at timestamptz;

update public.bids set started_at = created_at where started_at is null;

alter table public.bids
  alter column started_at set default now();

alter table public.bids
  alter column started_at set not null;

-- A measured session carries the key its record was made with, so a retry (a
-- double tap, a dropped answer, an offline sync) reads as the same session and
-- never as a second one. A pledged bid has no key: raising and lowering it is
-- `place_bid`'s own job.
alter table public.bids
  add column if not exists idempotency_key text;

create unique index if not exists bids_idempotency_key
  on public.bids (assignment_id, user_id, idempotency_key)
  where idempotency_key is not null;

comment on column public.bids.started_at is
  'When the session began (client time for a measured session, clamped to the Damascus day; now() for a pledged bid).';
comment on column public.bids.idempotency_key is
  'Set only on a measured session (recorded after reading): the key that makes a retry the same session.';

-- ===========================================================================
-- 2. One notice per member per day, whoever wrote the session
-- ===========================================================================

-- "A friend bid +N" (§12.2.6). The key is per member per day, so a second
-- session — or the same member's pledge and their measured reading — never
-- queues a second notice; and the push tier (the day's first three bidders) is
-- decided exactly as before.
create or replace function public.enqueue_friend_bid(
  p_assignment uuid,
  p_extra_pages integer
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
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
    and o.user_id <> a.user_id;

  push := public.push_allowed(a.group_id, 'friend_bid', prior_bids);

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id, a.group_id, 'friend_bid',
    'friend_bid:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object('name', bidder, 'extra_pages', p_extra_pages),
    push
  from public.group_members m
  where m.group_id = a.group_id and m.user_id <> a.user_id and not m.is_banned
    and public.notification_allowed(m.user_id, 'friend_bid')
  on conflict (dedupe_key) do nothing;
end;
$function$;

revoke all on function public.enqueue_friend_bid(uuid, integer)
  from public, anon, authenticated;

-- ===========================================================================
-- 3. The sheet's commitment: raise, lower, or open the next session
-- ===========================================================================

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
  m public.group_members;
  floor_page integer;
  remaining integer;
  extra integer;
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

  -- No `already_finished` guard here: bidding is future reading, not days off,
  -- and a member who has already read today's pages can still commit to extra
  -- ones. Completing a bid still requires the wird finished (`complete_bid`
  -- says `finish_wird_first`), which is the direction that makes sense.

  select * into m
  from public.group_members
  where group_id = a.group_id and user_id = me;

  -- Everything at or below the member's own pointer is already counted (§10.2),
  -- so a session only ever opens on pages nobody has read yet. This is what
  -- keeps the wird's pages out of the mazayada and one page from being paid
  -- twice.
  floor_page := greatest(a.end_page, coalesce(m.personal_page_pointer, a.end_page));
  remaining := 604 - floor_page;
  if remaining < 1 then
    raise exception 'khatmah_complete' using errcode = 'P0001';
  end if;

  -- The day's open commitment, if there is one: raising and lowering it is the
  -- same row, the same session. A *completed* session is deliberately not
  -- touched — a new one opens instead.
  select * into b
  from public.bids
  where assignment_id = a.id and status = 'active'
  order by created_at desc
  limit 1
  for update;

  if b.id is not null then
    extra := least(
      greatest(coalesce(p_extra_pages, 0), 1),
      604 - b.bid_start_page + 1
    );
    update public.bids
      set extra_pages = extra,
          bid_end_page = b.bid_start_page + extra - 1,
          updated_at = now()
      where id = b.id
      returning * into b;
    -- The notice for this member's day is already queued (one per member per
    -- day), so changing the number sends nothing.
    return b;
  end if;

  extra := least(greatest(coalesce(p_extra_pages, 0), 1), remaining);
  if extra < 1 then
    raise exception 'invalid_extra_pages' using errcode = '22023';
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, started_at, completed_at, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, extra,
    floor_page + 1, floor_page + extra, 'active', now(), null, now()
  )
  returning * into b;

  perform public.enqueue_friend_bid(a.id, b.extra_pages);
  return b;
end;
$function$;

comment on function public.place_bid(uuid, integer) is
  'The sheet''s commitment: it opens the member''s next mazayada session (after their own pointer) or reshapes the one that is still open. Clamped to the end of the khatmah; a completed session is never rewritten. SECURITY DEFINER: the session is the caller''s own, checked above.';

-- ===========================================================================
-- 4. The reader's session: record what was really read
-- ===========================================================================

-- Called by «إنهاء مزايدة». `p_pages` is the set of pages the reader actually
-- showed while the session was open; the server keeps the ones beyond the
-- member's own pointer, records the window it counted, advances the pointer and
-- recomputes the day — once, whatever the network does.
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
  'Records one measured mazayada session: the pages the reader showed, filtered to what is new (above the member''s own pointer), stored as one completed row on the Damascus day, then the pointer and the day are recomputed. Idempotent per (assignment, member, key).';

revoke all on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  from public, anon;
grant execute on function public.record_mazayada_session(uuid, integer[], timestamptz, text)
  to authenticated;

-- ===========================================================================
-- 5. Undo: a measured session stops being a fact
-- ===========================================================================

-- The wird trigger already returns a *commitment* to `active` when the wird goes
-- away. A *measured* session was reading after a wird that is being taken back,
-- so it is cancelled instead — and cancelled **before** the completion is
-- deleted, so the trigger does not turn it into a commitment on the way.
create or replace function public.on_completion_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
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

  update public.group_members
    set personal_page_pointer = a.start_page - 1
    where group_id = a.group_id and user_id = a.user_id
      and personal_page_pointer >= a.end_page;

  perform public.recompute_streaks(a.group_id);
  perform public.recompute_day_points(a.group_id, a.assignment_date);

  return old;
end;
$fn$;

create or replace function public.undo_wird(p_assignment uuid)
returns daily_assignments
language plpgsql
security definer
set search_path = ''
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

  -- A measured session cannot stand without the wird behind it: cancel it
  -- before the completion goes, so `on_completion_deleted` cannot mistake it for
  -- a commitment. (A commitment does go back to active there, and stays
  -- editable — that is how a member changes a bid they did not read yet.)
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
  get diagnostics reverted = row_count;

  if reverted > 0 then
    perform public.recompute_day_points(a.group_id, a.assignment_date);
  end if;

  select * into a from public.daily_assignments where id = a.id;
  return a;
end;
$function$;

-- ===========================================================================
-- 6. Reads and scores: the day, summed over its sessions
-- ===========================================================================

-- One row per bidder today, whatever number of sessions they read. The shape is
-- the same as before, plus `counted_pages` — the pages that actually scored —
-- so the screen can tell "all of today's mazayada is confirmed" from "one is
-- still open" without guessing. (A new column is a new signature: the function
-- has to go before it can come back.)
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
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid()
      and not gm.is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  select
    -- The handle the sheet edits or confirms: the open session first (the only
    -- one that can still be changed), then the newest.
    (array_agg(b.id order by (b.status = 'active') desc, b.created_at desc))[1],
    b.user_id,
    p.display_name,
    p.avatar_url,
    sum(b.extra_pages)::integer,
    coalesce(sum(b.extra_pages) filter (where b.status = 'completed'), 0)::integer,
    case when bool_or(b.status = 'active') then 'active' else 'completed' end,
    max(b.completed_at),
    min(b.bid_start_page)::integer,
    max(b.bid_end_page)::integer,
    b.user_id = auth.uid()
  from public.bids b
  join public.profiles p on p.id = b.user_id
  where b.group_id = p_group
    and b.day = (now() at time zone 'Asia/Damascus')::date
    and b.status in ('active', 'completed')
  group by b.user_id, p.display_name, p.avatar_url
  order by
    (not bool_or(b.status = 'active')) desc,
    sum(b.extra_pages) desc,
    b.user_id;
end;
$function$;

comment on function public.group_bids(uuid) is
  'Today''s mazayada, one row per bidder: every session summed, `counted_pages` for the part that scored, `bid_status` = active while any session is still open. Members only.';

-- The day's bid pages are the day's sessions summed; everything else about the
-- economy is unchanged (and still capped at ten a day).
create or replace function public.recompute_day_points(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  touched uuid[];
begin
  with base as (
    select
      a.user_id,
      (a.end_page - a.start_page + 1) + coalesce(b.bid_pages, 0) as pages,
      greatest(
        (a.end_page - a.start_page + 1)
          - greatest(0, coalesce(a.due_start_page, a.start_page) - a.start_page),
        0
      ) as billable,
      coalesce(b.bid_pages, 0) as bid_pages,
      a.completed_at as finished_at,
      (a.completed_at at time zone 'Asia/Damascus')::time < time '12:00'
        as before_noon,
      row_number() over (order by a.completed_at, a.user_id) as rank
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    left join (
      select assignment_id, sum(extra_pages) as bid_pages
      from public.bids
      where status = 'completed' and day = p_day
      group by assignment_id
    ) b on b.assignment_id = a.id
    where a.group_id = p_group
      and a.assignment_date = p_day
      and a.status = 'completed'
      and a.completed_at is not null
  ),
  scored as (
    select
      base.user_id, base.pages, base.bid_pages, base.finished_at, base.rank,
      least(base.billable, 10) + least(base.bid_pages, 10) as pages_points,
      (case when base.before_noon then 5 else 0 end)
        + (case base.rank
             when 1 then 3
             when 2 then 2
             when 3 then 1
             else 0
           end) as speed_points
    from base
  ),
  t as (
    select
      scored.user_id,
      scored.pages,
      scored.pages_points,
      scored.speed_points,
      10 as bonus_points,
      scored.pages_points + scored.speed_points + 10 as total_points,
      scored.rank,
      scored.finished_at,
      scored.bid_pages
    from scored
  ),
  lb as (
    insert into public.leaderboard_days (
      group_id, day, user_id, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, bid_pages
    )
    select p_group, p_day, t.user_id, t.pages, t.pages_points, t.speed_points,
           t.bonus_points, t.total_points, t.rank, t.finished_at, t.bid_pages
    from t
    on conflict (group_id, day, user_id) do update
      set pages_read = excluded.pages_read, pages_points = excluded.pages_points,
          speed_points = excluded.speed_points, bonus_points = excluded.bonus_points,
          total_points = excluded.total_points, finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at, bid_pages = excluded.bid_pages
      where (public.leaderboard_days.pages_read, public.leaderboard_days.pages_points,
             public.leaderboard_days.speed_points, public.leaderboard_days.bonus_points,
             public.leaderboard_days.total_points, public.leaderboard_days.finish_rank,
             public.leaderboard_days.finished_at, public.leaderboard_days.bid_pages)
        is distinct from (excluded.pages_read, excluded.pages_points,
                          excluded.speed_points, excluded.bonus_points,
                          excluded.total_points, excluded.finish_rank,
                          excluded.finished_at, excluded.bid_pages)
    returning user_id
  ),
  lb_gone as (
    delete from public.leaderboard_days d
     where d.group_id = p_group and d.day = p_day
       and not exists (select 1 from t where t.user_id = d.user_id)
    returning d.user_id
  ),
  pl as (
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, source
    )
    select t.user_id, p_group, p_day, t.pages, t.pages_points, t.speed_points,
           t.bonus_points, t.total_points, t.rank, t.finished_at, 'daily'
    from t
    on conflict (user_id, group_id, day) where source = 'daily' do update
      set pages_read = excluded.pages_read, pages_points = excluded.pages_points,
          speed_points = excluded.speed_points, bonus_points = excluded.bonus_points,
          total_points = excluded.total_points, finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at
      where (public.points_ledger.pages_read, public.points_ledger.pages_points,
             public.points_ledger.speed_points, public.points_ledger.bonus_points,
             public.points_ledger.total_points, public.points_ledger.finish_rank,
             public.points_ledger.finished_at)
        is distinct from (excluded.pages_read, excluded.pages_points,
                          excluded.speed_points, excluded.bonus_points,
                          excluded.total_points, excluded.finish_rank,
                          excluded.finished_at)
    returning user_id
  ),
  pl_gone as (
    delete from public.points_ledger l
     where l.group_id = p_group and l.day = p_day and l.source = 'daily'
       and not exists (select 1 from t where t.user_id = l.user_id)
    returning l.user_id
  )
  select coalesce(array_agg(x.user_id), '{}'::uuid[]) into touched
  from (
    select user_id from lb
    union select user_id from lb_gone
    union select user_id from pl
    union select user_id from pl_gone
  ) x;

  insert into public.global_points_days (user_id, day, points, pages)
  select l.user_id, p_day,
         coalesce(sum(l.total_points), 0)::bigint,
         coalesce(sum(l.pages_read), 0)::bigint
  from public.points_ledger l
  where l.user_id = any(touched) and l.day = p_day and l.source = 'daily'
  group by l.user_id
  on conflict (user_id, day) do update
    set points = excluded.points, pages = excluded.pages
    where (public.global_points_days.points, public.global_points_days.pages)
      is distinct from (excluded.points, excluded.pages);

  delete from public.global_points_days g
   where g.day = p_day
     and g.user_id = any(touched)
     and not exists (
       select 1 from public.points_ledger l
       where l.user_id = g.user_id and l.day = p_day and l.source = 'daily'
     );

  perform public.enqueue_freeze_available(u.user_id)
  from (select unnest(touched) as user_id) u
  where u.user_id is not null;
end;
$function$;

revoke all on function public.recompute_day_points(uuid, date) from public, anon;
