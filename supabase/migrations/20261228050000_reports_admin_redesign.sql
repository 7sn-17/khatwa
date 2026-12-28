-- Reports & penalties — application-administration only, richer sanctions,
-- report notifications, report deletion and safer penalty delivery.
--
-- Owner device-test round (2026-12-28):
--   * Every report notifies all app admins (inbox + push); group admins no
--     longer read or settle reports.
--   * reports and penalties are app-admin only at the report boundaries;
--     existing penalty permission matrix stays intact for the member/profile
--     surfaces (group admins may still warn/reset their own plain members).
--   * penalties: pages_reset actually resets pages (not points); a
--     points_deduction with an amount performs a real partial deduction
--     through admin_adjust_user_totals (durable adjustment), while a legacy
--     empty-params call keeps its reset behaviour.
--   * penalties.report_id is no longer FK-bound to reports, so a penalty can
--     settle a global report too.
--   * app admin can delete a report from the log, audited as report_deleted.
--   * every penalty notice carries its type/amount/end so the sender renders
--     a clear, specific Arabic notice for the penalized member.

alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action = any (array[
    'limit_approved', 'limit_rejected', 'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned', 'broadcast', 'warning_sent',
    'user_deleted', 'suggestion_deleted', 'suggestion_restored',
    'suggestion_replied', 'suggestion_reply_cleared',
    'user_points_reset', 'user_pages_reset', 'user_totals_adjusted',
    'report_resolved', 'penalty_applied', 'penalty_lifted',
    'global_report_resolved', 'verification_badge_set', 'report_deleted'
  ]));

alter table public.penalties
  drop constraint if exists penalties_report_id_fkey;

-- 1. Filing reports notifies every app admin --------------------------------
create or replace function public.report_member(
  p_group uuid,
  p_reported uuid,
  p_reason text,
  p_details text default null,
  p_category text default 'other'
)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  created public.reports;
  grp_name text;
  reported_name text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  recent int;
  cat text := coalesce(nullif(btrim(p_category), ''), 'other');
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if cat not in ('inappropriate', 'harassment', 'spam', 'cheating', 'other') then
    raise exception 'invalid_category' using errcode = '22023';
  end if;
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if p_reported = me then
    raise exception 'cannot_report_self' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_reported and not m.is_banned
  ) then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 2 and 60 then
    raise exception 'invalid_reason' using errcode = '22023';
  end if;
  if p_details is not null and char_length(p_details) > 500 then
    raise exception 'details_too_long' using errcode = '22023';
  end if;

  -- One report per person per group per day, and a hard daily cap: the button
  -- must not become a spam channel (free tier, §3.2).
  if exists (
    select 1 from public.reports r
    where r.reporter_id = me and r.reported_id = p_reported
      and r.group_id = p_group
      and (r.created_at at time zone 'Asia/Damascus')::date = today
  ) then
    raise exception 'already_reported_today' using errcode = 'P0001';
  end if;
  select count(*) into recent
  from public.reports r
  where r.reporter_id = me and r.created_at > now() - interval '1 day';
  if recent >= 10 then
    raise exception 'report_limit' using errcode = 'P0001';
  end if;

  select name into grp_name from public.groups where id = p_group;
  select display_name into reported_name from public.profiles where id = p_reported;

  insert into public.reports (
    reporter_id, reported_id, group_id, reason, details, category
  )
  values (
    me, p_reported, p_group, btrim(p_reason), nullif(btrim(p_details), ''), cat
  )
  returning * into created;

  -- Reports belong to the application administration only. Every app admin
  -- gets one inbox+push notice for this report (never the group admins).
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    p.id, p_group, 'report_received',
    'report_received:' || created.id::text || ':' || p.id::text,
    today,
    jsonb_build_object(
      'report_id', created.id,
      'reported', reported_name,
      'reason', btrim(p_reason),
      'group', grp_name,
      'scope', 'group'
    )
  from public.profiles p
  where p.is_app_admin
  on conflict (dedupe_key) do nothing;

  return created;
end;
$fn$;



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
  created_now boolean := false;
  reported_name text;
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
    created_now := true;
  exception when unique_violation then
    select * into row_out
    from public.global_reports r
    where r.reporter_id = me and r.reported_id = p_user and r.status = 'open';
  end;

  -- A newly filed public report notifies every app admin (inbox + push);
  -- an idempotent retry of the same open report does not notify twice.
  if created_now then
    select display_name into reported_name from public.profiles where id = p_user;
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      p.id, null, 'report_received',
      'report_received:' || row_out.id::text || ':' || p.id::text,
      (now() at time zone 'Asia/Damascus')::date,
      jsonb_build_object(
        'report_id', row_out.id,
        'reported', reported_name,
        'reason', btrim(p_reason),
        'scope', 'global'
      )
    from public.profiles p
    where p.is_app_admin
    on conflict (dedupe_key) do nothing;
  end if;

  return jsonb_build_object(
    'id', row_out.id,
    'status', row_out.status,
    'category', row_out.category,
    'created_at', row_out.created_at
  );
end;
$fn$;



-- 2. The report queue is app-admin only --------------------------------------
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
  -- Reports are application-administration only: group admins have no queue.
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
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
  where p_group is null
    and (p_status is null or gr.status = p_status)
  order by created_at desc
  limit 200;
end;
$fn$;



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
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_status is null
     or p_status not in ('reviewed', 'actioned', 'dismissed') then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into global_target
  from public.global_reports r where r.id = p_report;

  if global_target.id is not null then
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



