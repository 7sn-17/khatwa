-- Stage B.1 — the group day view's finish time (`group_day_view.finished_at`).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/stage_b1_group_day_view.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true.
--
-- What this pins:
--   * a member who has not finished today reads a NULL `finished_at`;
--   * after `complete_wird`, the same member reads a real 'HH24:MI' string,
--     resolved by the server from the assignment's `completed_at` in the
--     Damascus zone (the device clock is never the authority);
--   * the role column still reports 'admin' for the group's admin.
-- It removes everything it made.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the admin
  ub uuid := gen_random_uuid();   -- a plain member
  g uuid := gen_random_uuid();
  ab uuid;                        -- b's assignment
  d date := (now() at time zone 'Asia/Damascus')::date;
  seen int;
  role_seen text;
  fin text;
  stamp text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-dayview-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-dayview-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now());

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values
    (g, 'SB day view', 'private', 'approval',
     lpad((random() * 899999 + 100000)::int::text, 6, '0'), 5, ua);

  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values (g, ua, d, 1, 5, 'pending'), (g, ub, d, 6, 10, 'pending');

  -- ---------------------------------------------------------------------
  -- Before anyone finishes, the finish time is NULL — not an empty string
  -- and not a guess.
  -- ---------------------------------------------------------------------
  select v.finished_at into fin
  from public.group_day_view(g) v where v.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('an unfinished member has no finish time', fin is null,
          'finished_at=' || coalesce(fin, 'null'));

  select v.role into role_seen
  from public.group_day_view(g) v where v.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('the admin is still reported as admin',
          coalesce(role_seen = 'admin', false),
          'role=' || coalesce(role_seen, 'null'));

  select count(*) into seen from public.group_day_view(g) v;
  insert into t_check (name, ok, detail)
  values ('the view lists every member', seen = 2, 'rows=' || seen);

  -- ---------------------------------------------------------------------
  -- b finishes the wird: the same member's finish time turns real.
  -- ---------------------------------------------------------------------
  select id into ab
  from public.daily_assignments
  where group_id = g and user_id = ub and assignment_date = d;

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  perform public.complete_wird(ab, 'sb-dayview-key-0001', now());

  select v.finished_at into fin
  from public.group_day_view(g) v where v.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('a finished member reads a finish time', fin is not null,
          'finished_at=' || coalesce(fin, 'null'));

  insert into t_check (name, ok, detail)
  values ('the finish time is a HH24:MI string',
          coalesce(fin ~ '^[0-2][0-9]:[0-5][0-9]$', false),
          'finished_at=' || coalesce(fin, '-'));

  -- It is the server's reading of the assignment's own `completed_at`, in the
  -- Damascus zone — the single authority, not the phone's clock.
  select to_char(a.completed_at at time zone 'Asia/Damascus', 'HH24:MI')
    into stamp
  from public.daily_assignments a where a.id = ab;
  insert into t_check (name, ok, detail)
  values ('the finish time matches the server completed_at',
          coalesce(fin = stamp, false),
          'view=' || coalesce(fin, '-') || ' server=' || coalesce(stamp, '-'));

  -- The admin, who did not finish, is still NULL.
  select v.finished_at into fin
  from public.group_day_view(g) v where v.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('another unfinished member stays NULL', fin is null,
          'admin finished_at=' || coalesce(fin, 'null'));

  -- ---------------------------------------------------------------------
  -- Clean up everything this test made.
  -- ---------------------------------------------------------------------
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail from t_check order by n;
