-- Phase 1.3 — daily wird and completion (PRD §7, §15.1–§15.2).

-- ---------------------------------------------------------------------------
-- Distribution (the 06:00 Asia/Damascus job, PRD §15.1). One batch insert for
-- every active member of every active group. Each member's wird is the pages
-- after their personal pointer, so it stays sequential (§7.1) and a bidder's
-- advance is respected (§10.2).
-- ---------------------------------------------------------------------------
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
    group_id, user_id, assignment_date, start_page, end_page
  )
  select
    g.id,
    m.user_id,
    (now() at time zone 'Asia/Damascus')::date,
    m.personal_page_pointer + 1,
    least(m.personal_page_pointer + g.pages_per_day, 604)
  from public.groups g
  join public.group_members m
    on m.group_id = g.id and not m.is_banned
  where g.status = 'active'
    and m.personal_page_pointer < 604
  on conflict (group_id, user_id, assignment_date) do nothing;

  get diagnostics created = row_count;
  return created;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Completion triggers (PRD §15.2). A completion marks its assignment done and
-- advances the reader's personal pointer so tomorrow's wird is the next unread
-- page (§7.1, §10.2). Deletion (undo) reverses both.
-- ---------------------------------------------------------------------------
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
    where id = a.id and status <> 'completed';

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, a.end_page)
    where group_id = a.group_id and user_id = a.user_id;

  return new;
end;
$fn$;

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

  -- Undo is same-day only (enforced by undo_wird), so no newer assignment
  -- exists; step the pointer back to just before this day's wird.
  update public.group_members
    set personal_page_pointer = a.start_page - 1
    where group_id = a.group_id and user_id = a.user_id
      and personal_page_pointer = a.end_page;

  return old;
end;
$fn$;

drop trigger if exists completions_mark_assignment on public.completions;
create trigger completions_mark_assignment
  after insert on public.completions
  for each row execute function public.on_completion_inserted();

drop trigger if exists completions_unmark_assignment on public.completions;
create trigger completions_unmark_assignment
  after delete on public.completions
  for each row execute function public.on_completion_deleted();

-- ---------------------------------------------------------------------------
-- Today's assignment, with "today" decided by the server (never the phone).
-- ---------------------------------------------------------------------------
create or replace function public.my_today_assignment(p_group uuid)
returns setof public.daily_assignments
language sql
stable
set search_path = ''
as $fn$
  select a.*
  from public.daily_assignments a
  where a.group_id = p_group
    and a.user_id = (select auth.uid())
    and a.assignment_date = (now() at time zone 'Asia/Damascus')::date;
$fn$;

-- ---------------------------------------------------------------------------
-- "I finished my wird" (PRD §7.4): one press, idempotent, server decides the
-- day. Offline finishes carry the real finish time; a future time is clamped.
-- ---------------------------------------------------------------------------
create or replace function public.complete_wird(
  p_assignment uuid,
  p_idempotency_key text,
  p_client_time timestamptz default null
)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
  effective timestamptz;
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

  -- Replay (double press, or an offline finish that already synced): success.
  if a.status = 'completed' then
    return a;
  end if;

  effective := coalesce(least(p_client_time, now()), now());
  if (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server,
    completed_at_client
  )
  values (a.id, me, p_idempotency_key, now(), p_client_time)
  on conflict (assignment_id) do nothing;

  select * into a from public.daily_assignments where id = a.id;
  return a;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Undo (PRD §7.4): before midnight on the same day only.
-- ---------------------------------------------------------------------------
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

  delete from public.completions
    where assignment_id = a.id and user_id = me;

  select * into a from public.daily_assignments where id = a.id;
  return a;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Change pages per day (PRD §7.2). Today's assignments already exist, so this
-- only affects the next 06:00 distribution.
-- ---------------------------------------------------------------------------
create or replace function public.update_group_pages(
  p_group uuid,
  p_pages_per_day int
)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  updated public.groups;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if p_pages_per_day is null
     or p_pages_per_day not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;

  update public.groups
    set pages_per_day = p_pages_per_day
    where id = p_group and status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  return updated;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- create_group now also seeds the founder's first wird so a new group is
-- usable at once (mirrors join_group_by_code; PRD §7.1, §15.1).
-- ---------------------------------------------------------------------------
create or replace function public.create_group(p_name text, p_pages_per_day int)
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
  if p_name is null or char_length(btrim(p_name)) not between 1 and 60 then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages_per_day is null or p_pages_per_day not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;

  perform public.ensure_profile(me);

  select count(*) into admin_groups
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role = 'admin' and g.status <> 'deleted';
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
    name, type, invite_code, pages_per_day, current_group_page, admin_id, status
  )
  values (btrim(p_name), 'private', new_code, p_pages_per_day, 0, me, 'active')
  returning * into created;

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (created.id, me, 'admin', 0, 0);

  insert into public.streaks (user_id, group_id)
  values (me, created.id)
  on conflict do nothing;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page
  )
  values (
    created.id, me, (now() at time zone 'Asia/Damascus')::date,
    1, least(created.pages_per_day, 604)
  )
  on conflict (group_id, user_id, assignment_date) do nothing;

  return created;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Writes to completions go through the RPCs only (they are SECURITY DEFINER).
-- ---------------------------------------------------------------------------
drop policy if exists completions_insert_own on public.completions;
drop policy if exists completions_delete_own on public.completions;

revoke all on function public.distribute_daily_wird() from public;
revoke all on function public.on_completion_inserted() from public;
revoke all on function public.on_completion_deleted() from public;
revoke all on function public.my_today_assignment(uuid) from public;
revoke all on function public.complete_wird(uuid, text, timestamptz) from public;
revoke all on function public.undo_wird(uuid) from public;
revoke all on function public.update_group_pages(uuid, int) from public;

grant execute on function public.my_today_assignment(uuid) to authenticated;
grant execute on function public.complete_wird(uuid, text, timestamptz)
  to authenticated;
grant execute on function public.undo_wird(uuid) to authenticated;
grant execute on function public.update_group_pages(uuid, int) to authenticated;

-- ---------------------------------------------------------------------------
-- The daily job at 06:00 Asia/Damascus. Supabase pg_cron has no per-job
-- timezone, so it is scheduled at 03:00 UTC (Syria is permanently UTC+3) and
-- the function derives the Damascus date itself.
-- ---------------------------------------------------------------------------
select cron.schedule(
  'khatwa_distribute_daily_wird',
  '0 3 * * *',
  $job$select public.distribute_daily_wird()$job$
);
