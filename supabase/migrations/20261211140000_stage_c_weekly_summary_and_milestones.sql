-- Stage C — the weekly summary and the personal milestones.
--
-- Two kinds the queue never had, and neither of them is a push for its own sake.
--
-- The weekly summary is ONE row per member per week, never one per group: a
-- member in three groups reads one notice that lists each group's week and then
-- the total. It rides the new in-app path (\`push_enabled = false\`), so the text
-- can be as long as a week needs without touching a lock screen — and that is the
-- cost decision: a summary is read when the member next opens the app, so it
-- costs no push quota at all, unlike the per-group version it replaces.
--
-- The milestones are personal — 7, 30 and 100 days of a personal streak — and
-- are announced to the member alone. A group-wide "someone reached 30 days" push
-- is news about one person sent to ten, which is the kind of notification this
-- stage exists to stop. Each member hears each milestone once, ever.
--
-- Both are governed by the member's «السلسلة» switch (the mapping in
-- \`notification_pref_kind\` already owns them), and both ride the existing 00:00
-- Damascus job: no new schedule, no new job.

-- ---------------------------------------------------------------------------
-- 1. The two kinds join the queue's own list.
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
    'member_warning', 'group_announcement',
    'weekly_summary', 'achievement'
  ));

-- ---------------------------------------------------------------------------
-- 2. One summary for the member's whole week.
-- ---------------------------------------------------------------------------
-- Never one per group: a member in three groups gets ONE row, listing each
-- group's week and then the total, because three separate "your week" notices is
-- exactly the nagging the product avoids.
--
-- It is delivered in the inbox and never pushed (`push_enabled = false`), which
-- is what lets the text be a whole week long instead of a lock-screen sentence —
-- and is the cost decision: a summary is read when the member next opens the
-- app, so it costs no push quota at all.
--
-- The member's «السلسلة» switch governs it: `enqueue_notification` asks, so a
-- member who turned that off gets no row. A week with nothing read produces no
-- row either — a summary that says "0 صفحة" is a scold, not a summary.
create or replace function public.notify_weekly_summaries(p_week_end date)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer := 0;
  r record;
  week_start date := p_week_end - 6;
begin
  for r in
    with activity as (
      select
        l.user_id,
        l.group_id,
        g.name as group_name,
        sum(l.pages_read)::int as pages,
        count(*) filter (where l.pages_read > 0)::int as days
      from public.points_ledger l
      join public.groups g on g.id = l.group_id
      where l.source = 'daily'
        and l.day between week_start and p_week_end
      group by l.user_id, l.group_id, g.name
    ),
    -- The per-group totals and the week's totals are aggregated separately: a
    -- single join would multiply each group's pages by the number of ledger
    -- rows the member has, and the summary would flatter the week.
    per_group as (
      select
        a.user_id,
        jsonb_agg(
          jsonb_build_object('name', a.group_name, 'pages', a.pages,
                             'days', a.days)
          order by a.pages desc, a.group_name
        ) as groups
      from activity a
      group by a.user_id
    ),
    per_user as (
      select a.user_id, sum(a.pages)::int as total_pages
      from activity a
      group by a.user_id
    ),
    per_day as (
      select l.user_id, count(distinct l.day)::int as total_days
      from public.points_ledger l
      where l.source = 'daily'
        and l.day between week_start and p_week_end
      group by l.user_id
    )
    select p.user_id, gr.groups, p.total_pages, d.total_days
    from per_user p
    join per_group gr on gr.user_id = p.user_id
    join per_day d on d.user_id = p.user_id
    where p.total_pages > 0
  loop
    created := created + public.enqueue_notification(
      r.user_id,
      null,
      'weekly_summary',
      'weekly_summary:' || week_start || ':' || r.user_id,
      jsonb_build_object(
        'week_start', week_start,
        'week_end', p_week_end,
        'total_pages', r.total_pages,
        'total_days', r.total_days,
        'groups', r.groups
      ),
      p_week_end
    );
  end loop;

  -- The summary rides the in-app path only.
  update public.notifications_log
    set push_enabled = false
    where type = 'weekly_summary'
      and status = 'pending'
      and (data ->> 'week_end')::date = p_week_end;

  return created;
end;
$fn$;

comment on function public.notify_weekly_summaries(date) is
  $c$
Queues ONE weekly summary per member whose week covered p_week_end (the seven
days ending it): a line per group with that week's pages and days, then the
total. Delivered in the inbox and never pushed. Governed by the member's
«السلسلة» switch; a week with nothing read queues nothing. Called by the 00:00
Damascus job on the first day of the week.
  $c$;

-- ---------------------------------------------------------------------------
-- 3. Personal milestones: 7, 30 and 100 days.
-- ---------------------------------------------------------------------------
-- Personal streaks only, and deliberately not announced to the group: a group
-- milestone push would be news about one member sent to ten. The member hears it
-- once per milestone ever — the dedupe key is the member and the number, so
-- reaching seven days in three groups is still one notification.
--
-- The read is "the highest milestone this member has reached, if they have never
-- been told it" — not "the streak equals it today", so a late offline sync that
-- moves a streak from five to nine still congratulates seven rather than skipping
-- it. A jump past several milestones (a backlog of late completions, say) is
-- congratulated once, at the highest one reached, so nobody is told "7 أيام" and
-- "30 يومًا" in the same breath — and nobody at thirty days is ever told about
-- seven the next night.
create or replace function public.notify_streak_milestones(p_day date)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer := 0;
  r record;
begin
  for r in
    select distinct on (s.user_id)
      s.user_id, s.group_id, g.name as group_name, top.milestone
    from public.streaks s
    join public.groups g on g.id = s.group_id
    cross join lateral (
      select m.milestone
      from (values (7), (30), (100)) as m(milestone)
      where s.personal_streak >= m.milestone
      order by m.milestone desc
      limit 1
    ) as top
    where g.status = 'active'
      and not exists (
        select 1 from public.notifications_log n
        where n.dedupe_key =
          'achievement:' || top.milestone || ':' || s.user_id
      )
    order by s.user_id, s.group_id
  loop
    created := created + public.enqueue_notification(
      r.user_id,
      r.group_id,
      'achievement',
      'achievement:' || r.milestone || ':' || r.user_id,
      jsonb_build_object('milestone', r.milestone, 'group', r.group_name),
      p_day
    );
  end loop;

  return created;
end;
$fn$;

comment on function public.notify_streak_milestones(date) is
  $c$
Queues a personal-streak milestone (7, 30 or 100 days) for each member who has
reached it and has never been told. Personal only — never sent to the group — and
once per member per milestone. Governed by the member's «السلسلة» switch. Called
by the 00:00 Damascus job after the streaks are recomputed.
  $c$;


-- ---------------------------------------------------------------------------
-- 4. The 00:00 job queues them.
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
    perform public.refresh_daily_stats(d);
    perform public.record_daily_usage(d);
    perform public.check_usage_thresholds(d);
    processed := processed + 1;
    d := d + 1;
  end loop;

  for g in select id from public.groups where status = 'active' loop
    perform public.recompute_streaks(g);
  end loop;

  -- Personal milestones, read off the streaks the loop above just settled. One
  -- notification per member per milestone, ever (the dedupe key is the member
  -- and the number), so a member in three groups still hears it once.
  perform public.notify_streak_milestones(yday);

  -- One summary for the member's whole week, on the first day of the next one.
  -- In-app only (push_enabled = false), so the text can be a week long and it
  -- costs no push quota at all.
  if extract(dow from today) = 0 then
    perform public.notify_weekly_summaries(yday);
  end if;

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
