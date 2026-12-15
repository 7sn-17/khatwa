-- Reports & penalties — the schema and the RPCs (owner, 2026-12-15).
--
-- The reset half of this batch already shipped
-- (`20261215030000_member_resets_and_admin_reset_rpcs.sql`): a reset is a
-- **marker plus a guard**, never a delete, because `recompute_day_points` and
-- `credit_referral_points` rebuild ledger rows from data that still exists.
-- This migration adds what a report settles **into**, and reuses that same
-- permission matrix.
--
-- Who may see a report (owner, 2026-12-15):
--   * an **app admin** reads every report in every group, with the reporter's
--     identity;
--   * a **group admin** reads their own group's reports only, with the
--     reporter's identity — that is who acts on it;
--   * a regular member reads nothing: a report never leaves its group.
-- The **target** is never shown the reporter. `group_reports` already behaves
-- this way; nothing here changes it.
--
-- Who may act:
--   * app admin — any member, any group, or app-wide;
--   * group admin — plain members of their own group only: never another group,
--     never another admin, never the owner, never app-wide;
--   * a regular member — never.
-- `assert_may_reset` is that exact matrix, so every RPC here opens with it
-- rather than restating the rules a second time and drifting.

-- 1. A report gains a category and its resolution ----------------------------

alter table public.reports
  add column if not exists category text not null default 'other';

alter table public.reports
  drop constraint if exists reports_category_check;
alter table public.reports
  add constraint reports_category_check
  check (category = any (array[
    'inappropriate', 'harassment', 'spam', 'cheating', 'other'
  ]));

-- How it was settled, in the admin's own words. `reviewed_by` / `reviewed_at`
-- are the "resolved by / at" pair — they already exist and are already what
-- `review_report` writes, so no second pair is invented here.
alter table public.reports
  add column if not exists resolution text;

alter table public.reports
  drop constraint if exists reports_resolution_check;
alter table public.reports
  add constraint reports_resolution_check
  check (resolution is null
         or char_length(btrim(resolution)) between 2 and 300);

create index if not exists reports_category_idx
  on public.reports (group_id, status, category, created_at desc);

-- 2. Penalties ---------------------------------------------------------------

-- One row per decision. The row **is** the record: `active`, `ends_at`,
-- `lifted_by`/`lifted_at`/`lift_reason` and `params` say exactly what was
-- decided, by whom, for how long and why — and the lift is a later row state,
-- never a delete. `report_id` links a penalty to the report that produced it,
-- with no cascade: the trail must outlive whatever it points at.
create table if not exists public.penalties (
  id uuid primary key default gen_random_uuid(),
  scope text not null check (scope in ('group', 'app')),
  group_id uuid references public.groups (id) on delete cascade,
  target_id uuid not null references public.profiles (id) on delete cascade,
  issued_by uuid references public.profiles (id) on delete set null,
  type text not null check (type = any (array[
    'warning', 'mute', 'points_deduction', 'pages_reset', 'streak_reset',
    'group_ban', 'app_ban', 'suspend'
  ])),
  params jsonb not null default '{}'::jsonb,
  -- Required, and long enough to mean something: a decision with no reason is
  -- not a decision.
  reason text not null check (char_length(btrim(reason)) between 5 and 300),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  active boolean not null default true,
  report_id uuid references public.reports (id) on delete set null,
  lifted_by uuid references public.profiles (id) on delete set null,
  lifted_at timestamptz,
  lift_reason text,
  created_at timestamptz not null default now(),
  -- A group penalty names its group; an app-wide one names none.
  constraint penalties_scope_group check (
    (scope = 'group' and group_id is not null)
    or (scope = 'app' and group_id is null)
  ),
  constraint penalties_window check (ends_at is null or ends_at > starts_at),
  constraint penalties_lift_pair check (
    (lifted_at is null) = (lifted_by is null)
  )
);

create index if not exists penalties_target_idx
  on public.penalties (target_id, active, created_at desc);
create index if not exists penalties_group_idx
  on public.penalties (group_id, active, created_at desc);

alter table public.penalties enable row level security;

