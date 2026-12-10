-- Stage D — the two admin lists carry the server's «how long ago».
--
-- The Members tab's join requests and the Supervision tab's reports label when
-- an event happened. That label is the server's Damascus fact (`minutes_ago` /
-- `day_offset`), never the phone's clock — this suite pins that, and pins that
-- both lists stay admin-only.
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
  ua uuid := gen_random_uuid();   -- the group's admin
  ub uuid := gen_random_uuid();   -- a plain member
  uc uuid := gen_random_uuid();   -- an outsider (not in the group at all)
  ue uuid := gen_random_uuid();   -- a second outsider, for the older request
  ud uuid := gen_random_uuid();   -- the app admin, not a member here
  g uuid := gen_random_uuid();
  rid uuid;
  req uuid;
  st text;
  n int;
  fresh_ok boolean;
  old_ok boolean;
begin
  -- ---- fixtures ------------------------------------------------------------
  foreach rid in array array[ua, ub, uc, ud, ue] loop
    insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
      email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
      created_at, updated_at)
    values (rid, '00000000-0000-0000-0000-000000000000', 'authenticated',
      'authenticated', 'sb-list-' || rid || '@khatwa.test', 'x', now(), now(),
      jsonb_build_object('provider', 'google'),
      jsonb_build_object('full_name', 'عضو'), now(), now());
    insert into public.profiles (id, display_name) values (rid, 'عضو')
      on conflict (id) do update set display_name = excluded.display_name;
  end loop;
  update public.profiles set is_app_admin = true where id = ud;

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values (g, 'مجموعة الأوقات', 'private', 'approval', '991122', 5, ua);
  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');

  -- One request filed now and one two days ago; a different member each time,
  -- because only one request per member may be pending.
  insert into public.join_requests (group_id, user_id, status, requested_at)
  values (g, uc, 'pending', now()) returning id into req;
  insert into public.join_requests (group_id, user_id, status, requested_at)
  values (g, ue, 'pending', now() - interval '2 days');

  -- and one report filed now (a member reports another member)
  insert into public.reports (reporter_id, reported_id, group_id, reason)
  values (ub, ua, g, 'سبب') returning id into rid;

  -- ---- the join-request list ---------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select bool_and(x.minutes_ago between 0 and 2) and bool_and(x.day_offset = 0)
    into fresh_ok
  from public.group_join_requests(g) x
  where x.requested_at > now() - interval '1 hour';
  select bool_and(x.day_offset = 2) into old_ok
  from public.group_join_requests(g) x
  where x.requested_at < now() - interval '1 day';
  select count(*) into n from public.group_join_requests(g);
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a fresh join request reads as today', fresh_ok,
     'minutes 0–2, day_offset 0'),
    ('a request from two days ago reads as two days back', old_ok,
     'day_offset = 2'),
    ('the admin sees both requests', n = 2, 'rows=' || n);

  -- ---- admin-only, on both lists ------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.group_join_requests(g);
    st := 'ALLOWED';
  exception when others then st := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a plain member cannot read the join requests', st = 'not_admin',
     'raised=' || st);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.group_join_requests(g);
    st := 'ALLOWED';
  exception when others then st := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an outsider cannot read the join requests', st = 'not_admin',
     'raised=' || st);

  -- ---- the report list ---------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select x.minutes_ago between 0 and 2 and x.day_offset = 0 into fresh_ok
  from public.group_reports(g, 'open') x where x.id = rid;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a fresh report reads as today', fresh_ok, 'minutes 0–2, day_offset 0');

  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.group_reports(g, 'open');
    st := 'ALLOWED';
  exception when others then st := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a plain member cannot read the reports', st = 'not_admin',
     'raised=' || st);

  -- The app admin does not administer this group, so the reports stay closed
  -- to them too (a report never leaves its group).
  perform set_config('request.jwt.claims',
    json_build_object('sub', ud, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.group_reports(g, 'open');
    st := 'ALLOWED';
  exception when others then st := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an app admin outside the group cannot read the reports',
     st = 'not_admin', 'raised=' || st);

  -- ---- cleanup ------------------------------------------------------------
  delete from public.reports where group_id = g;
  delete from public.join_requests where group_id = g;
  delete from public.group_members where group_id = g;
  delete from public.groups where id = g;
  delete from public.profiles where id in (ua, ub, uc, ud, ue);
  delete from auth.users where id in (ua, ub, uc, ud, ue);
end;
$test$;

select n, name, ok, detail from t_check order by n;
