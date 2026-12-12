-- Batch 5 — the app admin can delete an account, and the trail records it.
--
-- The panel could ban a phone+IP and warn a member, but not remove an account.
-- This adds the one write that is genuinely destructive, with the same shape as
-- every other app-admin decision:
--
--   * `admin_delete_account(target)` — the `forbidden` guard first, then
--     `cannot_delete_self` / `cannot_delete_app_admin` / `user_not_found`;
--   * the target's **memberships are removed first**, so the existing
--     owner-succession trigger hands each group to its oldest remaining member
--     (the rule `leave_group` has always used). Nothing here juggles roles by
--     hand: one owner, and `groups.admin_id` follows the trigger;
--   * a group that lost its last member is a husk and is removed, exactly like
--     `delete_my_account` did;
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

  -- Membership removal runs the owner-succession trigger for every group the
  -- target owned, so no role is written here by hand.
  delete from public.group_members where user_id = p_user;

  -- A group with no members left is a husk: remove it rather than leave an
  -- empty shell counting against the free plan.
  delete from public.groups g
   where not exists (
     select 1 from public.group_members m where m.group_id = g.id
   );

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
`app_admin_actions` row, removes the target's memberships (so the existing
owner-succession trigger hands each group to its oldest remaining member),
removes any group left with no members, and deletes the profile — which cascades
everything else. The auth user is deleted by the `delete-account` Edge Function,
the only holder of the service role.
  $c$;