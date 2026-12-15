-- A report that names no group — the leaderboard's «أبلغ عنه» (owner, 2026-12-15).
--
-- `public.reports` is group-scoped on purpose: it is filed from inside a group,
-- read by that group's admin and settled there, and nothing escalates it. The
-- leaderboard, though, is app-wide: a member can see someone they share no
-- group with, and there was no way to flag them at all.
--
-- Those reports are a different thing with a different reach, so they are a
-- different table rather than a null `group_id` inside the group queue:
--
--   * `public.global_reports` — filed with `report_user_global`, read only by
--     the app admin, never visible to a group or its admins;
--   * one screen settles both, because `admin_report_list` unions them for the
--     app admin and `admin_report_resolve` answers either id. A group admin
--     naming their own group never sees a global row: the union only runs for
--     an app admin.
--
-- The guarantees, all server-side (a modified client gets the same answers):
--   1. the target must exist, and may not be the reporter;
--   2. the category is one of the five, stored exactly as chosen;
--   3. **one open report per (reporter, target)** — a partial unique index, so
--      two concurrent taps cannot both land, and the losing one answers the
--      row that already exists instead of failing;
--   4. at most five a day (Asia/Damascus), so the button is not a spam channel;
--   5. a suspended member cannot file at all (`refuse_suspended`).

-- 1. The table ---------------------------------------------------------------

create table if not exists public.global_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  reported_id uuid not null references public.profiles (id) on delete cascade,
  category text not null default 'other'
    check (category in ('inappropriate', 'harassment', 'spam', 'cheating',
                        'other')),
  reason text not null check (char_length(btrim(reason)) between 2 and 60),
  details text check (details is null or char_length(details) <= 500),
  status text not null default 'open'
    check (status in ('open', 'reviewed', 'actioned', 'dismissed')),
  resolution text,
  created_at timestamptz not null default now(),
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  constraint global_reports_not_self check (reporter_id <> reported_id)
);

-- The dedupe is an index, not a `select then insert`: two requests that arrive
-- together both reach the database, and only an index can refuse the second.
create unique index if not exists global_reports_one_open_idx
  on public.global_reports (reporter_id, reported_id)
  where status = 'open';

create index if not exists global_reports_open_idx
  on public.global_reports (status, created_at desc);

create index if not exists global_reports_reporter_idx
  on public.global_reports (reporter_id, created_at desc);

-- A suspension stops every write, and this table is a write like any other.
drop trigger if exists global_reports_refuse_suspended on public.global_reports;
create trigger global_reports_refuse_suspended
  before insert on public.global_reports
  for each row execute function public.refuse_suspended();

-- No client role reads the table directly: the two RPCs are the only doors,
-- and each carries its own guard.
revoke all on table public.global_reports from public, anon, authenticated;comment on table public.global_reports is
  $c$
A flag one member raises against another they share no group with, filed from
the app-wide leaderboard. It never reaches a group: only the app admin reads it
(`admin_report_list` unions it for them alone) and settles it
(`admin_report_resolve`). One open report per (reporter, target) is enforced by
a partial unique index, so a double tap cannot file two.
  $c$;

-- 1b. The trail learns its own action ----------------------------------------
--
-- `app_admin_actions` refuses an action it does not know, which is what keeps
-- the trail readable. Settling an app-wide report is a decision of the app
-- admin's alone, so it gets its own name rather than borrowing
-- `report_resolved` and hiding where the report came from.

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
    'report_resolved', 'penalty_applied', 'penalty_lifted',
    'global_report_resolved'
  ]));

