-- The wird pointer's integrity — a group's first page is a fact, not a guess.
--
-- Two production reports, one class of defect (owner, 2026-12-15):
--
--   1. A creator made a group whose wird starts at page 22 (5 a day) and saw
--      **1→26** while a member who joined later saw 22→26.
--   2. An admin moved the start from 22 to 20 and nothing changed — 22→26
--      stayed, and the app called the member «متقدم» (ahead).
--
-- Both have the same root cause: the schema recorded where the group's reading
-- had **reached** (`current_group_page`) but never where its khatmah
-- **begins**, and `personal_page_pointer` was written as `0` at creation while
-- the join path wrote it as the group's page. So:
--
--   * the creator's pointer meant "I have read nothing" — pages 1–21 were
--     offered back to them as a backlog even though they are not part of this
--     group's khatmah at all (`start = 1`, `end = 21 + 5 = 26`);
--   * an edit moved the front line but left every pointer alone, so a member
--     parked at 21 was suddenly "2 pages ahead" of a group at 19 and kept
--     reading 22→26 for ever instead of 20→24.
--
-- The fix is one recorded fact — `groups.khatmah_start_page` — plus one rule:
-- **a member parked at the khatmah's beginning is parked at the new beginning;
-- anyone who has read past the beginning keeps their reading, but nobody is
-- ever left behind a forward move.** That is applied on every start-page edit,
-- on creation, on a khatmah restart, and once as a repair of existing rows.
--
-- Deliberately small: one column, one backfill, one repair function, and four
-- function bodies that already owned the pointer (`create_group`,
-- `update_group`, `refresh_today_assignments`, `distribute_daily_wird`) plus
-- `restart_khatmah`. No new clock, no job, no cron, no change to the points
-- economy, the ledger or the streak rules, and no client signature break:
-- `create_group` gains a **defaulted** fourth parameter, so every shipped call
-- resolves exactly as before.
--
-- Applied to production. Idempotent on purpose — `add column if not exists`,
-- `create or replace`, `drop trigger if exists` — so re-running it is a no-op.

-- ===========================================================================
-- 1. The missing fact: where this khatmah begins
-- ===========================================================================
alter table public.groups
  add column if not exists khatmah_start_page integer not null default 1;

-- A group that has never named one begins at 1, which is what every group
-- created before this column did. The CHECK is added separately so a re-run
-- cannot fail on a constraint that already exists.
do $ddl$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'groups_khatmah_start_page_check'
      and conrelid = 'public.groups'::regclass
  ) then
    alter table public.groups
      add constraint groups_khatmah_start_page_check
      check (khatmah_start_page between 1 and 604);
  end if;
end;
$ddl$;

comment on column public.groups.khatmah_start_page is
  'The page this khatmah begins at. `current_group_page` is where it has reached; this is where it started, and it is what keeps a member''s pointer from being measured against pages the khatmah never contained.';

-- ===========================================================================
-- 2. Existing groups: infer the start they already have
-- ===========================================================================
-- The earliest due portion ever handed out in the *current* khatmah is that
-- khatmah's first page: `due_start_page` is the group's own portion start
-- (`current_group_page + 1` on the day it was written), so its minimum over the
-- khatmah is exactly the start page. Groups with no rows yet, or whose rows
-- predate `due_start_page`, keep 1 — the value they were created with.
update public.groups g
   set khatmah_start_page = coalesce((
         select min(a.due_start_page)
         from public.daily_assignments a
         where a.group_id = g.id
           and a.due_start_page is not null
           and (g.khatmah_started_at is null
                or a.assignment_date
                   >= (g.khatmah_started_at at time zone 'Asia/Damascus')::date)
       ), 1)
 where g.khatmah_start_page = 1
   and coalesce((
         select min(a.due_start_page)
         from public.daily_assignments a
         where a.group_id = g.id
           and a.due_start_page is not null
           and (g.khatmah_started_at is null
                or a.assignment_date
                   >= (g.khatmah_started_at at time zone 'Asia/Damascus')::date)
       ), 1) > 1;

-- Never above the front line: a start beyond today's portion would be a group
-- that skipped its own first day.
update public.groups
   set khatmah_start_page = least(khatmah_start_page, current_group_page + 1)
 where khatmah_start_page > current_group_page + 1;

