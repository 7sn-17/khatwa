-- Admin adjustment semantics, ranking snapshots, full member reset and
-- app-admin group-profile access (owner, 2026-12-29).
--
-- 1. Adjustments are attributed to the historical days they correct, never
--    dumped as a negative row on the execution day when historical capacity
--    exists; days never become negative.
-- 2. A new increase RPC accepts one or many past/today days with independent
--    pages/points; future days are refused. Pages changes move the reading
--    pointer/wird/mushaf position; points-only changes do not.
-- 3. admin_reset_user_all resets the member's whole progress while preserving
--    account, membership/roles, settings, bookmarks and verification badges.
-- 4. ranking_values computes weekly/monthly from the requested day's season
--    bounds even for historical days; season_standings uses the same adjusted
--    source and dense_rank as the board; ranking_places is rebuilt from launch.
-- 5. member_profile_summary lets an app admin read group context without
--    being a member, while ordinary non-members still get forbidden.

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
    'global_report_resolved', 'verification_badge_set', 'report_deleted',
    'verification_badge_config_updated', 'user_full_reset'
  ]));

-- Distribute a negative adjustment over dated day balances, newest first.
-- p_before_day = only days strictly before that date; p_max_day = upper bound.
-- Returns {points_applied, pages_applied, entries:[{day,points,pages}]}.
create or replace function public.admin_distribute_day_deltas(
  p_user uuid,
  p_points bigint,
  p_pages bigint,
  p_reason text,
  p_created_by uuid,
  p_before_day date default null,
  p_max_day date default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  rec record;
  rem_points bigint := greatest(coalesce(p_points, 0), 0);
  rem_pages bigint := greatest(coalesce(p_pages, 0), 0);
  take_points bigint;
  take_pages bigint;
  entries jsonb := '[]'::jsonb;
  applied_points bigint := 0;
  applied_pages bigint := 0;
  max_day date := coalesce(p_max_day, (now() at time zone 'Asia/Damascus')::date);
begin
  if rem_points = 0 and rem_pages = 0 then
    return jsonb_build_object(
      'points_applied', 0, 'pages_applied', 0, 'entries', entries
    );
  end if;

  for rec in
    select d.day, d.points, d.pages
    from public.adjusted_global_points_days d
    where d.user_id = p_user
      and d.day <= max_day
      and (p_before_day is null or d.day < p_before_day)
      and (d.points > 0 or d.pages > 0)
    order by d.day desc
  loop
    take_points := least(rem_points, greatest(rec.points, 0));
    take_pages := least(rem_pages, greatest(rec.pages, 0));
    if take_points > 0 or take_pages > 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (
        p_user, rec.day, -take_points, -take_pages, p_reason, p_created_by
      );
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', rec.day, 'points', -take_points, 'pages', -take_pages
      ));
      applied_points := applied_points + take_points;
      applied_pages := applied_pages + take_pages;
      rem_points := rem_points - take_points;
      rem_pages := rem_pages - take_pages;
    end if;
    exit when rem_points = 0 and rem_pages = 0;
  end loop;

  return jsonb_build_object(
    'points_applied', applied_points,
    'pages_applied', applied_pages,
    'entries', entries
  );
end;
$fn$;
revoke all on function public.admin_distribute_day_deltas(
  uuid, bigint, bigint, text, uuid, date, date
) from public, anon, authenticated;

