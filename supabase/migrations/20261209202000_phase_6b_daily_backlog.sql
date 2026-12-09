-- Phase 6b — the daily backlog: everyone reads toward the same finish line.
--
-- The hole this closes: the 06:00 job used to end each member's wird at
-- `personal_page_pointer + pages_per_day`, so a missed day was re-offered for
-- ever and the member never caught up with the group. With 20 pages a day, one
-- miss put them permanently 20 pages behind: the khatmah reached page 604 while
-- they were still on 40.
--
-- The rule now: a member's wird ends where **the group's portion for today**
-- ends, so whatever they still owe is prepended to it as one contiguous range.
-- One "I finished" clears the whole backlog, and everybody's last day is the
-- group's last day.
--
--   start = personal_pointer + 1
--   end   = least( greatest(personal_pointer, group_page) + pages_per_day, 604 )
--
-- The `greatest` is what keeps §10.2 intact: a member who read ahead (a bid) has
-- a pointer past the group's, and gets *their* next unread pages — never a day
-- off — until they finish or the group catches up.
--
-- Points (owner's decision, 2026-12-09): owed pages earn nothing. Only the
-- day's due portion and a voluntary bid's extra pages are billed, so missing can
-- never pay; `pages_read` still records the real number for statistics.

-- ===========================================================================
-- 1. The day's due portion, next to what the member actually owes
-- ===========================================================================
alter table public.daily_assignments
  add column due_start_page integer,
  add column due_end_page integer;

-- Legacy rows: the whole assignment was the day's portion.
update public.daily_assignments
  set due_start_page = start_page, due_end_page = end_page
  where due_start_page is null;

alter table public.daily_assignments
  add constraint daily_assignments_due_check check (
    (due_start_page is null and due_end_page is null)
    or (
      due_start_page between 1 and 604
      and due_end_page between 1 and 604
      and due_start_page <= due_end_page
    )
  );

-- ===========================================================================
-- 2. The 06:00 distribution
-- ===========================================================================
create or replace function public.distribute_daily_wird()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page
  )
  select
    g.id,
    m.user_id,
    (now() at time zone 'Asia/Damascus')::date,
    m.personal_page_pointer + 1,
    -- Everything unread up to the end of today's portion: backlog + today.
    least(
      greatest(m.personal_page_pointer, g.current_group_page)
        + g.pages_per_day,
      604
    ),
    g.current_group_page + 1,
    least(g.current_group_page + g.pages_per_day, 604)
  from public.groups g
  join public.group_members m
    on m.group_id = g.id and not m.is_banned
  where g.status = 'active'
    -- A closed khatmah (page 604) hands out nothing until it is restarted.
    and g.current_group_page < 604
    and m.personal_page_pointer < 604
  on conflict (group_id, user_id, assignment_date) do nothing;

  get diagnostics created = row_count;

  insert into public.job_state (job, last_day, updated_at)
  values ('distribute', (now() at time zone 'Asia/Damascus')::date, now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return created;
end;
$fn$;

-- ===========================================================================
-- 3. Points: the portion and the bid are billed, the backlog is not
-- ===========================================================================
create or replace function public.recompute_day_points(
  p_group uuid,
  p_day date
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  previous uuid[];
begin
  select coalesce(array_agg(user_id), '{}'::uuid[]) into previous
  from public.points_ledger
  where group_id = p_group and day = p_day and source = 'daily';

  delete from public.points_ledger
  where group_id = p_group and day = p_day and source = 'daily';

  insert into public.points_ledger (
    user_id, group_id, day, pages_read, pages_points, speed_points,
    bonus_points, total_points, finish_rank, finished_at, source
  )
  select
    t.user_id,
    p_group,
    p_day,
    t.pages,
    (t.billable + t.bid_pages) * 10,
    case t.rank when 1 then 40 when 2 then 30 when 3 then 20 else 10 end,
    t.bonus,
    (t.billable + t.bid_pages) * 10
      + case t.rank when 1 then 40 when 2 then 30 when 3 then 20 else 10 end
      + t.bonus,
    t.rank,
    t.finished_at,
    'daily'
  from (
    select
      r.user_id,
      r.pages,
      r.billable,
      r.bid_pages,
      r.finished_at,
      row_number() over (order by r.finished_at, r.user_id) as rank,
      case
        when (r.finished_at at time zone 'Asia/Damascus')::time < time '12:00'
          then 20
        else 0
      end as bonus
    from (
      select
        a.user_id,
        -- What they actually read (statistics, the certificate).
        (a.end_page - a.start_page + 1) + coalesce(b.bid_pages, 0) as pages,
        -- What is billed: the assignment minus the pages owed before today's
        -- portion. A member who is ahead has nothing owed, so it is their
        -- whole assignment.
        greatest(
          (a.end_page - a.start_page + 1)
            - greatest(
                0,
                coalesce(a.due_start_page, a.start_page) - a.start_page
              ),
          0
        ) as billable,
        coalesce(b.bid_pages, 0) as bid_pages,
        greatest(a.completed_at, coalesce(b.completed_at, a.completed_at))
          as finished_at
      from public.daily_assignments a
      join public.group_members m
        on m.group_id = a.group_id
       and m.user_id = a.user_id
       and not m.is_banned
      left join (
        select assignment_id, extra_pages as bid_pages, completed_at
        from public.bids
        where status = 'completed' and day = p_day
      ) b on b.assignment_id = a.id
      where a.group_id = p_group
        and a.assignment_date = p_day
        and a.status = 'completed'
        and a.completed_at is not null
    ) r
  ) t;

  -- Refresh the freeze hint for everyone who gained (or lost) points today.
  perform public.enqueue_freeze_available(u.user_id)
  from (
    select distinct user_id
    from public.points_ledger
    where group_id = p_group and day = p_day and source = 'daily'
    union
    select unnest(previous)
  ) u;
end;
$fn$;
-- ===========================================================================
-- 4. Joining mid-khatmah, and creating a group: today's portion is the due part
-- ===========================================================================


-- ===========================================================================
-- 7. Creating a group carries the setting; changing it is one RPC
-- ===========================================================================
create or replace function public.create_group(
  p_name text,
  p_pages_per_day int,
  p_type text default 'private'
)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  new_code text;
  created public.groups;
  admin_groups int;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(me) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 60 then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages_per_day is null or p_pages_per_day not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;
  if p_type is null or p_type not in ('private', 'public') then
    raise exception 'invalid_type' using errcode = '22023';
  end if;

  perform public.ensure_profile(me);

  select count(*) into admin_groups
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role = 'admin' and g.status = 'active'
    and not m.is_banned;
  if admin_groups >= 3 then
    raise exception 'too_many_admin_groups' using errcode = 'P0001';
  end if;

  loop
    new_code := public.generate_invite_code();
    exit when not exists (
      select 1 from public.groups g where g.invite_code = new_code
    );
  end loop;

  insert into public.groups (
    name, type, join_policy, invite_code, pages_per_day,
    current_group_page, admin_id, status
  )
  values (
    btrim(p_name),
    p_type,
    case when p_type = 'public' then 'open' else 'approval' end,
    new_code, p_pages_per_day, 0, me, 'active'
  )
  returning * into created;

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (created.id, me, 'admin', 0, 0);

  insert into public.streaks (user_id, group_id)
  values (me, created.id)
  on conflict do nothing;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page
  )
  values (
    created.id, me, (now() at time zone 'Asia/Damascus')::date,
    1, least(created.pages_per_day, 604),
    1, least(created.pages_per_day, 604)
  )
  on conflict (group_id, user_id, assignment_date) do nothing;

  return created;
end;
$fn$;

-- Phase 5b — join by moderator approval.
--
-- The owner's rule: a public group is joined straight from the list, and a
-- private group is joined with its invite code *and the moderator's approval*.
-- The moderator switches between the modes the same way they already switch
-- between private and public.
--
-- A group therefore has one setting, `join_policy`:
--
--   open      — public: it shows in the list and anyone joins immediately
--   approval  — private: the code opens a request, the moderator decides
--   code      — private: the code joins immediately (the previous behaviour,
--               kept so an admin who wants it is not forced into approval)
--
-- `type` (private/public) stays as the PRD's field and is kept in step by a
-- constraint, so nothing that reads `type = 'public'` has to change.

-- ===========================================================================
-- 1. The setting
-- ===========================================================================
alter table public.groups
  add column join_policy text not null default 'approval'
    check (join_policy in ('open', 'code', 'approval'));

update public.groups
  set join_policy = case when type = 'public' then 'open' else 'approval' end;

alter table public.groups
  add constraint groups_join_policy_type_check
    check ((join_policy = 'open') = (type = 'public'));

-- ===========================================================================
-- 2. Join requests
-- ===========================================================================
create table public.join_requests (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  requested_at timestamptz not null default now(),
  decided_by uuid references public.profiles (id) on delete set null,
  decided_at timestamptz
);

-- One live request per person per group; decided rows stay as history.
create unique index join_requests_pending_idx
  on public.join_requests (group_id, user_id) where status = 'pending';

create index join_requests_group_idx
  on public.join_requests (group_id, status, requested_at desc);
create index join_requests_user_idx
  on public.join_requests (user_id, status, requested_at desc);

alter table public.join_requests enable row level security;
revoke all on public.join_requests from anon, authenticated;

-- ===========================================================================
-- 3. Notification kinds
-- ===========================================================================
alter table public.notifications_log
  drop constraint notifications_log_type_check;

alter table public.notifications_log
  add constraint notifications_log_type_check check (
    type in (
      'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
      'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
      'member_joined', 'member_left', 'member_kicked', 'member_banned',
      'report_received', 'join_requested', 'join_approved', 'join_rejected'
    )
  );

-- ===========================================================================
-- 4. The membership core now takes the person being added.
--
-- Approval is decided by the moderator, so the member being added is not
-- `auth.uid()`; every path (code, public list, approval) goes through this one
-- function with the right user.
-- ===========================================================================
drop function if exists public.join_group_core(uuid);

create or replace function public.join_group_core(p_group uuid, p_user uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  member_count int;
  member_of int;
  start_pg int;
  end_pg int;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
  joiner_name text;
begin
  if p_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  select * into grp
  from public.groups g
  where g.id = p_group and g.status = 'active'
  for update;
  if grp.id is null then
    raise exception 'invalid_group' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user and m.is_banned
  ) then
    raise exception 'banned' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user
  ) then
    return grp;  -- already a member: idempotent
  end if;

  perform public.ensure_profile(p_user);

  select count(*) into member_count
  from public.group_members m
  where m.group_id = grp.id and not m.is_banned;
  if member_count >= 10 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  select count(*) into member_of
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user and m.role = 'member' and g.status = 'active'
    and not m.is_banned;
  if member_of >= 5 then
    raise exception 'too_many_groups' using errcode = 'P0001';
  end if;

  start_pg := grp.current_group_page + 1;
  end_pg := least(start_pg + grp.pages_per_day - 1, 604);

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, p_user, 'member', grp.current_group_page, 0);

  insert into public.streaks (user_id, group_id)
  values (p_user, grp.id)
  on conflict do nothing;

  if start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page,
      due_start_page, due_end_page
    )
    values (grp.id, p_user, syria_today, start_pg, end_pg, start_pg, end_pg)
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  -- Any request this person had for this group is settled by them joining.
  update public.join_requests
    set status = 'approved', decided_at = now()
    where group_id = grp.id and user_id = p_user and status = 'pending';

  select display_name into joiner_name from public.profiles where id = p_user;
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    m.user_id, grp.id, 'member_joined',
    'member_joined:' || grp.id || ':' || p_user || ':' || m.user_id,
    syria_today,
    jsonb_build_object('name', joiner_name, 'group', grp.name)
  from public.group_members m
  where m.group_id = grp.id and m.user_id <> p_user and not m.is_banned
  on conflict (dedupe_key) do nothing;

  return grp;
end;
$fn$;
