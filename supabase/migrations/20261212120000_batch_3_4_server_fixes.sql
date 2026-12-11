-- Batch 3/4 server fixes.
--
-- 1. `place_bid` no longer refuses a bid on a finished wird. Bidding is
--    *extra* reading after the day's portion (§10.1 said "only before
--    finishing", but the whole point of a bid is to read ahead — the user
--    still reads daily, and a member who already finished today's pages can
--    perfectly well commit to extra ones). What the server still refuses is
--    bidding on a day that is not today's, on someone else's assignment, or
--    past the end of the khatmah. `complete_bid` keeps its own
--    `finish_wird_first` guard: a bid cannot be *completed* before the wird
--    is, but it can certainly be *placed* after.
--
-- 2. `group_day_view` returns `can_nudge` again. The stage-D rewrite that
--    changed the roster's ordering (owner → admins → members) dropped the
--    `can_nudge` column that Stage C had added; the app's nudge button needs
--    it to show that a member is not taking encouragement before the tap.
--
-- 3. The dispatcher's prune no longer runs only *before* the enqueues. When a
--    06:00 run was missed and the dispatcher catches up late in the day, the
--    wird enqueue would hand "your wird is ready" to a member who had already
--    finished — the prune that marks those rows skipped only ran at the start,
--    before the rows existed. The enqueue itself now also skips completed
--    assignments, and a second prune right after the enqueues catches anything
--    that slipped between the two.

-- ---------------------------------------------------------------------------
-- 1. A bid can be placed after the wird is finished.
-- ---------------------------------------------------------------------------
drop function if exists public.place_bid(uuid, integer);

create or replace function public.place_bid(
  p_assignment uuid,
  p_extra_pages integer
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
$fn$;

revoke all on function public.place_bid(uuid, integer) from public, anon;
grant execute on function public.place_bid(uuid, integer) to authenticated;

comment on function public.place_bid(uuid, integer) is
  $c$
Places (or replaces) the caller's bid on one of today's assignments. The bid
starts right after the day's portion and may be placed *before or after* the
wird itself is finished — bidding is extra reading, and finishing the day's
pages does not close the door to committing to more of them. It is still refused
when the assignment is not today's, not the caller's, or the khatmah has no
pages left, and `complete_bid` still requires the wird finished first. SECURITY
DEFINER so the bid notice (which names the bidder) can be written to every other
member; RLS on `bids` still owns the read side, and the ownership checks above
own the write side.
  $c$;

-- ---------------------------------------------------------------------------
-- 2. The roster knows `can_nudge` again.
-- ---------------------------------------------------------------------------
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
  order by
    (case m.role when 'owner' then 0 when 'admin' then 1 else 2 end),
    m.joined_at;
$fn$;

revoke all on function public.group_day_view(uuid) from public, anon;
grant execute on function public.group_day_view(uuid) to authenticated;

comment on function public.group_day_view(uuid) is
  $c$
What a member's tab shows for one group today (PRD §8.3), plus nudges_today (how
many times the CALLER nudged that member today, Damascus day) and can_nudge (the
recipient's own «التشجيعات» switch, so the button can show before it is tapped
that this member is not taking encouragement). Roster order leads with the
owner, then the admins, then the members. SECURITY DEFINER, because the nudge
rows belong to the recipient and a member cannot read them under RLS; the WHERE
clause then requires public.is_group_member(p_group), so a non-member reads ZERO
rows rather than another group's roster. search_path is pinned to '' so the
definer context cannot be hijacked.
  $c$;

-- ---------------------------------------------------------------------------
-- 3. The wird is only announced to members who still owe it.
-- ---------------------------------------------------------------------------
drop function if exists public.enqueue_wird_notifications(date, boolean);