-- Consume a positive pages adjustment first, preserving the old behaviour
-- that a reduction removes positive additions before real page_reads.
create or replace function public.admin_consume_positive_pages(
  p_user uuid,
  p_amount bigint
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  rec record;
  take bigint;
  rem bigint := greatest(coalesce(p_amount, 0), 0);
  consumed bigint := 0;
begin
  for rec in
    select a.id, a.pages_delta
    from public.member_adjustments a
    where a.user_id = p_user and a.pages_delta > 0
    order by a.day desc, a.id desc
  loop
    exit when rem <= 0;
    take := least(rec.pages_delta, rem);
    if take >= rec.pages_delta then
      if exists (
        select 1 from public.member_adjustments a
        where a.id = rec.id and a.points_delta = 0
      ) then
        delete from public.member_adjustments where id = rec.id;
      else
        update public.member_adjustments
          set pages_delta = 0 where id = rec.id;
      end if;
    else
      update public.member_adjustments
        set pages_delta = pages_delta - take where id = rec.id;
    end if;
    rem := rem - take;
    consumed := consumed + take;
  end loop;
  return consumed;
end;
$fn$;
revoke all on function public.admin_consume_positive_pages(uuid, bigint)
  from public, anon, authenticated;

-- Move the personal reading pointer / mushaf position and reopen or reissue
-- today's assignment. p_mode: 'decrease' reopens today's existing assignment
-- from the next page; 'increase' reissues a pending assignment; 'reset' deletes
-- today's assignment and leaves Today to issue a fresh one.
create or replace function public.admin_apply_reading_pointer(
  p_user uuid,
  p_pointer integer,
  p_mode text
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  desired integer := least(greatest(coalesce(p_pointer, 0), 0), 604);
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  insert into public.user_progress (user_id, page_pointer, cycle_id, updated_at)
  values (p_user, desired, gen_random_uuid(), now())
  on conflict (user_id) do update
    set page_pointer = excluded.page_pointer,
        updated_at = now();

  update public.group_members
    set personal_page_pointer = desired
    where user_id = p_user;

  if desired between 1 and 604 then
    insert into public.reading_positions (user_id, page, updated_at, synced_at)
    values (p_user, desired, now(), now())
    on conflict (user_id) do update
      set page = excluded.page, updated_at = now(), synced_at = now();
  else
    delete from public.reading_positions where user_id = p_user;
  end if;

  if p_mode = 'decrease' then
    -- Reopen today's assignment from the next page while keeping the original
    -- range so retained pages remain counted; pages above the target lose
    -- their cycle credit so re-reading them counts naturally again.
    delete from public.completions c
      using public.daily_assignments a
      where c.assignment_id = a.id
        and a.user_id = p_user and a.assignment_date = today;
    delete from public.bids where user_id = p_user and day = today;
    delete from public.page_credits
      where user_id = p_user and page > desired;
    update public.daily_assignments a
      set status = 'pending',
          completed_at = null,
          start_page = least(
            a.start_page,
            a.end_page,
            coalesce((
              select min(pr.page) from public.page_reads pr
              where pr.user_id = p_user and pr.day = today
            ), desired + 1)
          ),
          start_pointer = desired,
          current_page = least(
            greatest(desired + 1, a.start_page), a.end_page
          )
      where a.user_id = p_user and a.assignment_date = today;
  elsif p_mode = 'increase' then
    -- Move the open day's range forward without dropping pages already
    -- counted today; completed days stay untouched.
    update public.daily_assignments a
      set end_page = least(greatest(
            a.end_page,
            desired + coalesce((
              select g.pages_per_day from public.groups g where g.id = a.group_id
            ), 1)
          ), 604),
          start_pointer = desired,
          current_page = least(
            greatest(desired + 1, a.start_page), 604
          )
      where a.user_id = p_user and a.assignment_date = today
        and a.status = 'pending';
  end if;

end;
$fn$;
revoke all on function public.admin_apply_reading_pointer(uuid, integer, text)
  from public, anon, authenticated;

-- Legacy repair: negative admin adjustment rows that were booked on their
-- execution day (created the same Damascus day) are moved to historical days
-- before that day's week start, newest first, never exceeding any day. This is
-- the generic rule behind Wajed Shaker's 45 pages / 55 points repair.
create or replace function public.repair_legacy_negative_adjustments()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  rec record;
  week_start date;
  capacity_points bigint;
  capacity_pages bigint;
  res jsonb;
  fixed integer := 0;
begin
  for rec in
    select a.*
    from public.member_adjustments a
    where a.created_by is not null
      and coalesce(a.reason, '') <> 'absence_penalty'
      and (a.points_delta < 0 or a.pages_delta < 0)
      and a.day = (a.created_at at time zone 'Asia/Damascus')::date
    order by a.id
  loop
    select sb.start_day into week_start
    from public.season_bounds('weekly', rec.day) sb;
    select
      coalesce(sum(greatest(d.points, 0)), 0),
      coalesce(sum(greatest(d.pages, 0)), 0)
      into capacity_points, capacity_pages
    from public.adjusted_global_points_days d
    where d.user_id = rec.user_id
      and d.day < week_start;
    if capacity_points < greatest(-rec.points_delta, 0)
       or capacity_pages < greatest(-rec.pages_delta, 0) then
      continue;
    end if;

    delete from public.member_adjustments where id = rec.id;
    res := public.admin_distribute_day_deltas(
      rec.user_id,
      greatest(-rec.points_delta, 0),
      greatest(-rec.pages_delta, 0),
      rec.reason,
      rec.created_by,
      week_start,
      week_start - 1
    );
    if (res ->> 'points_applied')::bigint
         = greatest(-rec.points_delta, 0)
       and (res ->> 'pages_applied')::bigint
         = greatest(-rec.pages_delta, 0) then
      perform public.refresh_global_total_for(rec.user_id);
      perform public.evaluate_user_badges(rec.user_id);
      fixed := fixed + 1;
      insert into public.app_admin_actions (admin_id, action, target, details)
      values (rec.created_by, 'user_totals_adjusted', rec.user_id,
        jsonb_build_object(
          'reason', rec.reason,
          'repair', 'legacy_execution_day_negative_adjustment',
          'original_day', rec.day,
          'points_moved', -rec.points_delta,
          'pages_moved', -rec.pages_delta,
          'days', res -> 'entries'
        ));
    else
      -- Should not happen after capacity check, but never lose the original.
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by, created_at
      ) values (
        rec.user_id, rec.day, rec.points_delta, rec.pages_delta,
        rec.reason, rec.created_by, rec.created_at
      );
    end if;
  end loop;
  return fixed;
end;
$fn$;
revoke all on function public.repair_legacy_negative_adjustments()
  from public, anon, authenticated;

-- Run the generic repair once for existing data.
do $repair$
begin
  perform public.repair_legacy_negative_adjustments();
end;
$repair$;

-- The old adjustment RPC, with historical distribution and pointer handling.
create or replace function public.admin_adjust_user_totals(
  p_user uuid,
  p_reason text,
  p_pages_target bigint default null,
  p_points_target bigint default null,
  p_auto_points boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  today date := (now() at time zone 'Asia/Damascus')::date;
  base_points_before bigint;
  base_pages_before bigint;
  adj_points_before bigint;
  adj_pages_before bigint;
  points_before bigint;
  pages_before bigint;
  points_after bigint;
  pages_after bigint;
  pages_removed bigint := 0;
  pages_added bigint := 0;
  reduce_by bigint;
  residual_pages bigint := 0;
  consume bigint;
  delta_points bigint;
  delta_pages bigint;
  settled_points bigint;
  settled_pages bigint;
  res jsonb;
  entries jsonb := '[]'::jsonb;
  current_points bigint;
  page_points_remaining bigint;
  base_pages_after bigint;
  points_drop bigint := 0;
  desired_pointer integer;
  old_pointer integer;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if reason is null or length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if p_pages_target is not null and p_pages_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_points_target is not null and p_points_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_auto_points and p_points_target is not null then
    raise exception 'invalid_adjustment' using errcode = '22023';
  end if;

  select coalesce(sum(d.points), 0), coalesce(sum(d.pages), 0)
    into points_before, pages_before
  from public.adjusted_global_points_days d
  where d.user_id = p_user;

  select coalesce(sum(g.points), 0), coalesce(sum(g.pages), 0)
    into base_points_before, base_pages_before
  from public.global_points_days g where g.user_id = p_user;
  adj_points_before := points_before - base_points_before;
  adj_pages_before := pages_before - base_pages_before;

  if p_auto_points
     and (p_pages_target is null or p_pages_target >= pages_before) then
    raise exception 'auto_points_requires_page_reduction'
      using errcode = '22023';
  end if;
  if p_pages_target is null and not p_auto_points
     and (p_points_target is null or p_points_target = points_before) then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;
  if p_pages_target is not null
     and p_pages_target = pages_before and not p_auto_points
     and (p_points_target is null or p_points_target = points_before) then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;

  old_pointer := coalesce((
    select up.page_pointer from public.user_progress up where up.user_id = p_user
  ), 0);

  if p_pages_target is not null and p_pages_target < pages_before then
    reduce_by := pages_before - p_pages_target;
    consume := public.admin_consume_positive_pages(p_user, reduce_by);
    reduce_by := reduce_by - consume;
    if reduce_by > 0 then
      if reduce_by > 2147483647 then
        raise exception 'invalid_target' using errcode = '22023';
      end if;
      pages_removed := public.remove_latest_credited_pages(
        p_user, reduce_by::integer
      );
      residual_pages := greatest(reduce_by - pages_removed, 0);
      if residual_pages > 0 then
        res := public.admin_distribute_day_deltas(
          p_user, 0, residual_pages, reason, me, today, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
        if (res ->> 'pages_applied')::bigint < residual_pages then
          res := public.admin_distribute_day_deltas(
            p_user, 0, residual_pages - (res ->> 'pages_applied')::bigint,
            reason, me, null, today
          );
          entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
        end if;
      end if;
    end if;
    pages_after := p_pages_target;
    desired_pointer := case
      when p_pages_target <= 604 then p_pages_target::integer
      else least(greatest(old_pointer - (pages_before - p_pages_target), 0), 604)
    end;
  elsif p_pages_target is not null and p_pages_target > pages_before then
    pages_added := p_pages_target - pages_before;
    insert into public.member_adjustments (
      user_id, day, points_delta, pages_delta, reason, created_by
    ) values (p_user, today, 0, pages_added, reason, me);
    entries := entries || jsonb_build_array(jsonb_build_object(
      'day', today, 'points', 0, 'pages', pages_added
    ));
    pages_after := p_pages_target;
    desired_pointer := case
      when p_pages_target <= 604 then p_pages_target::integer
      else least(greatest(old_pointer + pages_added, 0), 604)
    end;
  else
    pages_after := pages_before;
  end if;

  if p_pages_target is not null and p_pages_target <> pages_before then
    perform public.admin_apply_reading_pointer(
      p_user, desired_pointer,
      case when p_pages_target < pages_before then 'decrease' else 'increase' end
    );
    if p_pages_target < pages_before and exists (
      select 1 from public.daily_assignments a
      where a.user_id = p_user and a.assignment_date = today
    ) then
      perform public.recompute_user_day(p_user, today);
    end if;
  end if;

  select coalesce(sum(d.points), 0) into current_points
  from public.adjusted_global_points_days d where d.user_id = p_user;

  if p_auto_points then
    select coalesce(sum(g.wird_points + g.extra_points), 0),
           coalesce(sum(g.pages), 0)
      into page_points_remaining, base_pages_after
    from public.global_points_days g where g.user_id = p_user;
    if residual_pages > 0 and page_points_remaining > 0 and base_pages_after > 0 then
      points_drop := least(
        page_points_remaining,
        ceil(residual_pages::numeric * page_points_remaining::numeric
          / base_pages_after::numeric)::bigint
      );
      res := public.admin_distribute_day_deltas(
        p_user, points_drop, 0, reason, me, today, today
      );
      entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      if (res ->> 'points_applied')::bigint < points_drop then
        res := public.admin_distribute_day_deltas(
          p_user, points_drop - (res ->> 'points_applied')::bigint,
          0, reason, me, null, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      end if;
    end if;
    select coalesce(sum(d.points), 0) into points_after
    from public.adjusted_global_points_days d where d.user_id = p_user;
  elsif p_points_target is not null then
    points_after := p_points_target;
    delta_points := points_after - current_points;
    if delta_points > 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (p_user, today, delta_points, 0, reason, me);
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', today, 'points', delta_points, 'pages', 0
      ));
    elsif delta_points < 0 then
      res := public.admin_distribute_day_deltas(
        p_user, -delta_points, 0, reason, me, today, today
      );
      entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      if (res ->> 'points_applied')::bigint < -delta_points then
        res := public.admin_distribute_day_deltas(
          p_user, (-delta_points) - (res ->> 'points_applied')::bigint,
          0, reason, me, null, today
        );
        entries := entries || coalesce(res -> 'entries', '[]'::jsonb);
      end if;
    end if;
  else
    -- No points target: preserve the member's points total across a pages
    -- change (pages and points are independent).
    points_after := points_before;
    delta_points := points_after - current_points;
    if delta_points <> 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (p_user, today, delta_points, 0, reason, me);
      entries := entries || jsonb_build_array(jsonb_build_object(
        'day', today, 'points', delta_points, 'pages', 0
      ));
    end if;
  end if;

  if points_after < 0 or pages_after < 0 then
    raise exception 'negative_total' using errcode = '22023';
  end if;

  perform public.refresh_global_total_for(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();

  select t.points, t.pages into settled_points, settled_pages
  from public.member_points_pages(p_user) t;
  if coalesce(settled_points, -1) <> points_after
     or coalesce(settled_pages, -1) <> pages_after then
    raise exception 'adjustment_failed' using errcode = 'P0001';
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_totals_adjusted', p_user, jsonb_build_object(
    'reason', reason,
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_target', p_pages_target,
    'points_target', p_points_target,
    'auto_points', p_auto_points,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'adjustment_points', points_after - points_before,
    'adjustment_pages', pages_after - pages_before,
    'days', entries
  ));

  return jsonb_build_object(
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'adjustment_points', points_after - points_before,
    'adjustment_pages', pages_after - pages_before,
    'days', entries
  );
end;
$fn$;
revoke all on function public.admin_adjust_user_totals(
  uuid, text, bigint, bigint, boolean
) from public, anon;
grant execute on function public.admin_adjust_user_totals(
  uuid, text, bigint, bigint, boolean
) to authenticated;

-- Flexible multi-day increase: p_days is a JSON array of
-- {day:'YYYY-MM-DD', pages:int, points:int}. Past/today only; no future.
create or replace function public.admin_adjust_member_days(
  p_user uuid,
  p_reason text,
  p_days jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  today date := (now() at time zone 'Asia/Damascus')::date;
  item jsonb;
  d date;
  pages_added bigint := 0;
  points_added bigint := 0;
  pages_before bigint;
  pages_after bigint;
  points_before bigint;
  points_after bigint;
  old_pointer integer;
  desired_pointer integer;
  day_count integer := 0;
  seen text[] := '{}'::text[];
  day_key text;
  v_pages bigint;
  v_points bigint;
  entries jsonb := '[]'::jsonb;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if reason is null or length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if p_days is null or jsonb_typeof(p_days) <> 'array'
     or jsonb_array_length(p_days) = 0 then
    raise exception 'days_required' using errcode = '22023';
  end if;
  if jsonb_array_length(p_days) > 120 then
    raise exception 'too_many_days' using errcode = '22023';
  end if;

  select coalesce(sum(d.pages), 0), coalesce(sum(d.points), 0)
    into pages_before, points_before
  from public.adjusted_global_points_days d where d.user_id = p_user;

  for item in select value from jsonb_array_elements(p_days) loop
    day_key := coalesce(item ->> 'day', '');
    begin
      d := day_key::date;
    exception when others then
      raise exception 'invalid_day' using errcode = '22023';
    end;
    if d > today then
      raise exception 'future_day_not_allowed' using errcode = '22023';
    end if;
    if d < date '2020-01-01' then
      raise exception 'invalid_day' using errcode = '22023';
    end if;
    if day_key = any(seen) then
      raise exception 'duplicate_day' using errcode = '22023';
    end if;
    seen := array_append(seen, day_key);
    v_pages := coalesce((item ->> 'pages')::bigint, 0);
    v_points := coalesce((item ->> 'points')::bigint, 0);
    if v_pages < 0 or v_points < 0 then
      raise exception 'invalid_target' using errcode = '22023';
    end if;
    if v_pages = 0 and v_points = 0 then
      continue;
    end if;
    insert into public.member_adjustments (
      user_id, day, points_delta, pages_delta, reason, created_by
    ) values (p_user, d, v_points, v_pages, reason, me);
    pages_added := pages_added + v_pages;
    points_added := points_added + v_points;
    day_count := day_count + 1;
    entries := entries || jsonb_build_array(jsonb_build_object(
      'day', d, 'pages', v_pages, 'points', v_points
    ));
  end loop;

  if pages_added = 0 and points_added = 0 then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;

  select coalesce(sum(d.pages), 0), coalesce(sum(d.points), 0)
    into pages_after, points_after
  from public.adjusted_global_points_days d where d.user_id = p_user;

  if pages_added > 0 then
    old_pointer := coalesce((
      select up.page_pointer from public.user_progress up
      where up.user_id = p_user
    ), 0);
    desired_pointer := case
      when pages_after <= 604 then pages_after::integer
      else least(greatest(old_pointer + pages_added, 0), 604)
    end;
    perform public.admin_apply_reading_pointer(
      p_user, desired_pointer, 'increase'
    );
  end if;

  perform public.refresh_global_total_for(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_totals_adjusted', p_user, jsonb_build_object(
    'reason', reason,
    'mode', 'increase_days',
    'days', entries,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'points_before', points_before,
    'points_after', points_after,
    'pages_added', pages_added,
    'points_added', points_added,
    'day_count', day_count
  ));

  return jsonb_build_object(
    'pages_before', pages_before,
    'pages_after', pages_after,
    'points_before', points_before,
    'points_after', points_after,
    'pages_added', pages_added,
    'points_added', points_added,
    'day_count', day_count,
    'days', entries
  );
end;
$fn$;
revoke all on function public.admin_adjust_member_days(
  uuid, text, jsonb
) from public, anon;
grant execute on function public.admin_adjust_member_days(
  uuid, text, jsonb
) to authenticated;

-- Full member reset: everything progress-related cleared, account/group/
-- settings/bookmarks/verification/admin roles preserved.
create or replace function public.admin_reset_user_all(
  p_user uuid,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  cutoff timestamptz := now();
  reset_day date := (now() at time zone 'Asia/Damascus')::date;
  before_points bigint;
  before_pages bigint;
  before_streak integer;
  before_khatmahs integer;
  cleared jsonb;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if reason is null or length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;

  select coalesce(sum(d.points), 0), coalesce(sum(d.pages), 0)
    into before_points, before_pages
  from public.adjusted_global_points_days d where d.user_id = p_user;
  select coalesce(max(m.personal_streak), 0) into before_streak
  from public.group_members m where m.user_id = p_user;
  select count(*)::int into before_khatmahs
  from public.khatmah_members k where k.user_id = p_user;

  delete from public.completions where user_id = p_user;
  delete from public.bids where user_id = p_user;
  delete from public.transfer_advances where user_id = p_user;
  delete from public.daily_assignments where user_id = p_user;
  delete from public.page_reads where user_id = p_user;
  delete from public.page_credits where user_id = p_user;
  delete from public.adhkar_item_completions where user_id = p_user;
  delete from public.weekly_bonuses where user_id = p_user;
  delete from public.khatmah_bonuses where user_id = p_user;
  delete from public.khatmah_members where user_id = p_user;
  delete from public.points_ledger where user_id = p_user;
  delete from public.leaderboard_days where user_id = p_user;
  delete from public.global_points_days where user_id = p_user;
  delete from public.member_adjustments where user_id = p_user;
  delete from public.freezes where user_id = p_user;
  delete from public.badge_awards where user_id = p_user;
  delete from public.badge_celebrations where user_id = p_user;
  delete from public.badge_leaders where user_id = p_user;
  delete from public.reading_positions where user_id = p_user;
  delete from public.global_totals where user_id = p_user;

  update public.streaks
    set personal_streak = 0,
        last_personal_completed_date = null,
        updated_at = now()
    where user_id = p_user;

  update public.group_members
    set personal_page_pointer = 0,
        personal_streak = 0
    where user_id = p_user;

  insert into public.user_progress (
    user_id, page_pointer, personal_streak, last_completed_day,
    cycle_id, freeze_available, freeze_earned_total, freeze_cycle_earned,
    streak_frozen, updated_at
  ) values (
    p_user, 0, 0, null, gen_random_uuid(), 0, 0, 0, false, now()
  )
  on conflict (user_id) do update
    set page_pointer = 0,
        personal_streak = 0,
        last_completed_day = null,
        cycle_id = gen_random_uuid(),
        freeze_available = 0,
        freeze_earned_total = 0,
        freeze_cycle_earned = 0,
        streak_frozen = false,
        updated_at = now();

  -- Markers so recompute/offline writers cannot resurrect old points/pages.
  delete from public.member_resets where user_id = p_user;
  insert into public.member_resets (
    user_id, group_id, kind, reset_at, reset_day, reset_by, reason
  ) values
    (p_user, null, 'points', cutoff, reset_day, me, reason),
    (p_user, null, 'pages', cutoff, reset_day, me, reason);

  perform public.refresh_global_total_for(p_user);
  update public.profiles
    set total_points_lifetime = 0
    where id = p_user;
  perform public.evaluate_leader_badge();

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_full_reset', p_user, jsonb_build_object(
    'reason', reason,
    'points_before', before_points,
    'pages_before', before_pages,
    'streak_before', before_streak,
    'khatmahs_before', before_khatmahs,
    'reset_day', reset_day,
    'preserved', jsonb_build_array(
      'account', 'group_membership', 'roles', 'settings', 'bookmarks',
      'verification_badges'
    )
  ));

  return jsonb_build_object(
    'ok', true,
    'points_before', before_points,
    'pages_before', before_pages,
    'points_after', 0,
    'pages_after', 0,
    'streak_after', 0,
    'khatmahs_after', 0,
    'reset_day', reset_day
  );
