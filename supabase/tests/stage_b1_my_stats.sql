-- Stage B.1 — `my_stats(p_days)`, verified against the live project.
--
-- 12 checks, all true live: the span is the caller's clamped, oldest-first run
-- of Damascus days ending today; a day with no assignment reads 'none' with
-- zeroes; a frozen day reads froze = true and earns nothing; finishing the
-- wird turns today real (status, pages, points) without moving the other days;
-- another member's rows never appear; a signed-out caller reads nothing; and
-- the function is callable by `authenticated` and never by `anon`.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the caller
  ub uuid := gen_random_uuid();   -- another member, never in a's view
  g uuid := gen_random_uuid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  a_today uuid;
  n_seen int;
  n_big int;
  first_day date;
  last_day date;
  asc_ok boolean;
  untouched boolean;
  st text;
  pg int;
  pts int;
  fz boolean;
  ledger_pts int;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-mystats-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-mystats-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now());

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values (g, 'SB my stats', 'private', 'approval', '950101', 5, ua);

  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');

  -- a's own days: an unfinished today, a frozen day three days back, and
  -- nothing at all yesterday.
  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values (g, ua, d, 1, 5, 'pending'),
         (g, ua, d - 3, 1, 5, 'frozen');

  -- b has a real completed day (assignment + scored ledger row). None of it
  -- may ever show up in a's statistics.
  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status,
     completed_at)
  values (g, ub, d - 2, 6, 14, 'completed', now());
  insert into public.points_ledger
    (user_id, group_id, day, pages_read, pages_points, speed_points,
     bonus_points, total_points, source)
  values (ub, g, d - 2, 9, 90, 40, 20, 150, 'daily');

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  -- -------------------------------------------------------------------
  -- (a) the span: the default is the last 180 Damascus days, oldest first,
  --     contiguous, ending today.
  -- -------------------------------------------------------------------
  select count(*), min(day), max(day),
         array_agg(day) = array_agg(day order by day)
    into n_seen, first_day, last_day, asc_ok
  from public.my_stats();

  insert into t_check (name, ok, detail) values
    ('the default span is 180 days',
     n_seen = 180, 'rows=' || n_seen);

  insert into t_check (name, ok, detail) values
    ('the span ends today, is contiguous and oldest first',
     last_day = d and first_day = d - 179 and asc_ok
       and (last_day - first_day + 1) = n_seen,
     'first=' || first_day || ' last=' || last_day);

  -- The ask is clamped: 0 becomes a single today, 9999 becomes a year.
  select count(*) into n_seen from public.my_stats(0);
  select count(*) into n_big from public.my_stats(9999);
  insert into t_check (name, ok, detail) values
    ('the day count is clamped to 1..366',
     n_seen = 1 and n_big = 366,
     'zero->' || n_seen || ' huge->' || n_big);

  -- -------------------------------------------------------------------
  -- (b) a day with no assignment: none, zero, zero, no freeze.
  -- -------------------------------------------------------------------
  select s.status, s.pages_read, s.points, s.froze
    into st, pg, pts, fz
  from public.my_stats() s where s.day = d - 1;
  insert into t_check (name, ok, detail) values
    ('a day with no assignment reads none and zeroes',
     st = 'none' and pg = 0 and pts = 0 and fz = false,
     'status=' || st || ' pages=' || pg || ' points=' || pts);

  -- -------------------------------------------------------------------
  -- (d) a frozen day: protected, and it earns nothing.
  -- -------------------------------------------------------------------
  select s.status, s.pages_read, s.points, s.froze
    into st, pg, pts, fz
  from public.my_stats() s where s.day = d - 3;
  insert into t_check (name, ok, detail) values
    ('a frozen day reads frozen and froze, and earns nothing',
     st = 'frozen' and fz and pg = 0 and pts = 0,
     'status=' || st || ' froze=' || fz || ' points=' || pts);

  -- -------------------------------------------------------------------
  -- (c) finish today's wird: the row turns real, the other days do not move.
  -- -------------------------------------------------------------------
  select id into a_today
  from public.daily_assignments
  where group_id = g and user_id = ua and assignment_date = d;

  perform public.complete_wird(a_today, 'sb-mystats-key-0001', now());

  select s.status, s.pages_read, s.points, s.froze
    into st, pg, pts, fz
  from public.my_stats() s where s.day = d;
  insert into t_check (name, ok, detail) values
    ('finishing the wird turns today completed with the real pages',
     st = 'completed' and pg = 5 and fz = false,
     'status=' || st || ' pages=' || pg);

  select l.total_points into ledger_pts
  from public.points_ledger l
  where l.user_id = ua and l.group_id = g and l.day = d
    and l.source = 'daily';
  insert into t_check (name, ok, detail) values
    ('today''s points are the ledger''s real points',
     pts = ledger_pts and pts > 0,
     'my_stats=' || pts || ' ledger=' || coalesce(ledger_pts::text, '-'));

  -- The days around it are untouched: yesterday still none, the freeze still
  -- frozen.
  select bool_and(case
           when day = d - 1 then status = 'none' and not froze
           when day = d - 3 then status = 'frozen' and froze
           else true
         end)
    into untouched
  from public.my_stats();
  insert into t_check (name, ok, detail) values
    ('the other days are untouched by today''s finish',
     coalesce(untouched, false), 'days around today unchanged');

  -- -------------------------------------------------------------------
  -- (e) another member's rows are invisible to me; they see their own.
  -- -------------------------------------------------------------------
  select s.status, s.pages_read, s.points
    into st, pg, pts
  from public.my_stats() s where s.day = d - 2;
  insert into t_check (name, ok, detail) values
    ('another member''s day never appears in my view',
     st = 'none' and pg = 0 and pts = 0,
     'day=' || (d - 2)::text || ' status=' || st || ' pages=' || pg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  select s.status, s.pages_read, s.points
    into st, pg, pts
  from public.my_stats() s where s.day = d - 2;
  insert into t_check (name, ok, detail) values
    ('the other member reads their own day',
     st = 'completed' and pg = 9 and pts = 150,
     'status=' || st || ' pages=' || pg || ' points=' || pts);

  -- -------------------------------------------------------------------
  -- (f) a signed-out caller reads nothing at all.
  -- -------------------------------------------------------------------
  perform set_config('request.jwt.claims', '', true);
  select count(*) into n_seen from public.my_stats();
  insert into t_check (name, ok, detail) values
    ('a signed-out caller gets zero rows',
     n_seen = 0, 'rows=' || n_seen);

  insert into t_check (name, ok, detail) values
    ('an app user can call it, anon cannot',
     has_function_privilege(
       'authenticated', 'public.my_stats(integer)', 'execute')
     and not has_function_privilege(
       'anon', 'public.my_stats(integer)', 'execute'),
     'authenticated=yes anon=no');

  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail from t_check order by n;
