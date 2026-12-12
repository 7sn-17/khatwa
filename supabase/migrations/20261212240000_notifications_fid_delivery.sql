-- FID delivery: an interactive notification is sent at once, and the device
-- table says what it actually stores.
--
-- Two things were wrong with the notification path on 2026-12-12, and both
-- made an encouragement («شجّعته») never arrive:
--
--   1. No device had ever registered its FID, so every pushable row was marked
--      `skipped / no_device` — and the inbox only reads `sent` rows, so the
--      nudge did not appear anywhere at all. The client now uploads its FID on
--      every FCM callback (and re-uploads the cached one at sign-in); the
--      function now renders a row with no device into the inbox instead of
--      dropping it.
--   2. Even with a device, an interactive row waited for the quarter-hour
--      dispatcher. The enqueue pokes the drain itself, so a nudge, a bid, a
--      join decision or an admin message is delivered now.
--
-- The scheduled kinds stay batched on purpose (they are due at a stated time,
-- and the dispatcher already sends them), as do the batch-generated ones.

comment on table public.device_tokens is
  'FCM targets. Since the FID migration the value is a Firebase Installation ID (FID) — the direct-send target FCM HTTP v1 addresses — not a legacy registration token.';

comment on column public.device_tokens.token is
  'The FID the device registered (see register_device); re-uploaded on every FCM onRegistered callback so a lost row heals.';

create or replace function public.enqueue_notification(
  p_user uuid,
  p_group uuid,
  p_type text,
  p_dedupe_key text,
  p_data jsonb,
  p_day date
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  -- The member's switch, asked before anything is written.
  if not public.notification_allowed(p_user, p_type) then
    return 0;
  end if;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values (p_user, p_group, p_type, p_dedupe_key, p_day, p_data)
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;

  -- An interactive notification is one a member is waiting for right now:
  -- an encouragement, a bid, a join decision, a warning, an announcement, a
  -- kick. It must not sit until the 15-minute dispatcher. The scheduled kinds
  -- (the 06:00 wird, the afternoon reminder, the late warning) are due at a
  -- stated time and stay batched, and the batch-generated kinds (weekly
  -- summary, achievements, the day's winner, freeze) ride the job that made
  -- them, which pokes once at its end.
  if created > 0 and p_type not in (
    'wird', 'afternoon', 'warning',
    'weekly_summary', 'achievement', 'winner', 'freeze_available',
    'group_frozen', 'usage_alert'
  ) then
    perform public.poke_notifier();
  end if;

  return created;
end;
$fn$;

comment on function public.enqueue_notification(uuid, uuid, text, text, jsonb, date) is
  $c$
Queues one notification for one member, honouring their switch (a kind they
turned off writes nothing at all) and poking the sender immediately for every
interactive kind, so «شجّعه» and its siblings arrive at once rather than at the
next quarter-hour dispatcher. Scheduled and batch kinds are left to the job that
owns them.
  $c$;