end;
$fn$;
revoke all on function public.admin_reset_user_all(uuid, text)
  from public, anon;
grant execute on function public.admin_reset_user_all(uuid, text)
  to authenticated;

-- Ranking: historical weekly/monthly must stay inside their season bounds;
-- only all_time accumulates through p_day.
create or replace function public.ranking_values(
  p_day date,
  p_classification text,
  p_period text
)
returns table (
  user_id uuid,
  value bigint,
  active_days integer,
  pages bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
  bounds record;
  today date := (now() at time zone 'Asia/Damascus')::date;
  d date := coalesce(p_day, today);
begin
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  select * into bounds from public.season_bounds(per, d);

  if p_classification = 'streak' then
    return query
    select gt.user_id, gt.streak::bigint, gt.active_days, gt.pages
    from public.global_totals gt
    join public.profiles p on p.id = gt.user_id
    where gt.streak > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
  elsif p_classification = 'pages' then
    return query
    with totals as (
      select g.user_id, sum(g.pages)::bigint as pages,
             count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
      from public.adjusted_global_points_days g
      where g.day <= d
        and (per = 'all_time'
          or g.day between bounds.start_day and bounds.end_day)
      group by g.user_id
    )
    select t.user_id, t.pages, t.active_days, t.pages
    from totals t
    join public.profiles p on p.id = t.user_id
    where t.pages > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      );
  elsif p_classification = 'points' then
    return query
    with totals as (
      select g.user_id, sum(g.points)::bigint as points,
             sum(g.pages)::bigint as pages,
             count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
      from public.adjusted_global_points_days g
      where g.day <= d
        and (per = 'all_time'
          or g.day between bounds.start_day and bounds.end_day)
      group by g.user_id
    )
    select t.user_id, t.points, t.active_days, t.pages
    from totals t
    join public.profiles p on p.id = t.user_id
    where t.points > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      );
  elsif p_classification = 'khatmahs' then
    return query
    with totals as (
      select g.user_id, sum(g.pages)::bigint as pages,
             count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
      from public.adjusted_global_points_days g
      where g.day <= d
        and (per = 'all_time'
          or g.day between bounds.start_day and bounds.end_day)
      group by g.user_id
    ),
    khat as (
      select km.user_id, count(*)::bigint as value
      from public.khatmah_members km
      join public.khatmahs k on k.id = km.khatmah_id
      where k.finished_day <= d
        and (per = 'all_time'
          or k.finished_day between bounds.start_day and bounds.end_day)
      group by km.user_id
    )
    select k.user_id, k.value, coalesce(t.active_days, 0), coalesce(t.pages, 0)
    from khat k
    left join totals t on t.user_id = k.user_id
    join public.profiles p on p.id = k.user_id
    where k.value > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = k.user_id
      );
  else
    return query
    with totals as (
      select g.user_id, sum(g.pages)::bigint as pages,
             count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
      from public.adjusted_global_points_days g
      where g.day <= d
        and (per = 'all_time'
          or g.day between bounds.start_day and bounds.end_day)
      group by g.user_id
    ),
    invites as (
      select r.inviter_id as user_id, count(*)::bigint as value
      from public.referrals r
      where r.status = 'confirmed'
        and r.inviter_id is not null
        and (r.confirmed_at at time zone 'Asia/Damascus')::date <= d
        and (per = 'all_time'
          or (r.confirmed_at at time zone 'Asia/Damascus')::date
             between bounds.start_day and bounds.end_day)
      group by r.inviter_id
    )
    select i.user_id, i.value, coalesce(t.active_days, 0), coalesce(t.pages, 0)
    from invites i
    left join totals t on t.user_id = i.user_id
    join public.profiles p on p.id = i.user_id
    where i.value > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = i.user_id
      );
  end if;