-- 3. Delete a report from the log (app-admin only) ---------------------------
create or replace function public.admin_report_delete(p_report uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target public.reports;
  global_target public.global_reports;
begin
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_report is null then
    raise exception 'report_not_found' using errcode = 'P0002';
  end if;

  select * into global_target from public.global_reports where id = p_report;
  if global_target.id is not null then
    insert into public.app_admin_actions (admin_id, action, target, details)
    values (me, 'report_deleted', global_target.reported_id,
      jsonb_build_object(
        'report_id', p_report,
        'scope', 'global',
        'reported_id', global_target.reported_id,
        'reporter_id', global_target.reporter_id,
        'status', global_target.status
      ));
    update public.penalties set report_id = null where report_id = p_report;
    delete from public.notifications_log n
     where n.type = 'report_received'
       and coalesce(n.data ->> 'report_id', '') = p_report::text;
    delete from public.global_reports where id = p_report;
    return;
  end if;

  select * into target from public.reports where id = p_report;
  if target.id is null then
    raise exception 'report_not_found' using errcode = 'P0002';
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'report_deleted', target.reported_id,
    jsonb_build_object(
      'report_id', p_report,
      'scope', 'group',
      'group_id', target.group_id,
      'reported_id', target.reported_id,
      'reporter_id', target.reporter_id,
      'status', target.status
    ));
  update public.penalties set report_id = null where report_id = p_report;
  delete from public.notifications_log n
   where n.type = 'report_received'
     and coalesce(n.data ->> 'report_id', '') = p_report::text;
  delete from public.reports where id = p_report;
end;
$fn$;

revoke all on function public.admin_report_delete(uuid) from public, anon;
grant execute on function public.admin_report_delete(uuid) to authenticated;

-- 4. Penalty effects and richer notice payload -------------------------------
create or replace function public.admin_penalty_apply(
  p_scope text,
  p_group uuid,
  p_user uuid,
  p_type text,
  p_reason text,
  p_params jsonb default '{}'::jsonb,
  p_ends_at timestamptz default null,
  p_report_id uuid default null,
  p_preset text default null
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
  span interval;
  ends timestamptz;
  amount integer;
  current_points bigint;
  target_points bigint;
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

  -- The window belongs to the server. A caller that hands one in is refused by
  -- name rather than quietly ignored, so the refusal is visible and testable.
  if p_ends_at is not null then
    raise exception 'preset_required' using errcode = '22023';
  end if;

  -- A named preset becomes an interval; a pair that is not on the table is a
  -- refusal, not a silent indefinite sanction.
  if p_preset is not null then
    span := public.sanction_preset_interval(p_type, p_preset);
    if span is null then
      raise exception 'invalid_preset' using errcode = '22023';
    end if;
    ends := now() + span;
  end if;

  -- The one matrix: app admin any; group admin their own members only.
  perform public.assert_may_reset(p_group, p_user, p_scope);

  insert into public.penalties (
    scope, group_id, target_id, issued_by, type, params, reason,
    starts_at, ends_at, active, report_id
  )
  values (
    p_scope,
    case when p_scope = 'group' then p_group else null end,
    p_user, me, p_type, coalesce(p_params, '{}'::jsonb), trimmed,
    now(), ends, true, p_report_id
  )
  returning * into row;

  if p_type = 'points_deduction' then
    -- A specific amount is a real deduction, not a full zeroing. The legacy
    -- empty-params call keeps its old full-reset behaviour for old clients.
    amount := nullif(coalesce(p_params ->> 'amount', ''), '')::integer;
    if amount is not null and amount > 0 then
      if not public.is_app_admin(me) then
        raise exception 'forbidden' using errcode = '42501';
      end if;
      select mp.points into current_points
      from public.member_points_pages(p_user) mp;
      current_points := coalesce(current_points, 0);
      if current_points > 0 then
        target_points := greatest(current_points - amount, 0);
        if target_points <> current_points then
          perform public.admin_adjust_user_totals(
            p_user, trimmed, null, target_points, false
          );
        end if;
      end if;
    else
      perform public.admin_reset_user_points(
        case when p_scope = 'group' then p_group else null end,
        p_user,
        case when p_scope = 'group' then 'group' else 'global' end,
        trimmed
      );
    end if;
  elsif p_type = 'pages_reset' then
    perform public.admin_reset_user_pages(
      case when p_scope = 'group' then p_group else null end,
      p_user,
      case when p_scope = 'group' then 'group' else 'global' end,
      trimmed
    );
  elsif p_type = 'streak_reset' then
    update public.group_members m
    set personal_streak = 0
    where m.user_id = p_user
      and (p_scope = 'app' or m.group_id = p_group);
    update public.streaks s
    set personal_streak = 0,
        updated_at = now()
    where s.user_id = p_user
      and (p_scope = 'app' or s.group_id = p_group);
    update public.user_progress up
    set personal_streak = 0,
        updated_at = now()
    where up.user_id = p_user;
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
    'report_id', p_report_id,
    'ends_at', ends,
    'preset', p_preset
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
      'reason', trimmed,
      'ends_at', ends,
      'scope', p_scope,
      'amount', amount,
      'preset', p_preset
    ),
    (now() at time zone 'Asia/Damascus')::date
  );

  return row;
end;
$fn$;



revoke all on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid, text
) from public, anon;
grant execute on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid, text
) to authenticated;
