-- 2026-12-31 — Group-size notification rules, season announcements, seven-day
-- retention, and removal of daily winner / weekly summary notifications.

-- ---------------------------------------------------------------------------
-- 1. Outbox kinds and preference mapping
-- ---------------------------------------------------------------------------
-- Remove the two retired kinds' rows and allow the new in-app announcement kind.
delete from public.notifications_log
where type in ('winner', 'weekly_summary');

alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type = any (array[
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
    'member_limit_request_rejected', 'member_warning', 'group_announcement',
    'app_warning', 'achievement', 'app_announcement',
    'app_broadcast_push', 'group_deleted', 'referral_joined',
    'admin_new_suggestion', 'suggestion_like', 'suggestion_admin_reply',
    'penalty', 'streak_broken', 'group_broken', 'verification_badge',
    'admin_transferred', 'group_migrated', 'freeze_earned', 'freeze_used',
    'season_announcement'
  ]));

create or replace function public.notification_pref_kind(p_type text)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case
    when p_type = 'nudge' then 'encouragement'
    when p_type = 'friend_bid' then 'bidding'
    when p_type = 'friend_finished' then 'friend_finished'
    when p_type in ('khatmah_approaching', 'khatmah_finished') then 'khatmah'
    when p_type in (
      'group_frozen', 'group_broken', 'freeze_available', 'achievement',
      'streak_broken', 'freeze_earned', 'freeze_used'
    ) then 'streak'
    when p_type in (
      'referral_joined', 'member_joined', 'member_left', 'member_kicked',
      'member_banned', 'join_requested', 'join_approved', 'join_rejected',
      'member_limit_approved', 'member_limit_request_rejected',
      'member_warning', 'group_announcement', 'app_warning',
      'app_announcement', 'app_broadcast_push', 'group_deleted',
      'report_received', 'season_announcement'
    ) then null
    else null
  end;
$fn$;

revoke all on function public.notification_pref_kind(text)
  from public, anon, authenticated;