create or replace function public.enqueue_wird_notifications(
  p_day date,
  p_late boolean default false
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    a.user_id,
    a.group_id,
    'wird',
    'wird:' || p_day || ':' || a.group_id || ':' || a.user_id,
    p_day,
    jsonb_build_object(
      'start_page', a.start_page,
      'end_page', a.end_page,
      'group_name', g.name,
      'late', p_late
    )
  from public.daily_assignments a
  join public.groups g on g.id = a.group_id
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  where a.assignment_date = p_day
    -- The day being handed out, only to members who still owe it: a member who
    -- already finished (possible when the 06:00 run was missed and this is the
    -- catch-up) must not be told "your wird is ready".
    and a.status = 'pending'
    and g.status = 'active'
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

revoke all on function public.enqueue_wird_notifications(date, boolean) from public;
grant execute on function public.enqueue_wird_notifications(date, boolean)
  to service_role;

-- ---------------------------------------------------------------------------
-- 4. The dispatcher prunes again after it enqueues.
-- ---------------------------------------------------------------------------
drop function if exists public.dispatch_notifications(timestamptz);

create or replace function public.dispatch_notifications(
  p_now timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  damascus timestamp := (coalesce(p_now, now()) at time zone 'Asia/Damascus');
  today date := damascus::date;
  hh integer := extract(hour from damascus)::integer;
  paused boolean;
  created integer := 0;
  pending integer;
begin
  perform public.prune_notifications(p_now);

  select coalesce(f.enabled, false) into paused
  from public.feature_flags f where f.key = 'notifications_paused';
  paused := coalesce(paused, false);

  -- Catch up a missed 06:00 distribution (PRD §16.16): without it there are no
  -- assignments, so the day would be lost. `distribute_daily_wird` is idempotent
  -- and records its watermark.
  if hh >= 6 and coalesce(
       (select s.last_day from public.job_state s where s.job = 'distribute'),
       '0001-01-01'::date
     ) < today then
    perform public.distribute_daily_wird();
  end if;

  -- Today's wird: due at 06:00, once a day, and still catch-up-able later the
  -- same day if the 06:00 run was missed.
  --
  -- The watermark is what makes this safe. The old guard asked "does any
  -- wird row exist for today?" — a global question: if a row ever went
  -- missing (a prune, a manual delete, a bug) the next run treated the whole
  -- day as un-sent and pushed the wird to every member a second time.
  if hh >= 6 and coalesce(
       (select s.last_day from public.job_state s
         where s.job = 'wird_notifications'),
       '0001-01-01'::date
     ) < today then
    created := created + public.enqueue_wird_notifications(today, hh >= 7);
    insert into public.job_state (job, last_day, updated_at)
    values ('wird_notifications', today, now())
    on conflict (job) do update
      set last_day = excluded.last_day, updated_at = now();
  end if;

  -- Apply the pause only after queueing, so this run cannot enqueue a kind the
  -- pause is meant to stop. The 06:00 wird is essential and stays (PRD §12.5);
  -- the afternoon and evening reminders are no longer the server's to send —
  -- they are the device's own schedule now (Stage C).
  if paused then
    update public.notifications_log
      set status = 'skipped', error = 'paused'
      where status = 'pending' and type = 'friend_finished';
  end if;

  -- Prune *again*, after the enqueues: `prune_notifications` marks a pending
  -- wird/afternoon/warning row skipped when the member's assignment for that
  -- day is already completed. On a late catch-up run the fresh wird rows for
  -- members who finished hours ago are created above, after the first prune —
  -- without this second pass they would sit pending and go out.
  perform public.prune_notifications(p_now);

  select count(*) into pending
  from public.notifications_log where status = 'pending';
  if pending > 0 then
    perform public.poke_notifier();
  end if;

  insert into public.job_state (job, last_day, updated_at)
  values ('notifications', today, now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return created;
end;
$fn$;

revoke all on function public.dispatch_notifications(timestamptz) from public;
grant execute on function public.dispatch_notifications(timestamptz)
  to service_role;