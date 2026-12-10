-- Stage B.2 — `my_totals()`, verified against the live project.
--
-- 5 checks, all true live: the points are the caller's own (including the
-- negative freeze purchase, so the number is the real balance a freeze is bought
-- from); the pages are what the daily rows recorded; someone else's rows are
-- never counted; a signed-out caller reads nothing; and `authenticated` may call
-- it.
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
  ua uuid := gen_random_uuid();
  ub uuid := gen_random_uuid();
  g uuid := gen_random_uuid();
  pts int; pages int; msg text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  values
    (ua,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
     'sb-tot-a@khatwa.test','x',now(),now(),
     jsonb_build_object('provider','google'),jsonb_build_object('full_name','أ'),
     now(),now()),
    (ub,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
     'sb-tot-b@khatwa.test','x',now(),now(),
     jsonb_build_object('provider','google'),jsonb_build_object('full_name','ب'),
     now(),now());
  insert into public.groups (id,name,type,join_policy,invite_code,pages_per_day,admin_id)
  values (g,'SB totals','private','approval','940001',5,ua);

  -- a's two daily rows (one with owed pages, one clean) and a freeze purchase,
  -- plus b's rows, which must never appear in a's totals.
  insert into public.points_ledger
    (user_id, group_id, day, pages_read, pages_points, speed_points,
     bonus_points, total_points, source)
  values
    (ua, g, current_date - 1, 5, 50, 40, 20, 110, 'daily'),
    (ua, g, current_date, 7, 70, 30, 0, 100, 'daily'),
    (ua, null, current_date, 0, 0, 0, 0, -70, 'freeze_purchase'),
    (ub, g, current_date, 9, 90, 40, 20, 150, 'daily');

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select t.points, t.pages_read into pts, pages from public.my_totals() t;
  insert into t_check (name, ok, detail) values
    ('my_totals sums my points, minus what a freeze spent',
     pts = 140, 'points=' || pts || ' (110+100-70)');
  insert into t_check (name, ok, detail) values
    ('my_totals sums the pages I read', pages = 12,
     'pages=' || pages || ' (5+7)');

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  select t.points, t.pages_read into pts, pages from public.my_totals() t;
  insert into t_check (name, ok, detail) values
    ('nobody else''s rows are counted', pts = 150 and pages = 9,
     'points=' || pts || ' pages=' || pages);

  perform set_config('request.jwt.claims', '', true);
  begin
    select t.points into pts from public.my_totals() t;
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a signed-out caller reads nothing', msg = 'allowed' and pts = 0,
     'points=' || coalesce(pts::text,'-') || ' raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  insert into t_check (name, ok, detail) values
    ('an app user can call it',
     has_function_privilege('authenticated', 'public.my_totals()', 'execute'),
     'granted');

  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail from t_check order by n;