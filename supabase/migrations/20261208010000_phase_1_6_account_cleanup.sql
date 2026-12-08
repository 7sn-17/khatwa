-- Phase 1.6 (part 2) — account deletion also frees its groups (PRD §5.3, §6.5).
--
-- Deleting an account used to set a group to `status = 'deleted'` and leave the
-- row (and its other members' assignments) behind when the deleting user was the
-- last member, consuming free-plan storage forever. Now such a group is deleted
-- outright. Groups with other members keep working — admin passes to the oldest
-- remaining member — and groups the user only belongs to just lose the
-- membership through the `profiles` cascade.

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
  remaining integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  -- Hand each group I admin to the oldest remaining member; if nobody is left,
  -- delete the group so it does not linger as a resource-consuming husk.
  for g in select id from public.groups where admin_id = me loop
    select count(*) into remaining
    from public.group_members m
    where m.group_id = g.id and m.user_id <> me and not m.is_banned;

    if remaining = 0 then
      delete from public.groups where id = g.id;
    else
      select m.user_id into successor
      from public.group_members m
      where m.group_id = g.id and m.user_id <> me and not m.is_banned
      order by m.joined_at asc, m.user_id asc
      limit 1;

      update public.group_members set role = 'admin'
        where group_id = g.id and user_id = successor;
      update public.groups set admin_id = successor where id = g.id;
      update public.group_members set role = 'member'
        where group_id = g.id and user_id = me;
    end if;
  end loop;

  -- Cascades remove memberships, assignments, completions and streaks.
  delete from public.profiles where id = me;
end;
$fn$;

revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;