-- ===========================================================================
-- 3. The one-time repair, as a function so it can be proved and re-run
-- ===========================================================================
-- Two moves, and both are conservative on purpose:
--
--   (a) **Lift** any pointer below the khatmah's first page. A member who
--       "had read nothing" in a group that begins at 22 was being offered
--       pages 1–21, which are not this khatmah. Provably safe: no correct row
--       can sit before the khatmah it belongs to.
--
--   (b) **Park** any pointer above it that is backed by **no reading at all** —
--       no completed wird, no completed bid, no pages reset — because that
--       value can only have come from the start-page seed. A member who has
--       genuinely read past the start keeps their pointer, even if that makes
--       them look «متقدم»: they are.
--
-- Then today's still-pending rows are recomputed, so the repaired pointer is
-- what the member actually sees. A settled day is history and is never touched.
create or replace function public.repair_khatmah_start_pointers()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  touched integer := 0;
  step integer;
begin
  -- (a) below the khatmah's first page
  update public.group_members m
     set personal_page_pointer = g.khatmah_start_page - 1
    from public.groups g
   where g.id = m.group_id
     and g.status = 'active'
     and not m.is_banned
     and m.personal_page_pointer < g.khatmah_start_page - 1;
  get diagnostics step = row_count;
  touched := touched + step;

  -- (b) above it, with nothing read to back it
  update public.group_members m
     set personal_page_pointer = g.khatmah_start_page - 1
    from public.groups g
   where g.id = m.group_id
     and g.status = 'active'
     and not m.is_banned
     and m.personal_page_pointer > g.khatmah_start_page - 1
     and not exists (
       select 1 from public.daily_assignments a
        where a.group_id = m.group_id
          and a.user_id = m.user_id
          and a.status = 'completed'
          and a.end_page > g.khatmah_start_page - 1
     )
     and not exists (
       select 1 from public.bids b
        where b.group_id = m.group_id
          and b.user_id = m.user_id
          and b.status = 'completed'
          and b.bid_end_page > g.khatmah_start_page - 1
     )
     and not exists (
       select 1 from public.member_resets r
        where r.group_id = m.group_id
          and r.user_id = m.user_id
     );
  get diagnostics step = row_count;
  touched := touched + step;

  -- (c) today's open rows follow the repaired pointer
  if touched > 0 then
    perform public.refresh_today_assignments(g.id) from public.groups g
     where g.status = 'active';
  end if;

  return touched;
end;
$fn$;

revoke all on function public.repair_khatmah_start_pointers()
  from public, anon, authenticated;

comment on function public.repair_khatmah_start_pointers() is
  'One-time, idempotent repair of pointers that were seeded before `khatmah_start_page` existed: lifts a pointer below the khatmah''s first page, and parks one that sits above it with no completed wird, bid or reset behind it. Never lowers a pointer that has real reading behind it.';

