-- Stage D — the two member-facing admin messages: a warning and an
-- announcement.
--
-- Both are small, insert-only, and reuse the channel that already exists: one
-- row per recipient in `notifications_log`, rendered by `send-notifications`.
-- No new job, no polling, no Realtime.
--
--   * `warn_member` — a group admin writes the text a single member will read.
--     One field only (the warning itself); there is no separate internal reason,
--     so the member knows exactly why. The owner/admin of the group can never be
--     warned, and a member can never warn anybody.
--   * `send_group_announcement` — a group admin writes one text for the whole
--     group. Capped at two a day per group, counted on the Damascus day the
--     server owns.
--
-- Audience, stated once here because it is the whole point of both:
--   member_warning      → exactly one member (the warned one)
--   group_announcement  → every current member of the group (admin included)
-- Neither ever reaches a member who has left or been banned.

-- ---------------------------------------------------------------------------
-- 1. Warnings — one row per warning, readable only through the notification.
-- ---------------------------------------------------------------------------
create table if not exists public.warnings (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  member_id uuid not null references public.profiles(id) on delete cascade,
  warned_by uuid not null references public.profiles(id) on delete cascade,
  -- The text the member reads, sanitised server-side (1–300 characters).
  body text not null check (char_length(body) between 1 and 300),
  created_at timestamptz not null default now()
);

-- Members-only content, and the member sees it through the bell: no client role
-- reads this table, so there is no policy to write and no index to add. The
-- table is written by the RPC below and read by nothing in the app yet — an
-- index would be write-only cost.
alter table public.warnings enable row level security;
revoke all on table public.warnings from public, anon, authenticated;

create or replace function public.warn_member(
  p_group uuid,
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
  grp_name text;
  body text;
  warning_id uuid;
begin
  -- The group's owner or an admin of exactly this group. Anyone else — another
  -- group's admin, a plain member, an app admin who does not administer it —
  -- is refused here, before any read of the target.
  if not public.is_group_admin(p_group) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_member = me then
    raise exception 'cannot_warn_self' using errcode = 'P0001';
  end if;

  -- The target must be a current member of this group.
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_member and not m.is_banned
  ) then
    raise exception 'warning_target_missing' using errcode = 'P0001';
  end if;

  -- The group's owner/admin is never warned.
  if exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_member and m.role = 'admin'
  ) then
    raise exception 'cannot_warn_owner' using errcode = 'P0001';
  end if;

  -- The warning is required, and it is cleaned exactly like every other note in
  -- the app: control characters and runs of whitespace collapse, then trim.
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

  select g.name into grp_name from public.groups g where g.id = p_group;

  insert into public.warnings (group_id, member_id, warned_by, body)
  values (p_group, p_member, me, body)
  returning id into warning_id;

  -- Exactly one recipient, deduped on the warning, so a retry cannot double it.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values (
    p_member,
    p_group,
    'member_warning',
    'warning:' || warning_id || ':' || p_member,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object('group', coalesce(grp_name, ''), 'message', body)
  )
  on conflict (dedupe_key) do nothing;

  return warning_id;
end;
$fn$;

revoke all on function public.warn_member(uuid, uuid, text) from public, anon;
grant execute on function public.warn_member(uuid, uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Announcements — one row per announcement, one notification per member.
-- ---------------------------------------------------------------------------
create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  sent_by uuid not null references public.profiles(id) on delete cascade,
  -- The text the group reads, sanitised server-side (1–500 characters).
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);

alter table public.announcements enable row level security;
revoke all on table public.announcements from public, anon, authenticated;

-- The two-a-day cap is checked on every send, and it counts one group's rows for
-- the current Damascus day. This index makes that count an indexed range read
-- (group_id + created_at) instead of a scan of a table that only ever grows.
create index if not exists announcements_group_created_idx
  on public.announcements (group_id, created_at desc);

create or replace function public.send_group_announcement(
  p_group uuid,
  p_body text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp_name text;
  body text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  day_start timestamptz :=
    ((now() at time zone 'Asia/Damascus')::date)::timestamp
      at time zone 'Asia/Damascus';
  sent_today integer;
  announcement_id uuid;
begin
  -- The group's owner or an admin of exactly this group; anybody else is
  -- refused before anything is read or written.
  if not public.is_group_admin(p_group) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  body := nullif(btrim(regexp_replace(
    regexp_replace(coalesce(p_body, ''), '[[:cntrl:]]+', ' ', 'g'),
    '[[:space:]]+', ' ', 'g'
  )), '');
  if body is null then
    raise exception 'body_required' using errcode = '22023';
  end if;
  if char_length(body) > 500 then
    raise exception 'body_too_long' using errcode = '22023';
  end if;

  -- Two a day per group. The comparison is against the Damascus midnight, which
  -- keeps it on the index above.
  select count(*) into sent_today
  from public.announcements a
  where a.group_id = p_group
    and a.created_at >= day_start;
  if sent_today >= 2 then
    raise exception 'announcement_limit' using errcode = 'P0001';
  end if;

  select g.name into grp_name from public.groups g where g.id = p_group;

  insert into public.announcements (group_id, sent_by, body)
  values (p_group, me, body)
  returning id into announcement_id;

  -- Every current member, the admin included: one row each, deduped on the
  -- announcement so a retry cannot double it.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    m.user_id,
    p_group,
    'group_announcement',
    'announce:' || announcement_id || ':' || m.user_id,
    today,
    jsonb_build_object('group', coalesce(grp_name, ''), 'message', body)
  from public.group_members m
  where m.group_id = p_group
    and not m.is_banned
  on conflict (dedupe_key) do nothing;

  return announcement_id;
end;
$fn$;

revoke all on function public.send_group_announcement(uuid, text)
  from public, anon;
grant execute on function public.send_group_announcement(uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 3. The two new notification kinds.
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
    'member_warning', 'group_announcement'
  ));
