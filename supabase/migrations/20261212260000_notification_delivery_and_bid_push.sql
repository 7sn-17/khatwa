-- Delivery is immediate for every queued notification, and a bid stops pushing
-- after the day's third.
--
-- Two reports from the device pass (2026-12-12):
--
--   1. A bid queued at 17:21 reached the phones at 17:23 — not because the
--      sender was slow but because nothing asked it to run. `place_bid`,
--      `join_group_core` and the kick/ban/resolve paths write their rows with a
--      direct `insert … select` (one statement for the whole group), and only
--      some callers remembered `poke_notifier()`. The drain therefore waited
--      for the 15-minute dispatcher (or for some unrelated nudge to poke).
--      The poke now lives where the rows are written — one statement-level
--      trigger, coalesced to a single HTTP call per transaction — so no kind
--      and no future caller can forget it.
--
--   2. Every bid was pushed in a small group (tier 1 = up to 10 members). The
--      owner's rule is the day's first three bids only; the fourth and later
--      are read in the inbox. `push_allowed` now applies the same ordinal test
--      at every group size.

-- ---------------------------------------------------------------------------
-- 1. One poke per transaction that queues a notification.
-- ---------------------------------------------------------------------------
-- Statement-level on purpose: a bulk `insert … select` (a bid, a join, a kick)
-- is one statement and must cost one HTTP call, not one per member. Everything
-- the transaction writes is visible to the sender once it commits, so a second
-- call inside the same transaction would only drain an empty queue; the
-- transaction-local `set_config` is what makes that true even when several
-- statements write rows.
create or replace function public.notify_after_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if coalesce(
    current_setting('khatwa.notification_poked', true),
    ''
  ) = 'on' then
    return null;
  end if;
  perform set_config('khatwa.notification_poked', 'on', true);

  begin
    perform public.poke_notifier();
  exception
    when others then
      -- The 15-minute dispatcher is the safety net. A poke that cannot be made
      -- must never roll back the notification that was just queued.
      null;
  end;
  return null;
end;
$fn$;

drop trigger if exists notifications_poke_once on public.notifications_log;
create trigger notifications_poke_once
  after insert on public.notifications_log
  for each statement
  execute function public.notify_after_insert();

-- ---------------------------------------------------------------------------
-- 2. A bid is pushed for the day's first three, then it is inbox-only.
-- ---------------------------------------------------------------------------
create or replace function public.push_allowed(
  p_group uuid,
  p_type text,
  p_ordinal integer default 0
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  members integer;
  tier integer;
begin
  select g.member_count into members from public.groups g where g.id = p_group;
  tier := public.push_tier(members);

  -- Everything that is not "someone else's progress" always pushes: a nudge, a
  -- join, a decision, a warning, an announcement. Those are never the member's
  -- to miss, and never a shout.
  if p_type not in ('friend_finished', 'friend_bid') then
    return true;
  end if;

  -- A finished wird: the day's first three in a group of up to 30. The rest of
  -- a big group's news is delivered into the inbox, never pushed.
  if p_type = 'friend_finished' then
    return tier <= 2 and p_ordinal < 3;
  end if;

  -- A bid: the day's first three, whatever the group size (owner's rule,
  -- 2026-12-12). A busy small group should not ring for every raise.
  return p_ordinal < 3;
end;
$fn$;

comment on function public.push_allowed(uuid, text, integer) is
  $c$
Whether a "someone else's progress" notification goes to the phone or only to
the inbox. Everything else always pushes. A finished wird is pushed for the
day's first three finishers in a group of up to 30; a bid is pushed for the
day's first three bids at any group size. The rest are written to the inbox
(push_enabled = false), so the news still arrives without a sound.
  $c$;