end;
$fn$;
revoke all on function public.ranking_values(date, text, text)
  from public, anon, authenticated;

-- Season closing uses the same adjusted source, bounds and dense ranking as
-- the displayed board.
create or replace function public.season_standings(
  p_start date,
  p_end date
)
returns table (
  user_id uuid,
  points bigint,
  active_days integer,
  pages bigint,
  place integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with totals as (
    select
      g.user_id,
      sum(g.points)::bigint as points,
      sum(g.pages)::bigint as pages,
      count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
    from public.adjusted_global_points_days g
    where g.day between p_start and p_end
    group by g.user_id
  ),
  ranked as (
    select
      t.user_id, t.points, t.active_days, t.pages,
      dense_rank() over (
        order by t.points desc, t.active_days desc, t.pages desc
      )::int as place
    from totals t
    where t.points > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      )
  )
  select r.user_id, r.points, r.active_days, r.pages, r.place
  from ranked r;
$fn$;
revoke all on function public.season_standings(date, date)
  from public, anon, authenticated;

create or replace function public.snapshot_ranking_places(p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  c text;
  per text;
begin
  foreach c in array array[
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ] loop
    foreach per in array array['weekly', 'monthly', 'all_time'] loop
      if c = 'streak' and per <> 'all_time' then
        continue;
      end if;
      delete from public.ranking_places rp
      where rp.day = p_day and rp.classification = c and rp.period = per;
      insert into public.ranking_places (
        day, classification, period, user_id, place
      )
      select p_day, c, per, x.user_id, x.place
      from (
        select
          v.user_id,
          dense_rank() over (
            order by v.value desc, v.active_days desc, v.pages desc
          )::int as place
        from public.ranking_values(p_day, c, per) v
        where v.value > 0
      ) x
      on conflict (day, classification, period, user_id) do nothing;
    end loop;
  end loop;
end;
$fn$;
revoke all on function public.snapshot_ranking_places(date)
  from public, anon, authenticated;

-- Rebuild snapshots from the ranking launch through today.
do $rebuild$
declare
  d date := date '2026-12-25';
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  delete from public.ranking_places
  where day between date '2026-12-25' and today;
  while d <= today loop
    perform public.snapshot_ranking_places(d);
    d := d + 1;
  end loop;
end;
$rebuild$;

-- App-admin group context without membership; ordinary non-members remain
-- forbidden and all capabilities are null-safe when mine is absent.
create or replace function public.member_profile_summary(
  p_group_id uuid default null,
  p_user_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target uuid := coalesce(p_user_id, me);
  mine public.group_members;
  theirs public.group_members;
  totals public.global_totals;
  profile public.profiles;
  in_group boolean := false;
  is_self boolean;
  may_see boolean;
  shared jsonb := '[]'::jsonb;
  history jsonb := '[]'::jsonb;
  joined_at timestamptz;
  streak_value integer := 0;
  group_streak_value integer;
  streak_frozen_value boolean := false;
  rank_value integer := 1;
  member_group jsonb := null;
  i_am_app_admin boolean := public.is_app_admin(me);
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  is_self := target = me;

  if p_group_id is not null then
    select * into mine
    from public.group_members m
    where m.group_id = p_group_id and m.user_id = me;
    if mine.user_id is null and not i_am_app_admin then
      raise exception 'forbidden' using errcode = '42501';
    end if;

    select * into theirs
    from public.group_members m
    where m.group_id = p_group_id and m.user_id = target;
    in_group := theirs.user_id is not null;
    group_streak_value := (
      select g.group_streak from public.groups g where g.id = p_group_id
    );
  end if;

  select * into profile from public.profiles p where p.id = target;
  if profile.id is null then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  select * into totals from public.global_totals t where t.user_id = target;

  joined_at := case
    when in_group then theirs.joined_at
    else profile.created_at
  end;
  streak_value := case
    when in_group then coalesce(theirs.personal_streak, 0)
    else coalesce(totals.streak, 0)
  end;
  select coalesce(up.streak_frozen, false) into streak_frozen_value
  from public.user_progress up where up.user_id = target;

  select count(*)::int + 1 into rank_value
  from public.global_totals o
  where not exists (
      select 1 from public.blocked_users b where b.user_id = o.user_id
    )
    and (
      o.points > coalesce(totals.points, 0)
      or (
        o.points = coalesce(totals.points, 0)
        and (
          o.active_days > coalesce(totals.active_days, 0)
          or (
            o.active_days = coalesce(totals.active_days, 0)
            and o.pages > coalesce(totals.pages, 0)
          )
        )
      )
    );

  if not is_self then
    select coalesce(jsonb_agg(row order by row ->> 'name'), '[]'::jsonb)
      into shared
    from (
      select jsonb_build_object(
               'id', g.id,
               'name', g.name,
               'cover', g.cover,
               'icon_name', g.icon_name,
               'picture_url', g.picture_url,
               'member_count', g.member_count
             ) as row
      from public.groups g
      join public.group_members a on a.group_id = g.id and a.user_id = me
      join public.group_members b on b.group_id = g.id and b.user_id = target
      order by g.created_at desc, g.id
      limit 5
    ) s;
  end if;

  may_see := is_self
             or i_am_app_admin
             or (p_group_id is not null
                 and in_group
                 and public.is_group_admin(p_group_id));
  if may_see then
    select coalesce(jsonb_agg(row), '[]'::jsonb)
      into history
    from (
      select jsonb_build_object(
               'id', p.id,
               'scope', p.scope,
               'group_id', p.group_id,
               'group_name', g.name,
               'type', p.type,
               'reason', p.reason,
               'params', p.params,
               'starts_at', p.starts_at,
               'ends_at', p.ends_at,
               'active', p.active,
               'expired', (p.ends_at is not null and p.ends_at <= now()),
               'lifted_at', p.lifted_at,
               'lift_reason', p.lift_reason,
               'created_at', p.created_at
             ) as row
      from public.penalties p
      left join public.groups g on g.id = p.group_id
      where p.target_id = target
        and (is_self or p_group_id is null or p.group_id = p_group_id)
      order by p.created_at desc
      limit 50
    ) h;
  end if;

  if i_am_app_admin then
    select jsonb_build_object(
             'id', g.id, 'name', g.name, 'cover', g.cover,
             'icon_name', g.icon_name, 'picture_url', g.picture_url,
             'member_count', g.member_count, 'role', m.role,
             'joined_at', m.joined_at)
      into member_group
    from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = target and not m.is_banned and g.status = 'active'
    order by m.joined_at asc, g.id
    limit 1;
  end if;

  return jsonb_build_object(
    'user_id', target,
    'display_name', profile.display_name,
    'avatar_url', profile.avatar_url,
    'is_self', is_self,
    'group_id', p_group_id,
    'in_group', in_group,
    'role', case when in_group then theirs.role else null end,
    'joined_at', joined_at,
    'personal_streak', streak_value,
    'streak_frozen', coalesce(streak_frozen_value, false),
    'group_streak', group_streak_value,
    'points_total', coalesce(totals.points, 0),
    'pages_total', coalesce(totals.pages, 0),
    'khatmahs_done', coalesce(totals.khatmahs, 0),
    'rank', rank_value,
    'week', public.member_week_strip(target, p_group_id),
    'badges', public.member_earned_badges(target),
    'capabilities', jsonb_build_object(
      'is_self', is_self,
      'can_nudge', (not is_self) and in_group
                   and mine.user_id is not null
                   and not coalesce(mine.is_banned, false)
                   and not coalesce(theirs.is_banned, false),
      'can_report', (not is_self) and in_group
                    and mine.user_id is not null
                    and not coalesce(mine.is_banned, false),
      'can_view_penalties', may_see
    ),
    'penalties', history,
    'shared_groups', shared,
    'member_group', member_group,
    'server_now', now()
  );
end;
$fn$;
revoke all on function public.member_profile_summary(uuid, uuid) from public, anon;
grant execute on function public.member_profile_summary(uuid, uuid) to authenticated;
