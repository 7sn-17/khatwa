-- Stage C — the weekly summary and the personal milestones.
--
-- Two properties matter and both are asserted with exact numbers, because both
-- are easy to get subtly wrong: the summary is ONE row per member per week (never
-- one per group), and its totals are the member's real week — not a number that
-- grew because the per-group rows were joined to each other.
--
-- The milestones are personal, once per member per milestone, and silenced by the
-- member's «السلسلة» switch like everything else in the streak family.
--
-- Expect: `ok = true` on every row.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();
  ub uuid := gen_random_uuid();
  uc uuid := gen_random_uuid();
  ud uuid := gen_random_uuid();
  ue uuid := gen_random_uuid();
  g1 uuid;
  g2 uuid;
  we date := (now() at time zone 'Asia/Damascus')::date - 1;
  rows_n integer;
  groups_n integer;
  pages integer;
  days integer;
  pushed boolean;
  title text;
  created integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select u, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sc-week-' || left(u::text, 8) || '@khatwa.test',
         'x', now(), now(), '{"provider":"google"}',
         jsonb_build_object('full_name', 'عضو ' || left(u::text, 4)), now(), now()
  from unnest(array[ua, ub, uc, ud, ue]) as t(u);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select gr.id into g1 from public.create_group('مجموعة الأسبوع', 2) gr;
  select gr.id into g2 from public.create_group('مجموعة الصباح', 2) gr;
  insert into public.group_members (group_id, user_id, role)
  values (g1, ub, 'member'), (g1, uc, 'member'), (g1, ud, 'member'),
         (g1, ue, 'member'), (g2, ub, 'member');

  -- ---- the week's ledger ------------------------------------------------
  insert into public.points_ledger (
    user_id, group_id, day, pages_read, pages_points, speed_points,
    bonus_points, total_points, source
  )
  values
    (ua, g1, we, 5, 50, 0, 0, 50, 'daily'),
    (ua, g2, we - 1, 3, 30, 0, 0, 30, 'daily'),
    (ub, g1, we - 2, 4, 40, 0, 0, 40, 'daily'),
    (uc, g1, we - 3, 2, 20, 0, 0, 20, 'daily'),
    (ud, g1, we - 4, 6, 60, 0, 0, 60, 'daily'),
    -- Outside the window: must not count anywhere.
    (ua, g1, we - 7, 100, 1000, 0, 0, 1000, 'daily');

  -- ---- streaks ----------------------------------------------------------
  -- The membership triggers already created a row per member; the streak is
  -- what this suite sets.
  insert into public.streaks (user_id, group_id, personal_streak)
  values
    (ua, g1, 7),
    (ub, g1, 30), (ub, g2, 30),
    (uc, g1, 6),
    (ud, g1, 7)
  on conflict (user_id, group_id) do update
    set personal_streak = excluded.personal_streak;
  insert into public.group_members (group_id, user_id, personal_streak)
  select s.group_id, s.user_id, s.personal_streak from public.streaks s
  where s.group_id in (g1, g2)
  on conflict (group_id, user_id) do update
    set personal_streak = excluded.personal_streak;

  -- ud does not want streak notifications at all.
  insert into public.notification_prefs (user_id, kind, enabled)
  values (ud, 'streak', false);

  -- ============ the weekly summary =======================================
  created := public.notify_weekly_summaries(we);
  insert into t_check (name, ok, detail)
  values ('one summary per member, never one per group', created = 3,
          'queued=' || created || ' (ua, ub, uc — not ud, who is muted, and '
          || 'not ue, who read nothing)');

  select count(*) into rows_n from public.notifications_log
   where type = 'weekly_summary';
  select count(*) into groups_n from public.notifications_log n
   where n.type = 'weekly_summary' and n.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('the member who read in two groups still has exactly one row',
          rows_n = 3 and groups_n = 1,
          'rows=' || rows_n || ' for ua=' || groups_n);

  select jsonb_array_length(n.data -> 'groups') into groups_n
  from public.notifications_log n
  where n.type = 'weekly_summary' and n.user_id = ua;
  select (n.data ->> 'total_pages')::int, (n.data ->> 'total_days')::int
    into pages, days
  from public.notifications_log n
  where n.type = 'weekly_summary' and n.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('the two groups are listed and the week''s totals are exact',
          groups_n = 2 and pages = 8 and days = 2,
          'groups=' || groups_n || ' pages=' || pages || ' days=' || days);

  select (n.data -> 'groups' -> 0 ->> 'name') into title
  from public.notifications_log n
  where n.type = 'weekly_summary' and n.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('the biggest group is listed first',
          title = 'مجموعة الأسبوع', 'first=' || coalesce(title, '-'));

  select count(*) into rows_n from public.notifications_log
   where type = 'weekly_summary' and user_id = ue;
  insert into t_check (name, ok, detail)
  values ('a member who read nothing gets no summary', rows_n = 0,
          'rows=' || rows_n);

  select count(*) into rows_n from public.notifications_log
   where type = 'weekly_summary' and user_id = ud;
  insert into t_check (name, ok, detail)
  values ('a member who turned «السلسلة» off gets no summary', rows_n = 0,
          'rows=' || rows_n);

  select bool_and(not n.push_enabled and n.status = 'pending') into pushed
  from public.notifications_log n where n.type = 'weekly_summary';
  insert into t_check (name, ok, detail)
  values ('every summary is in-app only (no push)', pushed,
          'all in-app and waiting=' || pushed);

  created := public.notify_weekly_summaries(we);
  select count(*) into rows_n from public.notifications_log
   where type = 'weekly_summary';
  insert into t_check (name, ok, detail)
  values ('a second run of the same week queues nothing new',
          created = 0 and rows_n = 3, 'queued=' || created || ' rows=' || rows_n);

  -- ============ the milestones ===========================================
  created := public.notify_streak_milestones(we);
  insert into t_check (name, ok, detail)
  values ('7 days and 30 days are announced, 6 is not, the muted member is not',
          created = 2, 'queued=' || created);

  select (n.data ->> 'milestone')::int into pages
  from public.notifications_log n
  where n.type = 'achievement' and n.user_id = ua;
  select count(*) into rows_n from public.notifications_log
   where type = 'achievement' and user_id = ub;
  select (n.data ->> 'milestone')::int into days
  from public.notifications_log n
  where n.type = 'achievement' and n.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('a member at 30 days in two groups hears the 30 once, not the 7 too',
          pages = 7 and rows_n = 1 and days = 30,
          'ua=' || pages || ' ub rows=' || rows_n || ' ub milestone=' || days);

  select count(*) into rows_n from public.notifications_log
   where type = 'achievement' and user_id in (uc, ud);
  insert into t_check (name, ok, detail)
  values ('a 6-day streak and a muted member are both silent', rows_n = 0,
          'rows=' || rows_n);

  select bool_and(n.push_enabled) into pushed
  from public.notifications_log n where n.type = 'achievement';
  select count(*) into rows_n from public.notifications_log
   where type = 'achievement' and group_id = g1;
  insert into t_check (name, ok, detail)
  values ('a milestone is pushed, and carries the group it happened in',
          pushed and rows_n = 2, 'pushed=' || pushed || ' g1 rows=' || rows_n);

  created := public.notify_streak_milestones(we);
  select count(*) into rows_n from public.notifications_log
   where type = 'achievement';
  insert into t_check (name, ok, detail)
  values ('a milestone is announced once, ever',
          created = 0 and rows_n = 2, 'queued=' || created || ' rows=' || rows_n);

  select count(*) into rows_n
  from (values ('weekly_summary'), ('achievement')) as k(kind)
  where public.notification_pref_kind(k.kind) = 'streak';
  insert into t_check (name, ok, detail)
  values ('both kinds belong to the «السلسلة» switch', rows_n = 2,
          'mapped=' || rows_n || '/2');

  -- ============ the job really calls them ================================
  select count(*) into rows_n
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'run_midnight_job'
    and p.prosrc like '%notify_streak_milestones%'
    and p.prosrc like '%notify_weekly_summaries%';
  insert into t_check (name, ok, detail)
  values ('the 00:00 job queues both (no new schedule)', rows_n = 1,
          'calls=' || rows_n);

  -- ============ cleanup ==================================================
  delete from public.notifications_log
   where user_id in (ua, ub, uc, ud, ue);
  delete from public.points_ledger where user_id in (ua, ub, uc, ud, ue);
  delete from public.streaks where user_id in (ua, ub, uc, ud, ue);
  delete from public.notification_prefs where user_id in (ua, ub, uc, ud, ue);
  delete from public.group_members where group_id in (g1, g2);
  delete from public.groups where id in (g1, g2);
  delete from auth.users where id in (ua, ub, uc, ud, ue);
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (select 1 from public.profiles
                      where id in (ua, ub, uc, ud, ue)),
          'users gone');
end;
$test$;

select n, name, ok, detail from t_check order by n;
