-- Phase 1.2 — groups and invite code (PRD §6.1–§6.6).

-- A random 6-digit code (leading zeros kept). Uniqueness is enforced by the
-- groups.invite_code unique index; callers retry on collision.
create or replace function public.generate_invite_code()
returns text
language sql
volatile
as $fn$
  select lpad((floor(random() * 1000000))::int::text, 6, '0');
$fn$;

-- Make sure a profile row exists for p_user (safety net for the auth trigger).
create or replace function public.ensure_profile(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.profiles (id, display_name, avatar_url)
  select
    u.id,
    coalesce(
      nullif(u.raw_user_meta_data ->> 'full_name', ''),
      nullif(u.raw_user_meta_data ->> 'name', ''),
      split_part(coalesce(u.email, ''), '@', 1),
      ''
    ),
    coalesce(
      nullif(u.raw_user_meta_data ->> 'avatar_url', ''),
      nullif(u.raw_user_meta_data ->> 'picture', '')
    )
  from auth.users u
  where u.id = p_user
  on conflict (id) do nothing;
end;
$fn$;

-- Create a private group; the creator becomes its admin (PRD §6.1).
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

  return created;
end;
$fn$;

-- Join an active group by its 6-digit code, immediately (PRD §6.2, §6.4).
-- The new member's personal pointer is set to the group's current page, so
-- today's wird starts where the group is — nothing from the past.
create or replace function public.join_group_by_code(p_code text)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  member_count int;
  member_of int;
  start_pg int;
  end_pg int;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_code is null or p_code !~ '^[0-9]{6}$' then
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;

  select * into grp
  from public.groups g
  where g.invite_code = p_code and g.status = 'active';
  if grp.id is null then
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = me and m.is_banned
  ) then
    raise exception 'banned' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = me
  ) then
    return grp;  -- already a member: idempotent
  end if;

  perform public.ensure_profile(me);

  select count(*) into member_count
  from public.group_members m where m.group_id = grp.id;
  if member_count >= 10 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  select count(*) into member_of
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role = 'member' and g.status <> 'deleted';
  if member_of >= 5 then
    raise exception 'too_many_groups' using errcode = 'P0001';
  end if;

  start_pg := grp.current_group_page + 1;
  end_pg := least(start_pg + grp.pages_per_day - 1, 604);

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, me, 'member', grp.current_group_page, 0);

  insert into public.streaks (user_id, group_id)
  values (me, grp.id)
  on conflict do nothing;

  if start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page
    )
    values (grp.id, me, syria_today, start_pg, end_pg)
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  return grp;
end;
$fn$;

-- Regenerate the invite code; the old one stops working at once (PRD §6.2).
create or replace function public.regenerate_invite_code(p_group uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  new_code text;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  loop
    new_code := public.generate_invite_code();
    exit when not exists (
      select 1 from public.groups g where g.invite_code = new_code
    );
  end loop;

  update public.groups set invite_code = new_code where id = p_group;
  return new_code;
end;
$fn$;

-- Hand admin to another member (PRD §6.5).
create or replace function public.transfer_admin(p_group uuid, p_new_admin uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if p_new_admin = me then
    return;
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_new_admin and not m.is_banned
  ) then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;

  update public.group_members set role = 'admin'
    where group_id = p_group and user_id = p_new_admin;
  update public.group_members set role = 'member'
    where group_id = p_group and user_id = me;
  update public.groups set admin_id = p_new_admin where id = p_group;
end;
$fn$;

-- Leave a group. An admin leaving without naming a successor hands the group
-- to the oldest member; with nobody left, the group is ended (PRD §6.5, §6.6).
create or replace function public.leave_group(p_group uuid, p_successor uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  successor uuid;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = me
  ) then
    raise exception 'not_member' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.groups g where g.id = p_group and g.admin_id = me
  ) then
    if p_successor is not null and exists (
      select 1 from public.group_members m
      where m.group_id = p_group and m.user_id = p_successor
        and m.user_id <> me and not m.is_banned
    ) then
      successor := p_successor;
    else
      select m.user_id into successor
      from public.group_members m
      where m.group_id = p_group and m.user_id <> me and not m.is_banned
      order by m.joined_at asc, m.user_id asc
      limit 1;
    end if;

    if successor is not null then
      update public.group_members set role = 'admin'
        where group_id = p_group and user_id = successor;
      update public.groups set admin_id = successor where id = p_group;
    else
      update public.groups set status = 'deleted' where id = p_group;
    end if;
  end if;

  delete from public.group_members
    where group_id = p_group and user_id = me;
  delete from public.streaks
    where group_id = p_group and user_id = me;
end;
$fn$;

-- End a group for good: no pause, and it does not return (PRD §6.5).
create or replace function public.end_group(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  update public.groups set status = 'finished'
    where id = p_group and status = 'active';
end;
$fn$;

revoke all on function public.generate_invite_code() from public;
revoke all on function public.ensure_profile(uuid) from public;
revoke all on function public.create_group(text, int) from public;
revoke all on function public.join_group_by_code(text) from public;
revoke all on function public.regenerate_invite_code(uuid) from public;
revoke all on function public.transfer_admin(uuid, uuid) from public;
revoke all on function public.leave_group(uuid, uuid) from public;
revoke all on function public.end_group(uuid) from public;

grant execute on function public.create_group(text, int) to authenticated;
grant execute on function public.join_group_by_code(text) to authenticated;
grant execute on function public.regenerate_invite_code(uuid) to authenticated;
grant execute on function public.transfer_admin(uuid, uuid) to authenticated;
grant execute on function public.leave_group(uuid, uuid) to authenticated;
grant execute on function public.end_group(uuid) to authenticated;
