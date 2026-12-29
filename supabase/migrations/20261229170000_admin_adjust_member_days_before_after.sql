-- Record true before/after totals for the multi-day increase RPC.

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