-- ===========================================================================
-- 4. `refresh_today_assignments` also records where the wird was issued from
-- ===========================================================================
-- Without this an undo after a re-base would restore the *old* pointer, which
-- is how a rewound day would come back read.
create or replace function public.refresh_today_assignments(p_group uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
  touched integer;
begin
  select * into grp
  from public.groups
  where id = p_group and status = 'active';

  -- Nothing to hand out: an unknown/ended group, or a closed khatmah (the
  -- 06:00 pass hands out nothing at 604 either).
  if grp.id is null or grp.current_group_page >= 604 then
    return 0;
  end if;

  -- The same range the 06:00 pass writes, recomputed from the group's new
  -- pointer and page count. Only a pending row: a settled day is history.
  update public.daily_assignments a
    set start_page = greatest(m.personal_page_pointer + 1,
                              grp.khatmah_start_page),
        end_page = least(
          greatest(m.personal_page_pointer, grp.current_group_page)
            + grp.pages_per_day,
          604
        ),
        due_start_page = grp.current_group_page + 1,
        due_end_page = least(
          grp.current_group_page + grp.pages_per_day,
          604
        ),
        -- The memory undo restores. It follows the recomputed range, or an
        -- undo would put the pointer back where it was before the edit.
        start_pointer = m.personal_page_pointer
    from public.group_members m
   where a.group_id = grp.id
     and a.assignment_date = today
     and a.status = 'pending'
     and m.group_id = a.group_id
     and m.user_id = a.user_id
     and not m.is_banned
     -- A member who finished the mushaf has nothing left to assign.
     and m.personal_page_pointer < 604;

  get diagnostics touched = row_count;
  return touched;
end;
$fn$;

revoke all on function public.refresh_today_assignments(uuid)
  from public, anon, authenticated;

-- ===========================================================================
-- 5. Creation honours a start page
-- ===========================================================================
-- The fourth parameter is **defaulted**, so `create_group(name, pages)` and
-- `create_group(name, pages, type)` keep resolving exactly as they did.
--
-- The three-argument function is dropped first, not replaced: two candidate
-- shapes that both accept three arguments is an ambiguous call, and Postgres
-- refuses it (“function … is not unique”). With only this one shape left, a
-- two-, three- or four-argument call each resolves uniquely through the
-- defaults — which is also how PostgREST matches by parameter name.
drop function if exists public.create_group(text, integer, text);

create or replace function public.create_group(
  p_name text,
  p_pages_per_day integer,
  p_type text default 'private',
  p_start_page integer default 1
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
  if p_start_page is null or p_start_page not between 1 and 604 then
    raise exception 'invalid_start_page' using errcode = '22023';
  end if;

  perform public.ensure_profile(me);

  select count(*) into admin_groups
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role in ('owner', 'admin')
    and g.status = 'active' and not m.is_banned;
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
    current_group_page, khatmah_start_page, admin_id, status
  )
  values (
    btrim(p_name),
    p_type,
    case when p_type = 'public' then 'open' else 'approval' end,
    new_code, p_pages_per_day,
    -- The front line starts at the page *before* the first page to read.
    p_start_page - 1,
    p_start_page,
    me, 'active'
  )
  returning * into created;

  -- The creator is parked at the khatmah's beginning, exactly like a member
  -- who joins later. This is the line that was `0` and produced 1→26.
  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (created.id, me, 'owner', created.khatmah_start_page - 1, 0);

  insert into public.streaks (user_id, group_id)
  values (me, created.id)
  on conflict do nothing;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page
  )
  values (
    created.id, me, (now() at time zone 'Asia/Damascus')::date,
    created.khatmah_start_page,
    least(created.khatmah_start_page + created.pages_per_day - 1, 604),
    created.khatmah_start_page,
    least(created.khatmah_start_page + created.pages_per_day - 1, 604)
  )
  on conflict (group_id, user_id, assignment_date) do nothing;

  return created;
end;
$fn$;

revoke all on function public.create_group(text, integer, text, integer)
  from public, anon;
grant execute on function public.create_group(text, integer, text, integer)
  to authenticated;

comment on function public.create_group(text, integer, text, integer) is
  'Creates a group with the caller as owner. `p_start_page` is the page this khatmah begins at (default 1, so every shipped call keeps working); the creator is parked one page before it, exactly like a member who joins later, so the first wird is the khatmah''s own first range and never a backlog from page 1.';