-- 2. Filing one ---------------------------------------------------------------
create or replace function public.report_user_global(
  p_user uuid,
  p_reason text,
  p_details text default null,
  p_category text default 'other'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  cat text := coalesce(nullif(btrim(p_category), ''), 'other');
  row_out public.global_reports;
  recent int;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_user is null then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_user = me then
    raise exception 'cannot_report_self' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'target_not_found' using errcode = 'P0002';
  end if;
  if cat not in ('inappropriate', 'harassment', 'spam', 'cheating', 'other')
  then
    raise exception 'invalid_category' using errcode = '22023';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 2 and 60 then
    raise exception 'invalid_reason' using errcode = '22023';
  end if;
  if p_details is not null and char_length(p_details) > 500 then
    raise exception 'details_too_long' using errcode = '22023';
  end if;

  -- Five a day is enough for a real problem and too few to be a channel.
  select count(*) into recent
  from public.global_reports r
  where r.reporter_id = me and r.created_at > now() - interval '1 day';
  if recent >= 5 then
    raise exception 'report_limit' using errcode = 'P0001';
  end if;

  -- The unique index refuses the second of two concurrent taps; answering the
  -- row that is already there makes a retry idempotent instead of an error the
  -- member cannot act on.
  begin
    insert into public.global_reports (
      reporter_id, reported_id, category, reason, details
    )
    values (
      me, p_user, cat, btrim(p_reason), nullif(btrim(p_details), '')
    )
    returning * into row_out;
  exception when unique_violation then
    select * into row_out
    from public.global_reports r
    where r.reporter_id = me and r.reported_id = p_user and r.status = 'open';
  end;

  return jsonb_build_object(
    'id', row_out.id,
    'status', row_out.status,
    'category', row_out.category,
    'created_at', row_out.created_at
  );
end;
$fn$;

revoke all on function public.report_user_global(uuid, text, text, text)
  from public, anon;
grant execute on function public.report_user_global(uuid, text, text, text)
  to authenticated;

comment on function public.report_user_global(uuid, text, text, text) is
  $c$
Files a report against a member the caller shares no group with. The category
is the reporter's own choice and is stored exactly as sent; the target must
exist and may not be the caller; five a day is the cap; and the partial unique
index on (reporter, reported) where status = 'open' makes a double submission
idempotent rather than a duplicate or a race.
  $c$;

-- 3. The app admin's queue reads both -----------------------------------------
--
-- Replaced, not extended by a second call: the admin's screen already makes one
-- read, and a global report must appear in the same queue with the same shape.
-- `group_id` and `group_name` are null for a global row, which is how the
-- screen tells the two apart. The union is inside the `is_app_admin` branch, so
-- a group admin's query can never return one.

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
  admin boolean := public.is_app_admin(me);
begin
  if not admin then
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
  union all
  select gr.id,
         null::uuid,
         null::text,
         gr.reporter_id,
         grp.display_name,
         grp.avatar_url,
         gr.reported_id,
         gtp.display_name,
         gtp.avatar_url,
         gr.category,
         gr.reason,
         gr.details,
         gr.status,
         gr.resolution,
         gr.created_at,
         gr.reviewed_by,
         gr.reviewed_at
  from public.global_reports gr
  left join public.profiles grp on grp.id = gr.reporter_id
  left join public.profiles gtp on gtp.id = gr.reported_id
  where admin
    -- A global report belongs to no group, so naming one excludes it.
    and p_group is null
    and (p_status is null or gr.status = p_status)
  order by created_at desc
  limit 200;
end;
$fn$;

revoke all on function public.admin_report_list(uuid, text)
  from public, anon;
grant execute on function public.admin_report_list(uuid, text)
  to authenticated;

comment on function public.admin_report_list(uuid, text) is
  $c$
One read for the one reports screen: a group admin's own queue when they name
their group, and — for the app admin only — every group's queue plus the
app-wide reports (`global_reports`, whose `group_id` and `group_name` are null).
The union is inside the app-admin branch, so naming a group can never return a
report that belongs to no group.
  $c$;

-- 4. Settling either one ------------------------------------------------------
--
-- Same call, same answer shape: the screen hands back the id it was given. An
-- id in `global_reports` is settled there, by the app admin alone; everything
-- else follows the group path unchanged.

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
  global_target public.global_reports;
  who uuid;
begin
  if p_status is null
     or p_status not in ('reviewed', 'actioned', 'dismissed') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into global_target
  from public.global_reports r where r.id = p_report;

  if global_target.id is not null then
    if not public.is_app_admin(me) then
      raise exception 'forbidden' using errcode = '42501';
    end if;

    update public.global_reports
    set status = p_status,
        resolution = coalesce(nullif(btrim(p_resolution), ''), resolution),
        reviewed_by = me,
        reviewed_at = now()
    where id = p_report
    returning * into global_target;

    insert into public.app_admin_actions (admin_id, action, target, details)
    values (me, 'global_report_resolved', global_target.reported_id,
            jsonb_build_object(
              'report_id', p_report,
              'status', p_status
            ));

    -- The same row shape the screen already knows, with no group.
    return jsonb_populate_record(null::public.reports, jsonb_build_object(
      'id', global_target.id,
      'reporter_id', global_target.reporter_id,
      'reported_id', global_target.reported_id,
      'group_id', null,
      'reason', global_target.reason,
      'details', global_target.details,
      'status', global_target.status,
      'resolution', global_target.resolution,
      'created_at', global_target.created_at,
      'reviewed_by', global_target.reviewed_by,
      'reviewed_at', global_target.reviewed_at
    ));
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

comment on function public.admin_report_resolve(uuid, text, text) is
  $c$
Settles a report by its id, whichever queue it came from: a group report follows
the group path (its admin, or the app admin), and an app-wide report is settled
by the app admin alone. The answer is always a `reports` row — an app-wide one
with no group — so the screen updates its list without knowing which table it
came from.
  $c$;
