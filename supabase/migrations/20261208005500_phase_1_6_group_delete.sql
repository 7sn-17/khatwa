-- Phase 1.6 — real group deletion (PRD §6.5, §3.2).
--
-- "End" keeps the group's history (status `finished`). "Delete" — and a leave
-- that empties the group — remove the row entirely, so a dead group stops
-- consuming free-plan storage (assignments, members, streaks, day results and
-- notifications) forever. The `on delete cascade` foreign keys on `groups`
-- clear all of it in one statement.

-- Delete a group for good. Admin only.
create or replace function public.delete_group(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  delete from public.groups where id = p_group;
end;
$fn$;

-- Leaving as the last member deletes the group instead of leaving a `deleted`
-- husk with orphan assignments behind (PRD §6.5, §6.6).
create or replace function public.leave_group(
  p_group uuid,
  p_successor uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  successor uuid;
  remaining integer;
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

  -- Drop my own rows first, so `remaining` counts only the others.
  delete from public.group_members
    where group_id = p_group and user_id = me;
  delete from public.streaks
    where group_id = p_group and user_id = me;

  select count(*) into remaining
  from public.group_members m
  where m.group_id = p_group and not m.is_banned;

  -- Nobody is left: delete the group and everything it owns.
  if remaining = 0 then
    delete from public.groups where id = p_group;
    return;
  end if;

  -- I was the admin: hand it to the successor, or to the oldest member.
  if exists (
    select 1 from public.groups g where g.id = p_group and g.admin_id = me
  ) then
    if p_successor is not null and exists (
      select 1 from public.group_members m
      where m.group_id = p_group and m.user_id = p_successor
        and not m.is_banned
    ) then
      successor := p_successor;
    else
      select m.user_id into successor
      from public.group_members m
      where m.group_id = p_group and not m.is_banned
      order by m.joined_at asc, m.user_id asc
      limit 1;
    end if;

    if successor is not null then
      update public.group_members set role = 'admin'
        where group_id = p_group and user_id = successor;
      update public.groups set admin_id = successor where id = p_group;
    end if;
  end if;
end;
$fn$;

revoke all on function public.delete_group(uuid) from public;
revoke all on function public.leave_group(uuid, uuid) from public;
grant execute on function public.delete_group(uuid) to authenticated;
grant execute on function public.leave_group(uuid, uuid) to authenticated;
