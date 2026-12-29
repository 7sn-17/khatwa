-- Reader backlog carry (owner, 2026-12-29).
--
-- The reader's current page moves both ways, but next day's assignment used
-- the furthest personal pointer. A stale saved Mushaf page opened inside a
-- wide backlog (e.g. page 89) could therefore advance the pointer to 89 while
-- the member actually stopped at 37; the next morning the backlog 38..89 was
-- gone and Today showed only 90..94.
--
-- The daily assignment now starts from the last page the member actually
-- stopped on:
--   * a pending/missed/frozen day carries its `current_page` (when set),
--     otherwise the page before its own `start_page`;
--   * a completed day keeps the trusted pointer (including any completed bid);
--   * a brand-new member falls back to the personal pointer.
-- The trust rule («أنهيت وردي» credits the whole assignment and advances the
-- pointer) is untouched. The one-time repair below fixes today's already
-- created rows that were built from the stale pointer.

create or replace function public.member_progress_base(
  p_group uuid,
  p_user uuid,
  p_before date default null
)
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(
    (
      select case
        when a.status = 'completed' then greatest(
          coalesce(m.personal_page_pointer, 0), 0
        )
        when a.current_page is not null then greatest(a.current_page, 0)
        else greatest(coalesce(a.start_page, 1) - 1, 0)
      end
      from public.daily_assignments a
      join public.group_members m
        on m.group_id = a.group_id and m.user_id = a.user_id
      where a.group_id = p_group
        and a.user_id = p_user
        and (p_before is null or a.assignment_date < p_before)
      order by a.assignment_date desc
      limit 1
    ),
    (
      select greatest(coalesce(m.personal_page_pointer, 0), 0)
      from public.group_members m
      where m.group_id = p_group and m.user_id = p_user
    ),
    0
  );
$fn$;

revoke all on function public.member_progress_base(uuid, uuid, date)
  from public, anon, authenticated;

create or replace function public.distribute_daily_wird()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, start_pointer
  )
  select
    g.id,
    m.user_id,
    today,
    greatest(b.base_page + 1, g.khatmah_start_page),
    least(
      greatest(b.base_page, g.current_group_page) + g.pages_per_day,
      604
    ),
    g.current_group_page + 1,
    least(g.current_group_page + g.pages_per_day, 604),
    b.base_page
  from public.groups g
  join public.group_members m
    on m.group_id = g.id and not m.is_banned
  cross join lateral (
    select greatest(
      public.member_progress_base(g.id, m.user_id, today),
      g.khatmah_start_page - 1,
      0
    ) as base_page
  ) b
  where g.status = 'active'
    and g.current_group_page < 604
    and b.base_page < 604
  on conflict (group_id, user_id, assignment_date) do nothing;

  get diagnostics created = row_count;

  insert into public.job_state (job, last_day, updated_at)
  values ('distribute', today, now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return created;
end;
$fn$;

revoke all on function public.distribute_daily_wird() from public, anon;
grant execute on function public.distribute_daily_wird() to authenticated;

create or replace function public.my_today_assignment(p_group uuid)
returns setof public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, start_pointer
  )
  select
    g.id,
    m.user_id,
    today,
    greatest(b.base_page + 1, g.khatmah_start_page),
    least(
      greatest(b.base_page, g.current_group_page) + g.pages_per_day,
      604
    ),
    g.current_group_page + 1,
    least(g.current_group_page + g.pages_per_day, 604),
    b.base_page
  from public.groups g
  join public.group_members m
    on m.group_id = g.id and m.user_id = me and not m.is_banned
  cross join lateral (
    select greatest(
      public.member_progress_base(g.id, m.user_id, today),
      g.khatmah_start_page - 1,
      0
    ) as base_page
  ) b
  where g.id = p_group
    and g.status = 'active'
    and g.current_group_page < 604
    and b.base_page < 604
  on conflict (group_id, user_id, assignment_date) do nothing;

  return query
  select a.*
  from public.daily_assignments a
  where a.group_id = p_group
    and a.user_id = me
    and a.assignment_date = today;
end;
$fn$;

revoke all on function public.my_today_assignment(uuid) from public, anon;
grant execute on function public.my_today_assignment(uuid) to authenticated;

