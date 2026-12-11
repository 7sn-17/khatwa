-- Stage C — notification preferences: what a member chooses not to be told.
--
-- Until now every notification kind went to every member: nothing but the
-- platform permission stood between a member and a nudge, a bid, a khatmah
-- heads-up or a streak note. Stage C gives the member six switches on the
-- «الإشعارات» screen, and they must be REAL — a switch that only hides a row
-- in the app while the server keeps pushing is worse than no switch at all.
--
-- Five of the six switches are server kinds and live in `notification_prefs`:
-- encouragement, bidding, friend_finished, khatmah, streak. (The sixth,
-- «التذكيرات», is the device's own reminder schedule and never touches the
-- server — that is why it is not here.)
--
-- The rule the server enforces is a single question asked at the moment a row
-- would be queued: `notification_allowed(user, type)`. It is asked inside
-- `enqueue_notification` for the single-row enqueues, and as a predicate on the
-- bulk enqueues (see the follow-up migration), so a kind a member turned off is
-- never written — no queue row, no push, nothing to "skip" later.
--
-- Two deliberate properties:
--
--   * **A missing row means ON.** Members have no preference row until they
--     first touch a switch, so absence must mean the product's default, which
--     is everything on. `coalesce(..., true)` is that rule.
--   * **Administrative kinds bypass the check entirely.** A warning, an
--     announcement, a join decision, a ban, a member-limit decision: the member
--     cannot silence them because they are not theirs to silence. They map to
--     `null` and are inserted unconditionally.
--
-- No trigger, no audit, no Realtime, no new job. One primary-key lookup per
-- queued notification, and only for a kind that has a switch.

-- ---------------------------------------------------------------------------
-- 1. The preferences table.
-- ---------------------------------------------------------------------------
create table if not exists public.notification_prefs (
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (
    kind in ('encouragement', 'bidding', 'friend_finished', 'khatmah', 'streak')
  ),
  enabled boolean not null default true,
  updated_at timestamptz not null default now(),
  primary key (user_id, kind)
);

comment on table public.notification_prefs is
  'One row per member per notification switch they changed; a missing row means '
  'enabled (the product default). Only the five switchable kinds appear here — '
  'administrative notifications are never stored, so they can never be muted. '
  'Read with my_notification_prefs(), written with set_notification_pref().';

alter table public.notification_prefs enable row level security;

-- The member reads only their own switches. Writes have no grant at all: the
-- only writer is set_notification_pref(), which pins user_id to auth.uid().
drop policy if exists notification_prefs_select_own on public.notification_prefs;
create policy notification_prefs_select_own on public.notification_prefs
  for select using (user_id = auth.uid());

grant select on public.notification_prefs to authenticated;
revoke all on public.notification_prefs from anon, public;

-- ---------------------------------------------------------------------------
-- 2. Which switch owns which notification kind.
-- ---------------------------------------------------------------------------
-- `null` means "no switch owns this": the kind is administrative or core (the
-- 06:00 wird, a warning, an announcement, a join/leave/kick/ban, a report, an
-- app-admin decision, a usage alert) and is always delivered.
--
-- The mapping is exhaustive over the kinds the check constraint allows, and it
-- is the one place to add a kind to. Every name here is a kind that really
-- exists; nothing is invented for the sake of the table.
create or replace function public.notification_pref_kind(p_type text)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case
    when p_type = 'nudge' then 'encouragement'
    -- Bids and the day's leaderboard share one switch: they are the same
    -- competitive corner of the app and a member who wants neither sets one.
    when p_type in ('friend_bid', 'winner') then 'bidding'
    when p_type = 'friend_finished' then 'friend_finished'
    when p_type in ('khatmah_approaching', 'khatmah_finished') then 'khatmah'
    when p_type in (
      'group_frozen', 'freeze_available', 'achievement', 'weekly_summary'
    ) then 'streak'
    else null
  end;
$fn$;

revoke all on function public.notification_pref_kind(text) from public, anon;
grant execute on function public.notification_pref_kind(text) to authenticated;

comment on function public.notification_pref_kind(text) is
  $c$
The switch a notification kind belongs to, or null when no switch owns it and
it is therefore always delivered. This is the single mapping between the
server's notification kinds and the five kinds in notification_prefs.
  $c$;

-- ---------------------------------------------------------------------------
-- 3. The one question the enqueue path asks.
-- ---------------------------------------------------------------------------
-- SECURITY DEFINER because the enqueue paths run with the privileges of the
-- job that queued them, not of the recipient. `search_path` is pinned to ''
-- and every name is qualified, so the definer context cannot be hijacked.
create or replace function public.notification_allowed(
  p_user uuid,
  p_type text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select case
    when public.notification_pref_kind(p_type) is null then true
    else coalesce((
      select p.enabled
      from public.notification_prefs p
      where p.user_id = p_user
        and p.kind = public.notification_pref_kind(p_type)
    ), true)
  end;
$fn$;

revoke all on function public.notification_allowed(uuid, text) from public, anon;
grant execute on function public.notification_allowed(uuid, text)
  to authenticated;

comment on function public.notification_allowed(uuid, text) is
  $c$
May this member be told something of this kind right now? True when no switch
owns the kind (administrative and core notifications always arrive) or when the
member's switch for it is on; a missing row means on, the product default. One
primary-key lookup, and only for a kind that has a switch.
  $c$;

-- ---------------------------------------------------------------------------
-- 4. The single-row enqueue honours the switch.
-- ---------------------------------------------------------------------------
-- The early return happens before the insert, so a kind a member turned off
-- writes nothing at all — there is no row to filter later, and no push to be
-- "skipped" after the fact.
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
  return created;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 5. The switches the app reads and writes.
-- ---------------------------------------------------------------------------
-- One read returns all five, each with its effective value, so the screen never
-- has to reason about missing rows: the defaults are the server's, not the
-- client's.
create or replace function public.my_notification_prefs()
returns table (kind text, enabled boolean)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    k.kind,
    coalesce(p.enabled, true) as enabled
  from unnest(
    array['encouragement', 'bidding', 'friend_finished', 'khatmah', 'streak']
  ) with ordinality as k(kind, ord)
  left join public.notification_prefs p
    on p.user_id = auth.uid() and p.kind = k.kind
  order by k.ord;
$fn$;

create or replace function public.set_notification_pref(
  p_kind text,
  p_enabled boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_kind not in (
    'encouragement', 'bidding', 'friend_finished', 'khatmah', 'streak'
  ) then
    raise exception 'invalid_kind' using errcode = '22023';
  end if;

  insert into public.notification_prefs (user_id, kind, enabled, updated_at)
  values (me, p_kind, p_enabled, now())
  on conflict (user_id, kind) do update
    set enabled = excluded.enabled,
        updated_at = now();

  return p_enabled;
end;
$fn$;

revoke all on function public.my_notification_prefs() from public, anon;
revoke all on function public.set_notification_pref(text, boolean)
  from public, anon;
grant execute on function public.my_notification_prefs() to authenticated;
grant execute on function public.set_notification_pref(text, boolean)
  to authenticated;

comment on function public.my_notification_prefs() is
  'All five notification switches for the caller, each with its effective '
  'value (a missing row means enabled), in the screen''s own order.';

comment on function public.set_notification_pref(text, boolean) is
  'Turns one notification switch for the caller on or off. user_id is pinned to '
  'auth.uid() and the kind is validated, so a member can only change their own '
  'switches. Returns the value that was stored.';