-- ===========================================================================
-- 6. An edit re-bases the khatmah
-- ===========================================================================
create or replace function public.update_group(
  p_group uuid,
  p_name text default null,
  p_pages integer default null,
  p_join_policy text default null,
  p_max_members integer default null,
  p_encourage boolean default null,
  p_bidding boolean default null,
  p_freeze boolean default null,
  p_ranking boolean default null,
  p_icon_name text default null,
  p_cover integer default null,
  p_picture_url text default null,
  p_start_page integer default null
)
returns public.groups
language plpgsql
security definer
set search_path to ''
as $function$
declare
  updated public.groups;
  clean_name text := nullif(btrim(coalesce(p_name, '')), '');
  cur public.groups;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  -- The row is locked for the rest of the transaction: two admins saving at the
  -- same moment serialise here, so the second sees the first one's re-base and
  -- cannot classify a parked pointer against a stale start page.
  select * into cur from public.groups where id = p_group for update;
  if cur.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  if p_name is not null
     and (clean_name is null or char_length(clean_name) not between 2 and 40) then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages is not null and p_pages not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;
  if p_start_page is not null and p_start_page not between 1 and 604 then
    raise exception 'invalid_start_page' using errcode = '22023';
  end if;
  if p_join_policy is not null
     and p_join_policy not in ('open', 'code', 'approval') then
    raise exception 'invalid_policy' using errcode = '22023';
  end if;

  -- A group admin self-serves up to 10. Above that is the app admin's decision
  -- (through a member-limit request), but a limit already granted must be
  -- keepable: refusing it here made every later settings save fail.
  if p_max_members is not null
     and p_max_members not between 2 and greatest(10, cur.max_members) then
    raise exception 'limit_requires_request' using errcode = 'P0001';
  end if;

  -- Moving the start page re-bases the khatmah for everyone, and it is done
  -- **before** the group row is written, so it can still read the old start.
  --
  --   * a member parked at the old beginning (`<= old start - 1`) is parked at
  --     the new one — this is the creator whose pointer was 0, and the joiner
  --     who was seeded at 22 before the group was rewound to 20;
  --   * anyone who has read past the old beginning keeps their reading, but is
  --     never left behind a forward move.
  --
  -- A day that is already settled is not history to rewrite: its row is left
  -- alone by `refresh_today_assignments` below, and the pointer keeps whatever
  -- that member actually read to.
  if p_start_page is not null then
    update public.group_members m
       set personal_page_pointer = case
             when m.personal_page_pointer <= cur.khatmah_start_page - 1
               then p_start_page - 1
             else greatest(m.personal_page_pointer, p_start_page - 1)
           end
     where m.group_id = p_group
       and not m.is_banned;
  end if;

  update public.groups g
    set name = coalesce(clean_name, g.name),
        pages_per_day = coalesce(p_pages, g.pages_per_day),
        -- `current_group_page` is the last page already handed out, so a
        -- "start from page N" is stored as N - 1. It is never 0 here because
        -- the parameter is validated above.
        current_group_page = case
          when p_start_page is null then g.current_group_page
          else p_start_page - 1
        end,
        khatmah_start_page = case
          when p_start_page is null then g.khatmah_start_page
          else p_start_page
        end,
        join_policy = coalesce(p_join_policy, g.join_policy),
        type = case
                 when p_join_policy is null then g.type
                 when p_join_policy = 'open' then 'public'
                 else 'private'
               end,
        max_members = coalesce(p_max_members, g.max_members),
        encourage_on = coalesce(p_encourage, g.encourage_on),
        bidding_on = coalesce(p_bidding, g.bidding_on),
        freeze_on = coalesce(p_freeze, g.freeze_on),
        ranking_on = coalesce(p_ranking, g.ranking_on),
        icon_name = coalesce(p_icon_name, g.icon_name),
        cover = coalesce(p_cover, g.cover),
        picture_url = coalesce(p_picture_url, g.picture_url)
    where g.id = p_group and g.status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  -- The wird changed: today's unread range follows in the same transaction, so
  -- Today can never show the range the old settings produced.
  if p_pages is not null or p_start_page is not null then
    perform public.refresh_today_assignments(updated.id);
  end if;

  return updated;
end;
$function$;

revoke all on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) from public;
grant execute on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) to authenticated;

-- ===========================================================================
-- 7. The 06:00 pass can never hand out a page before the khatmah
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
    -- The floor is a safety net, not a rule: after a re-base no pointer sits
    -- below the khatmah, so it never fires on a healthy row.
    greatest(m.personal_page_pointer + 1, g.khatmah_start_page),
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
-- 8. A new khatmah begins at page 1, whatever the old one began at
-- ===========================================================================
create or replace function public.restart_khatmah(p_group uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  g public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into g
  from public.groups
  where id = p_group and status = 'active'
  for update;
  if g.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  if g.current_group_page < 604 then
    raise exception 'khatmah_not_finished' using errcode = 'P0001';
  end if;

  update public.group_members
    set personal_page_pointer = 0
    where group_id = p_group and not is_banned;

  update public.groups
    set current_group_page = 0,
        -- A new khatmah is a new beginning: page 1, not the old khatmah's
        -- start page (a group that began at 22 does not begin the next one
        -- at 22).
        khatmah_start_page = 1,
        khatmah_number = khatmah_number + 1,
        khatmah_started_at = now()
    where id = p_group
    returning * into g;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where group_id = p_group and status = 'active';

  delete from public.daily_assignments
    where group_id = p_group and assignment_date = today
      and status = 'pending';

  return g;
end;
$fn$;

-- ===========================================================================
-- 9. The repair, once
-- ===========================================================================
select public.repair_khatmah_start_pointers();