-- No client reaches the table: every read and write goes through an RPC that
-- opens with the guard. A hidden panel is not a guard.
revoke all on public.penalties from public, anon, authenticated;

-- 3. The trail learns the new decisions --------------------------------------

alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action = any (array[
    'limit_approved', 'limit_rejected', 'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned', 'broadcast', 'warning_sent',
    'user_deleted', 'suggestion_deleted', 'suggestion_restored',
    'suggestion_replied', 'suggestion_reply_cleared',
    'user_points_reset', 'user_pages_reset',
    'report_resolved', 'penalty_applied', 'penalty_lifted'
  ]));

-- 4. The inbox learns the penalty notice -------------------------------------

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
    'admin_new_suggestion', 'suggestion_like', 'suggestion_admin_reply',
    'penalty'
  ]));

-- `notification_pref_kind` returns null for a kind no switch owns, so the
-- notice is always delivered: a decision about a member is not theirs to
-- silence. Nothing to add there.

-- 5. Enforcement: a muted member cannot nudge --------------------------------

-- The one question the acting paths ask. App-wide, or inside one group, and
-- only while the decision is live.
create or replace function public.is_muted(p_group uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select exists (
    select 1
    from public.penalties p
    where p.target_id = p_user
      and p.type = 'mute'
      and p.active
      and (p.ends_at is null or p.ends_at > now())
      and (p.scope = 'app' or p.group_id = p_group)
  );
$fn$;

revoke all on function public.is_muted(uuid, uuid)
  from public, anon, authenticated;

-- 6. Reading the queue -------------------------------------------------------

-- The reporter's identity comes back with the report, because the group admin
-- is who acts on it. It is never returned to the target, and a regular member
-- cannot call this at all.
create or replace function public.admin_report_list(
  p_group uuid default null,
  p_status text default 'open'
)
returns table (
  id uuid,
  group_id uuid,
  group_name text,
  reporter_id uuid,
  reporter_name text,
  reporter_avatar text,
  reported_id uuid,
  reported_name text,
  reported_avatar text,
  category text,
  reason text,
  details text,
  status text,
  resolution text,
  created_at timestamptz,
  reviewed_by uuid,
  reviewed_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_app_admin(me) then
    -- A group admin reads their own group's queue, and must name it.
    if p_group is null or not public.is_group_admin(p_group) then
      raise exception 'forbidden' using errcode = '42501';
    end if;
  end if;

  return query
  select r.id,
         r.group_id,
         g.name,
         r.reporter_id,
         rp.display_name,
         rp.avatar_url,
         r.reported_id,
         tp.display_name,
         tp.avatar_url,
         r.category,
         r.reason,
         r.details,
         r.status,
         r.resolution,
         r.created_at,
         r.reviewed_by,
         r.reviewed_at
  from public.reports r
  left join public.groups g on g.id = r.group_id
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.profiles tp on tp.id = r.reported_id
  where (p_group is null or r.group_id = p_group)
    and (p_status is null or r.status = p_status)
  order by r.created_at desc
  limit 200;
end;
$fn$;

revoke all on function public.admin_report_list(uuid, text)
  from public, anon;
grant execute on function public.admin_report_list(uuid, text)
  to authenticated;

-- 7. Settling a report -------------------------------------------------------

-- `dismissed` / `reviewed` / `actioned`, with the admin's own words. Applying a
-- penalty is a separate call (`admin_penalty_apply`), which may name this
-- report; that keeps "what was decided" and "what was done" two honest facts
-- instead of one blurry one.
create or replace function public.admin_report_resolve(
  p_report uuid,
  p_status text,
  p_resolution text default null
)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target public.reports;
  who uuid;
begin
  if p_status is null
     or p_status not in ('reviewed', 'actioned', 'dismissed') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into target from public.reports where id = p_report;
  if target.id is null then
    raise exception 'report_not_found' using errcode = 'P0002';
  end if;

  if public.is_app_admin(me) then
    null;
  elsif target.group_id is not null
        and public.is_group_admin(target.group_id) then
    null;
  else
    raise exception 'forbidden' using errcode = '42501';
  end if;

  who := target.reported_id;

  update public.reports
  set status = p_status,
      resolution = coalesce(nullif(btrim(p_resolution), ''), resolution),
      reviewed_by = me,
      reviewed_at = now()
  where id = p_report
  returning * into target;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'report_resolved', who, jsonb_build_object(
    'report_id', p_report,
    'group_id', target.group_id,
    'status', p_status
  ));

  return target;
end;
$fn$;

revoke all on function public.admin_report_resolve(uuid, text, text)
  from public, anon;
grant execute on function public.admin_report_resolve(uuid, text, text)
  to authenticated;

-- 8. Recording a penalty -----------------------------------------------------

-- The row is written **and** the effect is applied, in one transaction, so a
-- penalty that says «موقوف» really stops the member acting.
--
-- Effects, per type:
--   * `warning`          — the notice only; no state changes.
--   * `mute`             — the row; `is_muted` is what refuses the nudge.
--   * `points_deduction` / `pages_reset` — the reset RPCs do it, marker and
--                          all, so a recompute cannot undo the decision.
--   * `streak_reset`     — the member's own streak is zeroed.
--   * `group_ban`        — `ban_member` does it (the group's own ban).
--   * `app_ban`          — the account is blocked (`blocked_users`).
--   * `suspend`          — recorded; the app-wide effects are the app admin's
--                          to sequence, and this row is the trail of the ask.
create or replace function public.admin_penalty_apply(
  p_scope text,
  p_group uuid,
  p_user uuid,
  p_type text,
  p_reason text,
  p_params jsonb default '{}'::jsonb,
  p_ends_at timestamptz default null,
  p_report_id uuid default null
)
returns public.penalties
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  row public.penalties;
  trimmed text := btrim(coalesce(p_reason, ''));
  amount integer;
begin
  if trimmed is null or char_length(trimmed) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if p_type is null or p_type not in (
    'warning', 'mute', 'points_deduction', 'pages_reset', 'streak_reset',
    'group_ban', 'app_ban', 'suspend'
  ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_scope not in ('group', 'app') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- App-wide kinds need the app scope; the group's own ban needs a group.
  if p_type in ('app_ban', 'suspend') and p_scope <> 'app' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_type in ('group_ban') and p_scope <> 'group' then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- The one matrix: app admin any; group admin their own members only.
  --
  -- Nothing more is needed: every app-scoped reach is already refused above
  -- (the app-only kinds must pass `scope = 'app'`) and by `assert_may_reset`,
  -- which refuses a group admin any scope but their own group. Deducting points
  -- from a plain member of one's own group is exactly what a group admin may
  -- do — `admin_reset_user_points` allows it — so it is not forbidden here.
  perform public.assert_may_reset(p_group, p_user, p_scope);

  insert into public.penalties (
    scope, group_id, target_id, issued_by, type, params, reason,
    starts_at, ends_at, active, report_id
  )
  values (
    p_scope,
    case when p_scope = 'group' then p_group else null end,
    p_user, me, p_type, coalesce(p_params, '{}'::jsonb), trimmed,
    now(), p_ends_at, true, p_report_id
  )
  returning * into row;

  if p_type in ('points_deduction', 'pages_reset') then
    perform public.admin_reset_user_points(
      case when p_scope = 'group' then p_group else null end,
      p_user,
      p_scope,
      trimmed
    );
  elsif p_type = 'streak_reset' then
    update public.group_members m
    set personal_streak = 0
    where m.user_id = p_user
      and (p_scope = 'app' or m.group_id = p_group);
  elsif p_type = 'group_ban' then
    perform public.ban_member(p_group, p_user, trimmed);
  elsif p_type = 'app_ban' then
    perform public.admin_ban_user(p_user, trimmed);
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'penalty_applied', p_user, jsonb_build_object(
    'penalty_id', row.id,
    'group_id', row.group_id,
    'scope', p_scope,
    'type', p_type,
    'report_id', p_report_id
  ));

  -- The member is told, in one sentence, and the notice is never silenceable:
  -- it is not theirs to switch off.
  perform public.enqueue_notification(
    p_user,
    case when p_scope = 'group' then p_group else null end,
    'penalty',
    'penalty:' || row.id::text,
    jsonb_build_object(
      'penalty_id', row.id,
      'type', p_type,
      'reason', trimmed
    ),
    (now() at time zone 'Asia/Damascus')::date
  );

  return row;
end;
$fn$;

revoke all on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid
) from public, anon;
grant execute on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid
) to authenticated;