create or replace function public.join_group_core(p_group uuid, p_user uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  member_count int;
  cur_group uuid;
  up public.user_progress;
  block jsonb;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
  joiner_name text;
  base_pg int;
  start_pg int;
  end_pg int;
  today_assignment uuid;
begin
  if p_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  perform public.ensure_profile(p_user);
  perform pg_advisory_xact_lock(
    hashtextextended('khatwa:user:' || p_user::text, 0)
  );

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
    where m.group_id = grp.id and m.user_id = p_user and not m.is_banned
  ) then
    return grp;
  end if;

  select count(*) into member_count
  from public.group_members m
  where m.group_id = grp.id and not m.is_banned;
  if member_count >= grp.max_members then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  block := public.join_block_pages(grp.id, p_user);
  if (block ->> 'blocked')::boolean then
    raise exception 'ahead_of_group:%:%',
      block ->> 'user_page', block ->> 'group_page'
      using errcode = 'P0001';
  end if;

  up := public.ensure_user_progress(p_user);

  select m.group_id into cur_group
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user and not m.is_banned and g.status = 'active'
  limit 1;
  if cur_group is not null and cur_group <> grp.id then
    perform public.leave_group_internal(p_user, cur_group, null, true);
  end if;

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, p_user, 'member', up.page_pointer, up.personal_streak);

  insert into public.streaks (
    user_id, group_id, personal_streak, last_personal_completed_date
  )
  values (p_user, grp.id, up.personal_streak, up.last_completed_day)
  on conflict (user_id, group_id) do update
    set personal_streak = excluded.personal_streak,
        last_personal_completed_date = excluded.last_personal_completed_date;

  base_pg := greatest(
    public.member_progress_base(grp.id, p_user, syria_today),
    grp.khatmah_start_page - 1,
    0
  );
  start_pg := greatest(base_pg + 1, grp.khatmah_start_page);
  end_pg := least(
    greatest(base_pg, grp.current_group_page) + grp.pages_per_day,
    604
  );
  if grp.current_group_page < 604 and base_pg < 604
     and start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page,
      due_start_page, due_end_page, start_pointer
    )
    values (
      grp.id, p_user, syria_today, start_pg, end_pg,
      grp.current_group_page + 1,
      least(grp.current_group_page + grp.pages_per_day, 604),
      base_pg
    )
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  select a.id into today_assignment
  from public.daily_assignments a
  where a.group_id = grp.id and a.user_id = p_user
    and a.assignment_date = syria_today;

  -- Already-read pages ahead of the new group's current page count as bidding
  -- inside the new group, with no new points (they were credited before).
  if today_assignment is not null
     and up.page_pointer > grp.current_group_page then
    insert into public.transfer_advances (
      user_id, group_id, day, pages, start_page, end_page, created_at
    )
    values (
      p_user, grp.id, syria_today,
      up.page_pointer - grp.current_group_page,
      greatest(grp.current_group_page + 1, grp.khatmah_start_page),
      up.page_pointer,
      now()
    )
    on conflict (user_id, group_id, day) do update
      set pages = excluded.pages,
          start_page = excluded.start_page,
          end_page = excluded.end_page,
          created_at = now();
  end if;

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

revoke all on function public.join_group_core(uuid, uuid)
  from public, anon, authenticated;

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

  if grp.id is null or grp.current_group_page >= 604 then
    return 0;
  end if;

  with base as (
    select
      a.id,
      greatest(
        case
          when a.current_page is not null then a.current_page
          else m.personal_page_pointer
        end,
        grp.khatmah_start_page - 1,
        0
      ) as base_page
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
      and not m.is_banned
    where a.group_id = grp.id
      and a.assignment_date = today
      and a.status = 'pending'
  )
  update public.daily_assignments a
    set start_page = greatest(
          b.base_page + 1,
          grp.khatmah_start_page
        ),
        end_page = least(
          greatest(b.base_page, grp.current_group_page)
            + grp.pages_per_day,
          604
        ),
        due_start_page = grp.current_group_page + 1,
        due_end_page = least(
          grp.current_group_page + grp.pages_per_day,
          604
        ),
        start_pointer = b.base_page
    from base b
   where a.id = b.id
     and b.base_page < 604;

  get diagnostics touched = row_count;
  return touched;
end;
$fn$;

revoke all on function public.refresh_today_assignments(uuid)
  from public, anon, authenticated;

create or replace function public.repair_reader_backlog_carry()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  repaired integer := 0;
  r record;
  base_pg integer;
  new_start integer;
  new_end integer;
begin
  for r in
    select
      a.id, a.group_id, a.user_id, a.start_page, a.end_page,
      a.start_pointer, a.current_page,
      g.khatmah_start_page, g.current_group_page, g.pages_per_day,
      m.personal_page_pointer,
      public.member_progress_base(a.group_id, a.user_id, today) as prev_base
    from public.daily_assignments a
    join public.groups g
      on g.id = a.group_id and g.status = 'active'
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
      and not m.is_banned
    where a.assignment_date = today
      and a.status = 'pending'
      and a.current_page is null
      and exists (
        select 1 from public.daily_assignments pa
        where pa.group_id = a.group_id and pa.user_id = a.user_id
          and pa.assignment_date < a.assignment_date
      )
  loop
    base_pg := greatest(
      r.prev_base,
      r.khatmah_start_page - 1,
      0
    );
    new_start := greatest(base_pg + 1, r.khatmah_start_page);
    new_end := least(
      greatest(base_pg, r.current_group_page) + r.pages_per_day,
      604
    );
    if r.start_page = new_start
       and r.end_page = new_end
       and r.start_pointer = base_pg
       and r.personal_page_pointer <= base_pg then
      continue;
    end if;
    update public.daily_assignments
      set start_page = new_start,
          end_page = new_end,
          due_start_page = r.current_group_page + 1,
          due_end_page = least(
            r.current_group_page + r.pages_per_day,
            604
          ),
          start_pointer = base_pg
      where id = r.id;
    if r.personal_page_pointer > base_pg then
      update public.group_members
        set personal_page_pointer = base_pg
        where group_id = r.group_id
          and user_id = r.user_id
          and personal_page_pointer = r.personal_page_pointer;
      update public.user_progress
        set page_pointer = base_pg,
            updated_at = now()
        where user_id = r.user_id and page_pointer > base_pg;
    end if;
    repaired := repaired + 1;
  end loop;
  return repaired;
end;
$fn$;

revoke all on function public.repair_reader_backlog_carry()
  from public, anon, authenticated;

do $repair$
begin
  perform public.repair_reader_backlog_carry();
end;
$repair$;
