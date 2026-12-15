-- ---------------------------------------------------------------------------
-- A reply to a suggestion reaches its author (owner, 2026-12-15).
--
-- The rule the trigger keeps:
--   * the FIRST reply pushes once AND lands in the inbox; an EDIT never pushes
--     again — it only refreshes the card while it is still unread, and is
--     silent once the member has read it;
--   * the author's own admin reply notifies nobody; a legacy suggestion with no
--     author notifies nobody; a deleted suggestion is never replied to at all
--     (`admin_reply_suggestion` refuses it), so nothing is queued for one;
--   * the message never names the admin: it is «الإدارة», and nothing else.
--
-- It is a trigger rather than a line inside `admin_reply_suggestion` because
-- *the table is the rule*: any future writer of `suggestions.admin_reply` gets
-- the same behaviour, and a retry that saves the same text notifies nobody new.
-- ---------------------------------------------------------------------------

-- 1. The inbox accepts the new kind ------------------------------------------

alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type = any (array[
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
    'member_limit_request_rejected', 'member_warning', 'group_announcement',
    'app_warning', 'weekly_summary', 'achievement', 'app_announcement',
    'app_broadcast_push', 'group_deleted', 'referral_joined',
    'admin_new_suggestion', 'suggestion_like', 'suggestion_admin_reply'
  ]));

-- 2. The notice --------------------------------------------------------------

create or replace function public.suggestions_notify_author_on_reply()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  d date := (now() at time zone 'Asia/Damascus')::date;
  first_reply boolean := old.admin_reply is null;
begin
  -- A clear is not news, and saving the same text again is not news either.
  if new.admin_reply is null or new.admin_reply is not distinct from old.admin_reply then
    return new;
  end if;

  -- Nobody to tell: no author, or the admin answering their own idea.
  if new.author_id is null or new.author_id = new.admin_replied_by then
    return new;
  end if;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  ) values (
    new.author_id,
    null,
    'suggestion_admin_reply',
    -- One card per suggestion, for its whole life.
    'suggestion_reply:' || new.id::text,
    d,
    jsonb_build_object(
      'suggestion_id', new.id,
      'excerpt', left(new.admin_reply, 120)
    ),
    -- Only the first reply is pushed. `send-notifications` renders the row
    -- into the inbox either way, so an edit still refreshes the card.
    first_reply
  )
  on conflict (dedupe_key) do update
    set data = excluded.data,
        day = excluded.day,
        push_enabled = false,
        -- Re-render the card with the new words, but only while it is unread;
        -- a card the member has already read is history and is left alone.
        title = null,
        body = null,
        status = 'pending',
        error = null,
        sent_at = null
    where public.notifications_log.read_at is null;

  return new;
end;
$function$;

drop trigger if exists suggestions_notify_author_on_reply on public.suggestions;
create trigger suggestions_notify_author_on_reply
  after update of admin_reply on public.suggestions
  for each row execute function public.suggestions_notify_author_on_reply();

-- The mapping from a kind to the switch that owns it is deliberately not
-- extended: no switch owns a reply from the maintainers to the member's own
-- contribution, exactly as none owns a new-suggestion alert or a like notice.
-- `notification_pref_kind` returns null for this kind, which is what makes it
-- always delivered — the member cannot silence a direct answer.
