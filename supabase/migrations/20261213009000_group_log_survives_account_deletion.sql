-- Deleting your own account works again (found while verifying the usage alert,
-- 2026-12-13).
--
-- `group_events.actor_id` references `profiles(id) on delete set null`, and the
-- group log writes a `member_left` event from the `group_members` AFTER DELETE
-- trigger. Deleting a profile cascades those memberships, so the trigger's
-- insert runs **after** the profile row is gone in the same command — and the
-- foreign key refuses a child that names a row the command is removing. The
-- whole transaction aborts: a member who belongs to any group cannot delete
-- their account (the phase 1 core suite caught it, the way the `global_totals`
-- trigger was caught before it).
--
-- The fix is the log's own rule: it records an event, and an actor the log is
-- about to outlive is not named. `on delete set null` can only fire for rows that
-- already exist; this guard covers the one being written right now. The event
-- stays (the group's history is not rewritten), and the member who left with
-- their account is simply not named — which is also the privacy the deletion is
-- for.

create or replace function public.log_group_event(
  p_group uuid,
  p_kind text,
  p_data jsonb default '{}'::jsonb,
  p_actor uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  actor uuid := coalesce(p_actor, auth.uid());
begin
  if actor is not null and not exists (
    select 1 from public.profiles p where p.id = actor
  ) then
    actor := null;
  end if;

  insert into public.group_events (group_id, actor_id, kind, data)
  values (p_group, actor, p_kind, p_data);
end;
$fn$;

comment on function public.log_group_event(uuid, text, jsonb, uuid) is
  'Appends one group-log event. The actor defaults to the caller and is dropped to null when the profile no longer exists — an account deletion cascades the memberships whose trigger writes the leave event after the profile row is gone.';

revoke all on function public.log_group_event(uuid, text, jsonb, uuid) from public;
revoke all on function public.log_group_event(uuid, text, jsonb, uuid)
  from anon, authenticated;
