-- Batch 5 — the app admin can delete an account, and the trail records it.
--
-- The panel could ban a phone+IP and warn a member, but not remove an account.
-- This adds the one write that is genuinely destructive, with the same shape as
-- every other app-admin decision:
--
--   * `admin_delete_account(target)` — the `forbidden` guard first, then
--     `cannot_delete_self` / `cannot_delete_app_admin` / `user_not_found`;
--   * each group the target is in is left **exactly the way `leave_group`
--     leaves one**: today's pending assignment for that group is dropped (so
--     the removal is not a miss), the membership and the streak row go, a group
--     left with nobody is deleted, and a group the target owned is handed to
--     its oldest remaining member before the pointer moves — never a group
--     left without an owner, because the succession trigger only runs when the
--     group row changes;
--   * one row is appended to the insert-only `app_admin_actions` (`user_deleted`)
--     before anything is removed, so the decision is never lost;
--   * the profile delete cascades the rest (assignments, completions, streaks).
--
-- The auth user itself is deleted by the `delete-account` Edge Function, which
-- is the only thing holding the service role — this function cannot and must
-- not touch `auth.users`.

-- ---------------------------------------------------------------------------
-- 1. The trail's vocabulary gains the new decision
-- ---------------------------------------------------------------------------
alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action in (
    'limit_approved', 'limit_rejected',
    'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned',
    'broadcast', 'warning_sent', 'user_deleted'
  ));

-- ---------------------------------------------------------------------------
-- 2. The write
-- ---------------------------------------------------------------------------
create or replace function public.admin_delete_account(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  g record;
  successor uuid;
  remaining integer;
begin
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_user = me then
    raise exception 'cannot_delete_self' using errcode = 'P0001';
  end if;

  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  -- Another app admin is a colleague, never a target — the same rule the ban
  -- and the warning already enforce.
  if exists (
    select 1 from public.profiles p
    where p.id = p_user and p.is_app_admin
  ) then
    raise exception 'cannot_delete_app_admin' using errcode = 'P0001';
  end if;

  -- The trail first: even if a later step failed, the decision is recorded.
  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    'user_deleted',
    p_user,
    jsonb_build_object('reason', 'admin_delete_account')
  );

  -- Leave every group the way `leave_group` leaves one. The succession trigger
  -- only runs when the *group* row changes, so a membership delete alone would
  -- leave a group whose `admin_id` names nobody — the hand-over is explicit.
  for g in
    select gm.group_id
    from public.group_members gm
    where gm.user_id = p_user
  loop
    -- A pending wird for today must not become a "miss" for the group (§6.6).
    delete from public.daily_assignments
      where group_id = g.group_id and user_id = p_user
        and assignment_date = today and status = 'pending';

    delete from public.group_members
      where group_id = g.group_id and user_id = p_user;
    delete from public.streaks
      where group_id = g.group_id and user_id = p_user;

    select count(*) into remaining
    from public.group_members m
    where m.group_id = g.group_id and not m.is_banned;

    -- Nobody is left: the group is a husk, so it goes with them.
    if remaining = 0 then
      delete from public.groups where id = g.group_id;
    elsif exists (
      select 1 from public.groups gr
      where gr.id = g.group_id and gr.admin_id = p_user
    ) then
      -- They owned it: the oldest remaining member takes it, promoted before
      -- the pointer moves so the one-owner index never sees two.
      select m.user_id into successor
      from public.group_members m
      where m.group_id = g.group_id and not m.is_banned
      order by m.joined_at asc, m.user_id asc
      limit 1;

      if successor is not null then
        update public.group_members set role = 'admin'
          where group_id = g.group_id and user_id = successor;
        update public.groups set admin_id = successor where id = g.group_id;
      end if;
    end if;
  end loop;

  -- Cascades remove assignments, completions, streaks and the rest.
  delete from public.profiles where id = p_user;
end;
$fn$;

revoke all on function public.admin_delete_account(uuid) from public, anon;
grant execute on function public.admin_delete_account(uuid) to authenticated;

comment on function public.admin_delete_account(uuid) is
  $c$
Deletes one account on the app admin's order: the `forbidden` guard first, then
refusals for self (`cannot_delete_self`), another app admin
(`cannot_delete_app_admin`) and an unknown id (`user_not_found`). It appends one
`app_admin_actions` row, then leaves every group the target was in the way
`leave_group` leaves one — today's pending assignment dropped, membership and
streak removed, a group left with nobody deleted, and a group the target owned
handed to its oldest remaining member before the pointer moves — and finally
deletes the profile, which cascades everything else. The auth user is deleted by
the `delete-account` Edge Function, the only holder of the service role.
  $c$;