grant execute on function public.notification_pref_kind(text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Push rules: by current group size and finish/first-bid ordinal
-- ---------------------------------------------------------------------------
create or replace function public.push_tier(p_members integer)
returns integer
language sql
immutable
as $fn$
  select case
    when coalesce(p_members, 0) <= 10 then 1
    when p_members <= 15 then 2
    else 3
  end;
$fn$;

revoke all on function public.push_tier(integer)
  from public, anon, authenticated;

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
begin
  select coalesce(g.member_count, 0) into members
  from public.groups g where g.id = p_group;

  if p_type not in ('friend_finished', 'friend_bid') then
    return true;
  end if;

  -- The owner's rule (2026-12-31):
  --   * 10 or fewer members: every finisher/bidder is pushed;
  --   * 11–15 members: the first five finishers/bidders;
  --   * 16 or more members: only the first one.
  if members <= 10 then
    return true;
  end if;
  if members <= 15 then
    return p_ordinal between 1 and 5;
  end if;
  return p_ordinal = 1;
end;
$fn$;

revoke all on function public.push_allowed(uuid, text, integer)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Finishing the wird: order by real completion time, push by group size
-- ---------------------------------------------------------------------------
create or replace function public.enqueue_friend_finished(p_assignment uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  finisher text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  ordinal integer;
  push boolean;
  created integer;
begin
  select * into a from public.daily_assignments where id = p_assignment;
  if a.id is null or a.assignment_date > today
     or a.assignment_date < today - 7 then
    return 0;
  end if;

  select p.display_name into finisher
  from public.profiles p where p.id = a.user_id;

  -- The finisher's place in the day's real finishing order: completion time
  -- (including the offline client's real moment), with a deterministic tie
  -- breaker. Undo removes the completion, so a re-finish takes its new place.
  select count(*) + 1 into ordinal
  from public.daily_assignments a2
  where a2.group_id = a.group_id
    and a2.assignment_date = a.assignment_date
    and a2.status = 'completed'
    and a2.user_id <> a.user_id
    and (
      coalesce(a2.completed_at, 'infinity'::timestamptz)
        < coalesce(a.completed_at, now())
      or (
        coalesce(a2.completed_at, now()) = coalesce(a.completed_at, now())
        and a2.user_id < a.user_id
      )
    );

  push := public.push_allowed(a.group_id, 'friend_finished', ordinal);

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id, a.group_id, 'friend_finished',
    'friend:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object(
      'name', coalesce(finisher, ''),
      'finisher_id', a.user_id,
      'ordinal', ordinal,
      'start_page', a.start_page,
      'end_page', a.end_page
    ),
    push
  from public.group_members m
  where m.group_id = a.group_id
    and not m.is_banned
    and m.user_id <> a.user_id
    and public.notification_allowed(m.user_id, 'friend_finished')
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

revoke all on function public.enqueue_friend_finished(uuid)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Mazayada notices: same rule, ranked by each person's first bid of the day
-- ---------------------------------------------------------------------------
create or replace function public.enqueue_friend_bid(
  p_assignment uuid,
  p_pages integer,
  p_addition boolean default false,
  p_event_key text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  bidder text;
  ordinal integer := 1;
  mine_at timestamptz;
  mine_seq bigint;
  push boolean;
begin
  select * into a
  from public.daily_assignments
  where id = p_assignment;
  if a.id is null then
    return;
  end if;

  select p.display_name into bidder
  from public.profiles p where p.id = a.user_id;

  -- Rank the bidder by the moment of their first session/bid that day, not
  -- by every increase: an increase keeps the same person's place. The
  -- sequence is the deterministic tie-breaker when two bids share a moment
  -- (same transaction/offline replay).
  select coalesce(b.started_at, b.created_at), b.seq
    into mine_at, mine_seq
  from public.bids b
  where b.group_id = a.group_id
    and b.day = a.assignment_date
    and b.user_id = a.user_id
    and b.status in ('active', 'completed', 'cancelled')
  order by coalesce(b.started_at, b.created_at), b.seq
  limit 1;

  if mine_at is not null then
    select count(*) + 1 into ordinal
    from (
      select distinct on (b.user_id)
        b.user_id,
        coalesce(b.started_at, b.created_at) as first_at,
        b.seq as first_seq
      from public.bids b
      where b.group_id = a.group_id
        and b.day = a.assignment_date
        and b.status in ('active', 'completed', 'cancelled')
        and b.user_id <> a.user_id
      order by b.user_id, coalesce(b.started_at, b.created_at), b.seq
    ) others
    where others.first_at < mine_at
       or (others.first_at = mine_at and others.first_seq < mine_seq);
  end if;

  push := public.push_allowed(a.group_id, 'friend_bid', ordinal);

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id, a.group_id, 'friend_bid',
    'friend_bid:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':' || m.user_id
      || case
           when p_event_key is not null
             then ':e:' || p_event_key
           else ''
         end,
    a.assignment_date,
    jsonb_build_object(
      'name', bidder,
      'bidder_id', a.user_id,
      'ordinal', ordinal,
      'extra_pages', p_pages,
      'is_addition', p_addition
    ),
    push
  from public.group_members m
  where m.group_id = a.group_id
    and m.user_id <> a.user_id
    and not m.is_banned
    and public.notification_allowed(m.user_id, 'friend_bid')
  on conflict (dedupe_key) do nothing;
end;
$fn$;

revoke all on function public.enqueue_friend_bid(uuid, integer, boolean, text)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Undo removes only unsent finish notices; sent ones stay deduped
-- ---------------------------------------------------------------------------
create or replace function public.on_completion_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  up public.user_progress;
  live_max integer := 0;
  base_pointer integer := 0;
  current_pointer integer := 0;
begin
  select * into a from public.daily_assignments where id = old.assignment_id;
  if a.id is null then
    return old;
  end if;

  update public.daily_assignments
    set status = 'pending', completed_at = null
    where id = a.id and status = 'completed';

  update public.bids
    set status = 'active', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is null;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is not null;

  -- An undone finish must not still be pushed/queued as "finished". Sent rows
  -- stay for the existing dedupe rule so re-finishing never pushes twice.
  delete from public.notifications_log n
  where n.type = 'friend_finished'
    and n.status in ('pending', 'skipped')
    and n.group_id = a.group_id
    and n.day = a.assignment_date
    and n.dedupe_key like
      'friend:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':%';

  up := public.ensure_user_progress(a.user_id);

  delete from public.page_credits pc
  using public.page_reads pr
  where pc.user_id = a.user_id
    and pc.cycle_id = up.cycle_id
    and pr.user_id = pc.user_id
    and pr.cycle_id = pc.cycle_id
    and pr.page = pc.page
    and pr.day = a.assignment_date
    and not pr.is_live;

  select coalesce(max(pr.page), 0) into live_max
  from public.page_reads pr
  where pr.user_id = a.user_id
    and pr.cycle_id = up.cycle_id
    and pr.is_live;

  select coalesce(m.personal_page_pointer, up.page_pointer, 0)
    into current_pointer
  from public.group_members m
  where m.group_id = a.group_id and m.user_id = a.user_id;
  current_pointer := coalesce(
    current_pointer,
    (select page_pointer from public.user_progress where user_id = a.user_id),
    0
  );
  base_pointer := greatest(
    coalesce(a.start_pointer, a.start_page - 1, 0),
    live_max
  );
  if current_pointer < base_pointer then
    base_pointer := current_pointer;
  end if;
  update public.group_members
    set personal_page_pointer = base_pointer
    where group_id = a.group_id and user_id = a.user_id;
  update public.user_progress
    set page_pointer = base_pointer, updated_at = now()
    where user_id = a.user_id;

  perform public.recompute_streaks(a.group_id);
  perform public.recompute_day_points(a.group_id, a.assignment_date);
  return old;
end;
$fn$;

revoke all on function public.on_completion_deleted()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Encouragement: unlimited for <=10 members, first five for >10
-- ---------------------------------------------------------------------------
create or replace function public.nudge_member(p_group uuid, p_user uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  sent integer;
  received integer;
  members integer;
  my_name text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_user = me then
    raise exception 'cannot_nudge_self' using errcode = 'P0001';
  end if;

  if not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = me and not is_banned
  ) or not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = p_user and not is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  if public.is_muted(p_group, me) then
    raise exception 'you_are_muted' using errcode = 'P0001';
  end if;

  if not public.notification_allowed(p_user, 'nudge') then
    raise exception 'recipient_muted' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.daily_assignments a
    where a.group_id = p_group and a.user_id = p_user
      and a.assignment_date = today
      and a.status in ('completed', 'frozen')
  ) then
    raise exception 'already_finished' using errcode = 'P0001';
  end if;

  select count(*) into sent
  from public.notifications_log n
  where n.type = 'nudge'
    and n.group_id = p_group
    and n.user_id = p_user
    and n.day = today
    and n.data ->> 'from_user' = me::text;
  if sent >= 1 then
    raise exception 'already_nudged_today' using errcode = 'P0001';
  end if;

  select coalesce(g.member_count, 0) into members
  from public.groups g where g.id = p_group;

  -- <=10 members: every member who encourages is delivered. Above 10: the
  -- first five encouragers (one per sender/day) are delivered; later ones are
  -- refused with the existing clear limit code.
  if members > 10 then
    select count(distinct n.data ->> 'from_user') into received
    from public.notifications_log n
    where n.type = 'nudge'
      and n.group_id = p_group
      and n.user_id = p_user
      and n.day = today;
    if received >= 5 then
      raise exception 'recipient_daily_limit' using errcode = 'P0001';
    end if;
  end if;

  select display_name into my_name from public.profiles where id = me;

  perform public.enqueue_notification(
    p_user, p_group, 'nudge',
    'nudge:' || p_group || ':' || me || ':' || p_user || ':' || today,
    jsonb_build_object('name', my_name, 'from_user', me),
    today
  );

  return 0;
end;
$fn$;

revoke all on function public.nudge_member(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.nudge_member(uuid, uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Daily finalize: no daily-winner notification
-- ---------------------------------------------------------------------------
create or replace function public.finalize_group_day(
  p_group uuid,
  p_day date,
  p_advance_pointer boolean default true
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  existed boolean;
  created_day date;
  group_name text;
  old_group_streak integer := 0;
  participants integer;
  completed_count integer;
  missed_count integer;
  succeeded boolean := false;
  broke boolean := false;
begin
  select
    (g.created_at at time zone 'Asia/Damascus')::date,
    g.name,
    coalesce(g.group_streak, 0)
  into created_day, group_name, old_group_streak
  from public.groups g where g.id = p_group;
  if created_day is null or created_day > p_day then
    return;
  end if;

  select exists (
    select 1 from public.group_day_results r
    where r.group_id = p_group and r.day = p_day
  ) into existed;

  perform public.settle_pending_absences(p_group, p_day);

  update public.bids
    set status = 'failed', updated_at = now()
    where group_id = p_group and day = p_day and status = 'active';

  select
    count(*),
    count(*) filter (where a.status = 'completed'),
    count(*) filter (where a.status = 'missed')
  into participants, completed_count, missed_count
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.group_id = p_group
    and a.assignment_date = p_day
    and not m.is_banned;

  if participants > 0 then
    if completed_count * 100 >= participants * 70 then
      succeeded := true;
    else
      broke := true;
    end if;
  end if;

  insert into public.group_day_results (
    group_id, day, member_count, missed_count, succeeded, froze, broken,
    finalized_at
  )
  values (
    p_group, p_day, participants, missed_count, succeeded, false, broke,
    now()
  )
  on conflict (group_id, day) do update
    set member_count = excluded.member_count,
        missed_count = excluded.missed_count,
        succeeded = excluded.succeeded,
        froze = excluded.froze,
        broken = excluded.broken,
        finalized_at = now();

  if not existed and p_advance_pointer and participants > 0 then
    update public.groups g
      set current_group_page = least(
        greatest(
          g.current_group_page,
          coalesce(
            (
              select max(a.due_end_page)
              from public.daily_assignments a
              where a.group_id = g.id and a.assignment_date = p_day
            ),
            g.current_group_page
          )
        ),
        604
      )
      where g.id = p_group and g.status = 'active';
  end if;

  perform public.recompute_day_points(p_group, p_day);

  delete from public.notifications_log
  where group_id = p_group
    and day = p_day
    and type in ('group_frozen', 'group_broken')
    and status = 'pending';

  if broke and old_group_streak > 0 then
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'group_broken',
      'group_broken:' || p_group || ':' || p_day || ':' || m.user_id,
      p_day,
      jsonb_build_object('group', group_name, 'days', old_group_streak)
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
      and public.notification_allowed(m.user_id, 'group_broken')
    on conflict (dedupe_key) do nothing;
  end if;

  perform public.settle_khatmah(p_group, p_day);
end;
$fn$;

revoke all on function public.finalize_group_day(uuid, date, boolean)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 8. Weekly summary notification removed (no-op for old callers)
-- ---------------------------------------------------------------------------
create or replace function public.notify_weekly_summaries(p_week_end date)
returns integer
language sql
security definer
set search_path = ''
as $fn$
  select 0::int;
$fn$;

revoke all on function public.notify_weekly_summaries(date)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 9. Season top-three announcement (weekly/monthly, combined on same day)
-- ---------------------------------------------------------------------------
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
      line_text := 'أوائل الشهر: ';
    else
      has_week := true;
      line_text := 'أوائل الأسبوع: ';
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
    when has_month and has_week then 'أوائل الشهر والأسبوع'
    when has_month then 'أوائل الشهر'
    else 'أوائل الأسبوع'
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

-- Close a season and publish the in-app top-three announcement for that day.
create or replace function public.close_season(
  p_kind text,
  p_day date
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  period text := case p_kind when 'week' then 'weekly' else 'monthly' end;
  bounds record;
  r record;
  inserted integer;
begin
  if p_kind = 'week' then
    if extract(dow from p_day)::int <> 5 then
      raise exception 'not_week_end' using errcode = '22023';
    end if;
  elsif p_kind = 'month' then
    if p_day <> (
      date_trunc('month', p_day) + interval '1 month - 1 day'
    )::date then
      raise exception 'not_month_end' using errcode = '22023';
    end if;
  else
    raise exception 'invalid_kind' using errcode = '22023';
  end if;

  select * into bounds from public.season_bounds(period, p_day);
  if exists (
    select 1 from public.season_closures sc
    where sc.kind = p_kind and sc.season_key = bounds.season_key
  ) then
    perform public.enqueue_season_announcements(p_day);
    return;
  end if;

  if p_kind = 'week' then
    for r in
      select x.user_id
      from (
        select a.user_id
        from public.daily_assignments a
        join public.group_members m
          on m.group_id = a.group_id and m.user_id = a.user_id
         and not m.is_banned
        where a.assignment_date between bounds.start_day and bounds.end_day
          and a.status = 'completed'
        group by a.user_id
        having count(distinct a.assignment_date) = 7
      ) x
    loop
      insert into public.weekly_bonuses (user_id, week_start, points)
      values (r.user_id, bounds.start_day, 15)
      on conflict (user_id, week_start) do nothing;
      get diagnostics inserted = row_count;
      if inserted > 0 then
        perform public.recompute_user_day(r.user_id, p_day);
        perform public.award_badge(
          r.user_id, 'perfect_week',
          public.badge_reason('perfect_week'),
          'season:perfect_week:' || bounds.season_key || ':' || r.user_id,
          1
        );
      end if;
    end loop;
  end if;

  for r in
    select * from public.season_standings(bounds.start_day, bounds.end_day)
    where place <= 10
  loop
    if r.place = 1 then
      perform public.award_badge(
        r.user_id,
        case when p_kind = 'week' then 'champion_week' else 'champion_month' end,
        public.badge_reason(case when p_kind = 'week'
          then 'champion_week' else 'champion_month' end),
        'season:' || p_kind || ':champion:' || bounds.season_key
          || ':' || r.user_id,
        1
      );
    end if;
    if r.place <= 3 then
      perform public.award_badge(
        r.user_id, 'top_three', public.badge_reason('top_three'),
        'season:' || p_kind || ':top_three:' || bounds.season_key
          || ':' || r.user_id,
        1
      );
    end if;
    perform public.award_badge(
      r.user_id, 'top_ten', public.badge_reason('top_ten'),
      'season:' || p_kind || ':top_ten:' || bounds.season_key
        || ':' || r.user_id,
      1
    );
  end loop;

  insert into public.season_closures (kind, season_key, start_day, end_day)
  values (p_kind, bounds.season_key, bounds.start_day, bounds.end_day)
  on conflict (kind, season_key) do nothing;

  perform public.enqueue_season_announcements(p_day);
end;
$fn$;

revoke all on function public.close_season(text, date)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 10. Inbox/popup reads and seven-day retention
-- ---------------------------------------------------------------------------
drop function if exists public.my_popup_notifications();
create function public.my_popup_notifications()
returns table (id bigint, type text, title text, body text, data jsonb)
language sql
stable
security definer
set search_path = ''
as $fn$
  select n.id, n.type, n.title, n.body, n.data
  from public.notifications_log n
  where n.user_id = (select auth.uid())
    and n.status = 'sent'
    and n.read_at is null
    and n.title is not null
    and n.type in (
      'member_limit_approved', 'member_limit_request_rejected',
      'app_announcement', 'season_announcement'
    )
  order by coalesce(n.sent_at, n.created_at) asc, n.id asc
  limit 5;
$fn$;

revoke all on function public.my_popup_notifications() from public, anon;
grant execute on function public.my_popup_notifications() to authenticated;

create or replace function public.my_notifications(p_limit integer default 30)
returns table (
  id bigint, type text, title text, body text, group_id uuid,
  sent_at timestamptz, minutes_ago integer, day_offset integer,
  clock text, read_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with mine as (
    select n.id, n.type, n.title, n.body, n.group_id, n.read_at,
           coalesce(n.sent_at, n.created_at) as at
    from public.notifications_log n
    where n.user_id = auth.uid() and n.status = 'sent'
      and n.title is not null
      and n.type not in ('winner', 'weekly_summary')
  ), now_local as (select (now() at time zone 'Asia/Damascus') as t)
  select m.id, m.type, m.title, m.body, m.group_id, m.at,
    greatest(0, (extract(epoch from (n.t - (m.at at time zone 'Asia/Damascus'))) / 60)::int),
    (n.t::date - (m.at at time zone 'Asia/Damascus')::date),
    to_char(m.at at time zone 'Asia/Damascus', 'HH24:MI'),
    m.read_at
  from mine m cross join now_local n
  order by m.at desc, m.id desc
  limit least(greatest(coalesce(p_limit, 30), 1), 100);
$fn$;

revoke all on function public.my_notifications(integer) from public, anon;
grant execute on function public.my_notifications(integer) to authenticated;

create or replace function public.my_unread_notifications()
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select count(*)::int from public.notifications_log n
  where n.user_id = auth.uid() and n.status = 'sent' and n.title is not null
    and n.read_at is null
    and n.type not in ('winner', 'weekly_summary');
$fn$;

revoke all on function public.my_unread_notifications() from public, anon;
grant execute on function public.my_unread_notifications() to authenticated;

create or replace function public.notification_retention_days()
returns integer
language sql
immutable
as $fn$ select 7 $fn$;

create or replace function public.prune_notifications(
  p_now timestamptz default null,
  p_limit integer default 5000
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (coalesce(p_now, now()) at time zone 'Asia/Damascus')::date;
  pruned integer;
begin
  update public.notifications_log n
    set status = 'skipped',
        error = case
          when n.day < today then 'stale_day'
          else 'already_completed'
        end
    where n.status = 'pending'
      and (
        (n.day < today and n.type not in ('friend_finished', 'friend_bid'))
        or (
          n.type in ('wird', 'afternoon', 'warning')
          and n.group_id is not null
          and exists (
            select 1
            from public.daily_assignments a
            where a.group_id = n.group_id
              and a.user_id = n.user_id
              and a.assignment_date = n.day
              and a.status = 'completed'
          )
        )
      );
  get diagnostics pruned = row_count;

  -- Seven days of history, bounded batch oldest first.
  with doomed as (
    select n.id
    from public.notifications_log n
    where n.day < today - public.notification_retention_days()
    order by n.day, n.id
    limit greatest(coalesce(p_limit, 5000), 1)
  )
  delete from public.notifications_log n
  using doomed d
  where n.id = d.id;

  return pruned;
end;
$fn$;

revoke all on function public.prune_notifications(timestamptz, integer)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 11. Midnight job stops generating the removed weekly summary
-- ---------------------------------------------------------------------------
create or replace function public.run_midnight_job()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  yday date := today - 1;
  last date;
  d date;
  g uuid;
  u uuid;
  processed integer := 0;
begin
  select last_day into last from public.job_state where job = 'midnight';
  d := coalesce(last + 1, yday);

  while d <= yday loop
    for g in
      select id from public.groups
      where status = 'active'
        and (created_at at time zone 'Asia/Damascus')::date <= d
    loop
      perform public.finalize_group_day(g, d);
    end loop;
    perform public.close_seasons_for_day(d);
    perform public.snapshot_ranking_places(d);
    perform public.refresh_daily_stats(d);
    perform public.record_daily_usage(d);
    perform public.check_usage_thresholds(d);
    processed := processed + 1;
    d := d + 1;
  end loop;

  for g in select id from public.groups where status = 'active' loop
    perform public.recompute_streaks(g);
  end loop;

  for u in
    select distinct m.user_id from public.group_members m
    where not m.is_banned
  loop
    perform public.sync_global_totals_counters(u);
    perform public.evaluate_user_badges(u);
  end loop;
  perform public.evaluate_leader_badge();

  perform public.notify_streak_milestones(yday);
  perform public.notify_streak_breaks(yday);

  insert into public.job_state (job, last_day, updated_at)
  values ('midnight', greatest(coalesce(last, yday), yday), now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  if exists (
    select 1 from public.notifications_log where status = 'pending'
  ) then
    perform public.poke_notifier();
  end if;

  return processed;
end;
$fn$;

revoke all on function public.run_midnight_job()
  from public, anon, authenticated;
