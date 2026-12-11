-- An app-admin warning to one member, and the copy that delivers it.
--
-- The app-admin panel could ban a phone+IP but had no way to *tell* a member
-- anything — the one-write-per-decision surface had no message. This adds it,
-- exactly the way the group admin's `warn_member` works, so the two read as one
-- idea:
--
--   * one field, the warning itself, sanitised server-side (1–300 chars);
--   * the member is the only recipient, and a warning is never silenceable;
--   * the write is appended to `app_admin_actions` (the trail is insert-only);
--   * the delivery is an `app_warning` row on the queue — pushed, and shown on
--     the bell — because a table nothing reads tells nobody anything.
--
-- An app admin is the person who runs the whole app, so this warning is not
-- tied to a group; `warnings.group_id` becomes nullable to carry it. Group
-- warnings always set it, and every group read filters on it, so the null only
-- ever means "the platform told this member something".
--
-- `admin_warn_user` joins the app-admin surface: the `forbidden` guard is its
-- first statement, and it is never granted to `anon`.

-- ---------------------------------------------------------------------------
-- 1. A warning need not belong to a group
-- ---------------------------------------------------------------------------
alter table public.warnings alter column group_id drop not null;

comment on column public.warnings.group_id is
  'The group the warning is about, or null for an app-admin warning to the '
  'member. Group warnings (warn_member) always set it; the app-admin '
  'warning (admin_warn_user) never does.';

-- ---------------------------------------------------------------------------
-- 2. The queue accepts the new kind, and the trail the new action
-- ---------------------------------------------------------------------------
alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type in (
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished',
    'member_limit_approved', 'member_limit_request_rejected',
    'member_warning', 'group_announcement', 'app_warning',
    'weekly_summary', 'achievement',
    'app_announcement', 'app_broadcast_push', 'group_deleted'
  ));

alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action in (
    'limit_approved', 'limit_rejected',
    'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned',
    'broadcast', 'warning_sent'
  ));

-- ---------------------------------------------------------------------------
-- 3. The write
-- ---------------------------------------------------------------------------
create or replace function public.admin_warn_user(
  p_member uuid,
  p_body text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  body text;
  warning_id uuid;
begin
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_member = me then
    raise exception 'cannot_warn_self' using errcode = 'P0001';
  end if;

  if not exists (select 1 from public.profiles p where p.id = p_member) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  -- Another app admin is a colleague, not a member to be warned: exactly like
  -- the ban, which is also never offered against one.
  if exists (
    select 1 from public.profiles p
    where p.id = p_member and p.is_app_admin
  ) then
    raise exception 'cannot_warn_app_admin' using errcode = 'P0001';
  end if;

  -- Required, and cleaned like every other note in the app: control characters
  -- and runs of whitespace collapse, then trim.
  body := nullif(btrim(regexp_replace(
    regexp_replace(coalesce(p_body, ''), '[[:cntrl:]]+', ' ', 'g'),
    '[[:space:]]+', ' ', 'g'
  )), '');
  if body is null then
    raise exception 'body_required' using errcode = '22023';
  end if;
  if char_length(body) > 300 then
    raise exception 'body_too_long' using errcode = '22023';
  end if;

  insert into public.warnings (group_id, member_id, warned_by, body)
  values (null, p_member, me, body)
  returning id into warning_id;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'warning_sent', p_member,
          jsonb_build_object('warning_id', warning_id, 'body', body));

  -- One recipient, deduped on the warning, so a retry cannot double it. No
  -- `notification_allowed` check: a warning is not the member's to silence.
  insert into public.notifications_log (
    user_id, type, dedupe_key, day, data
  )
  values (
    p_member,
    'app_warning',
    'app_warning:' || warning_id || ':' || p_member,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object('message', body)
  )
  on conflict (dedupe_key) do nothing;

  return warning_id;
end;
$fn$;

revoke all on function public.admin_warn_user(uuid, text) from public, anon;
grant execute on function public.admin_warn_user(uuid, text) to authenticated;

comment on function public.admin_warn_user(uuid, text) is
  $c$
One warning from the app admin to one member: the admin's own words, sanitised
(1–300 chars), written to the insert-only `warnings` row (with no group) and
appended to the app-admin trail, then queued as `app_warning` so the member
actually reads it. Refuses a non-admin (`forbidden`), the admin themselves
(`cannot_warn_self`) and another app admin (`cannot_warn_app_admin`). It never
touches FCM itself: the queue's dispatcher does, and a warning is not a kind the
member can silence.
  $c$;
