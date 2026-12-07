-- Phase 1.1 — account deletion (PRD §5.3, §6.5, §16.8/§16.9).
-- Runs as the caller (auth.uid()), so a user can only delete themselves.
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  g record;
  successor uuid;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- If the user admins any group, hand it to the oldest remaining member.
  -- With no one left to take over, the group is ended (status = deleted).
  for g in select id from public.groups where admin_id = me loop
    select m.user_id into successor
    from public.group_members m
    where m.group_id = g.id and m.user_id <> me
    order by m.joined_at asc, m.user_id asc
    limit 1;

    if successor is not null then
      update public.group_members set role = 'admin'
        where group_id = g.id and user_id = successor;
      update public.groups set admin_id = successor
        where id = g.id;
      update public.group_members set role = 'member'
        where group_id = g.id and user_id = me;
    else
      update public.groups set status = 'deleted' where id = g.id;
    end if;
  end loop;

  -- Cascades remove memberships, assignments, completions and streaks.
  delete from public.profiles where id = me;
end;
$fn$;

revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;