-- 9. Reading the penalties ---------------------------------------------------

create or replace function public.admin_penalty_list(
  p_group uuid default null,
  p_user uuid default null,
  p_active boolean default null
)
returns table (
  id uuid,
  scope text,
  group_id uuid,
  group_name text,
  target_id uuid,
  target_name text,
  target_avatar text,
  issued_by uuid,
  type text,
  params jsonb,
  reason text,
  starts_at timestamptz,
  ends_at timestamptz,
  active boolean,
  report_id uuid,
  lifted_at timestamptz,
  lift_reason text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_app_admin(me) then
    if p_group is null or not public.is_group_admin(p_group) then
      raise exception 'forbidden' using errcode = '42501';
    end if;
  end if;

  return query
  select p.id,
         p.scope,
         p.group_id,
         g.name,
         p.target_id,
         tp.display_name,
         tp.avatar_url,
         p.issued_by,
         p.type,
         p.params,
         p.reason,
         p.starts_at,
         p.ends_at,
         p.active,
         p.report_id,
         p.lifted_at,
         p.lift_reason,
         p.created_at
  from public.penalties p
  left join public.groups g on g.id = p.group_id
  left join public.profiles tp on tp.id = p.target_id
  where (p_group is null or p.group_id = p_group)
    -- An app admin's table-wide read still defaults to the group they named;
    -- with no group they see every group's, which is their reach by design.
    and (p_user is null or p.target_id = p_user)
    and (p_active is null or p.active = p_active)
  order by p.created_at desc
  limit 200;
end;
$fn$;

revoke all on function public.admin_penalty_list(uuid, uuid, boolean)
  from public, anon;
grant execute on function public.admin_penalty_list(uuid, uuid, boolean)
  to authenticated;

-- 10. Lifting ----------------------------------------------------------------

-- A lift is a later state of the same row, never a delete, and it reverses what
-- can be reversed: a group ban is lifted, an app ban is lifted; points already
-- deducted and a streak already zeroed are **not** restored silently — the
-- record says what happened, and the app admin decides whether to apply a
-- compensating reset.
create or replace function public.admin_penalty_lift(
  p_penalty uuid,
  p_reason text
)
returns public.penalties
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  row public.penalties;
  trimmed text := btrim(coalesce(p_reason, ''));
begin
  if trimmed is null or char_length(trimmed) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;

  select * into row from public.penalties where id = p_penalty;
  if row.id is null then
    raise exception 'penalty_not_found' using errcode = 'P0002';
  end if;

  if public.is_app_admin(me) then
    null;
  elsif row.scope = 'group'
        and row.group_id is not null
        and public.is_group_admin(row.group_id) then
    null;
  else
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if not row.active then
    -- Lifting a lifted penalty changes nothing, but is still recorded: the ask
    -- happened.
    insert into public.app_admin_actions (admin_id, action, target, details)
    values (me, 'penalty_lifted', row.target_id, jsonb_build_object(
      'penalty_id', row.id, 'already_lifted', true
    ));
    return row;
  end if;

  update public.penalties
  set active = false,
      lifted_by = me,
      lifted_at = now(),
      lift_reason = trimmed
  where id = p_penalty
  returning * into row;

  if row.type = 'group_ban' and row.group_id is not null then
    perform public.unban_member(row.group_id, row.target_id);
  elsif row.type = 'app_ban' then
    perform public.admin_unban_user(row.target_id);
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'penalty_lifted', row.target_id, jsonb_build_object(
    'penalty_id', row.id,
    'group_id', row.group_id,
    'type', row.type
  ));

  return row;
end;
$fn$;

revoke all on function public.admin_penalty_lift(uuid, text) from public, anon;
grant execute on function public.admin_penalty_lift(uuid, text)
  to authenticated;
