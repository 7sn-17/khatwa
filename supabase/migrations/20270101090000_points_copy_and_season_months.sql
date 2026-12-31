-- 2027-01-01 — Points-deduction notice copy and season-announcement months.
--
-- 1. One-shape deduction notice: partial points deductions from reports use
--    the member_adjustments trigger notice instead of also writing a legacy
--    penalty notice; the copy itself is rendered in send-notifications.
-- 2. Season announcements write the Gregorian month/year and both week dates
--    with standard Arabic month names (يناير…ديسمبر), never «الشهر المنتهي»
--    alone and never Levantine month names.

-- Standard Gregorian month names, shared by all announcement copy. Internal
-- helpers only.
create or replace function public.arabic_gregorian_month(p_month integer)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case p_month
    when 1 then 'يناير'
    when 2 then 'فبراير'
    when 3 then 'مارس'
    when 4 then 'أبريل'
    when 5 then 'مايو'
    when 6 then 'يونيو'
    when 7 then 'يوليو'
    when 8 then 'أغسطس'
    when 9 then 'سبتمبر'
    when 10 then 'أكتوبر'
    when 11 then 'نوفمبر'
    when 12 then 'ديسمبر'
    else null
  end;
$fn$;

create or replace function public.gregorian_month_year_text(p_day date)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select public.arabic_gregorian_month(extract(month from p_day)::int)
    || ' ' || extract(year from p_day)::int;
$fn$;

create or replace function public.gregorian_week_text(
  p_start date,
  p_end date
)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case
    when extract(year from p_start)::int = extract(year from p_end)::int
      and extract(month from p_start)::int = extract(month from p_end)::int
    then extract(day from p_start)::int || ' – '
      || extract(day from p_end)::int || ' '
      || public.arabic_gregorian_month(extract(month from p_end)::int)
      || ' ' || extract(year from p_end)::int
    when extract(year from p_start)::int = extract(year from p_end)::int
    then extract(day from p_start)::int || ' '
      || public.arabic_gregorian_month(extract(month from p_start)::int)
      || ' – ' || extract(day from p_end)::int || ' '
      || public.arabic_gregorian_month(extract(month from p_end)::int)
      || ' ' || extract(year from p_end)::int
    else extract(day from p_start)::int || ' '
      || public.arabic_gregorian_month(extract(month from p_start)::int)
      || ' ' || extract(year from p_start)::int || ' – '
      || extract(day from p_end)::int || ' '
      || public.arabic_gregorian_month(extract(month from p_end)::int)
      || ' ' || extract(year from p_end)::int
  end;
$fn$;

revoke all on function public.arabic_gregorian_month(integer)
  from public, anon, authenticated;
revoke all on function public.gregorian_month_year_text(date)
  from public, anon, authenticated;
revoke all on function public.gregorian_week_text(date, date)
  from public, anon, authenticated;

create or replace function public.enqueue_season_announcements(p_day date)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  c record;
  top_json jsonb;
  periods jsonb := '[]'::jsonb;
  title_text text;
  body_text text := '';
  line_text text;
  month_label text;
  month_title text;
  week_label text;
  week_title text;
  created integer := 0;
  has_month boolean := false;
  has_week boolean := false;
begin
  for c in
    select sc.kind, sc.season_key, sc.start_day, sc.end_day
    from public.season_closures sc
    where sc.end_day = p_day and sc.kind in ('week', 'month')
    order by case sc.kind when 'month' then 0 else 1 end
  loop
    select coalesce(
      jsonb_agg(
        jsonb_build_object(
          'user_id', s.user_id,
          'display_name', p.display_name,
          'avatar_url', p.avatar_url,
          'points', s.points,
          'place', s.place
        )
        order by s.place, s.points desc, s.active_days desc, s.pages desc,
                 s.user_id
      ),
      '[]'::jsonb
    )
    into top_json
    from public.season_standings(c.start_day, c.end_day) s
    join public.profiles p on p.id = s.user_id
    where s.place <= 3;

    if jsonb_array_length(top_json) = 0 then
      continue;
    end if;

    if c.kind = 'month' then
      has_month := true;
      month_label := public.gregorian_month_year_text(c.end_day);
      month_title := 'أوائل شهر ' || month_label;
      line_text := 'أبطال ' || month_label || ': ';
    else
      has_week := true;
      week_label := public.gregorian_week_text(c.start_day, c.end_day);
      week_title := 'أوائل الأسبوع ' || week_label;
      line_text := 'أبطال الأسبوع (' || week_label || '): ';
    end if;

    select line_text || string_agg(
      (r ->> 'display_name') || ' (' || (r ->> 'points') || ' نقطة)', '، '
      order by (r ->> 'place')::int, (r ->> 'points')::numeric desc
    )
    into line_text
    from (
      select value as r
      from jsonb_array_elements(top_json) with ordinality as t(value, ord)
      where ord <= 12
    ) x;

    body_text := case when body_text = '' then line_text
                      else body_text || E'\n' || line_text end;

    periods := periods || jsonb_build_array(
      jsonb_build_object(
        'kind', c.kind,
        'period', case when c.kind = 'month' then 'monthly' else 'weekly' end,
        'season_key', c.season_key,
        'start_day', c.start_day,
        'end_day', c.end_day,
        'top', top_json
      )
    );
  end loop;

  if jsonb_array_length(periods) = 0 then
    return 0;
  end if;

  title_text := case
    when has_month and has_week then month_title || ' والأسبوع'
    when has_month then month_title
    else week_title
  end;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, status, push_enabled,
    title, body, sent_at
  )
  select
    p.id, null, 'season_announcement',
    'season_announcement:' || p_day || ':' || p.id,
    p_day,
    jsonb_build_object('periods', periods),
    'sent', false,
    title_text,
    left(body_text, 900),
    now()
  from public.profiles p
  where not exists (
    select 1 from public.blocked_users b where b.user_id = p.id
  )
  on conflict (dedupe_key) do update
    set data = excluded.data,
        title = excluded.title,
        body = excluded.body,
        status = 'sent',
        push_enabled = false
    where public.notifications_log.type = 'season_announcement';

  get diagnostics created = row_count;
  return created;
end;
$fn$;

revoke all on function public.enqueue_season_announcements(date)
  from public, anon, authenticated;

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
  -- it is not theirs to switch off. A partial points deduction already queues
  -- the one itemized «تم خصم من نقاطك» notice from member_adjustments; writing
  -- the legacy penalty row too would duplicate the same deduction. A legacy
  -- full reset (no positive amount) keeps its penalty notice.
  if not (
    p_type = 'points_deduction'
    and amount is not null
    and amount > 0
  ) then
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
  end if;

  return row;
end;
$fn$;




revoke all on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid, text
) from public, anon;
grant execute on function public.admin_penalty_apply(
  text, uuid, uuid, text, text, jsonb, timestamptz, uuid, text
) to authenticated;
