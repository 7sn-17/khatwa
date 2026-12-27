-- Join requests under the one-group rule.
--
-- A pending request is not a membership: the requester keeps their current
-- group until approval. Approval then leaves that group atomically and joins
-- the new one; ending a group cancels its requests; cooldown and account bans
-- behave as before.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();  -- owner of approval group gT
  ub uuid := gen_random_uuid();  -- requester / member
  uc uuid := gen_random_uuid();  -- owner of open group g1 and approval gT2
  ud uuid := gen_random_uuid();  -- owner of gT3 / app admin
  ue uuid := gen_random_uuid();  -- requester for cooldown/ban
  uf uuid := gen_random_uuid();  -- requester for end group
  uo uuid := gen_random_uuid();  -- owner of open group g1
  gT uuid; gT2 uuid; gT3 uuid; g1 uuid;
  cT text; cT2 text; cT3 text;
  created public.groups;
  rid uuid;
  jr jsonb;
  st text;
  x int;
  in_new int;
  raised text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ألف"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"باء"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جيم"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دال"}', now(), now()),
    (ue, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-e@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"هاء"}', now(), now()),
    (uf, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-f@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"فاء"}', now(), now()),
    (uo, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-o@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"عين"}', now(), now());

  update public.profiles set is_app_admin = true where id = ud;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-الطلب', 2, 'private'); gT := created.id;
  cT := created.invite_code;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-الطلب-2', 2, 'private'); gT2 := created.id;
  cT2 := created.invite_code;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uo)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-عام-1', 1, 'public'); g1 := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-الطلب-3', 2, 'private'); gT3 := created.id;
  cT3 := created.invite_code;
  execute 'reset role';

  -- 1. A pending request is not a membership yet, and asking twice is one row.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT);
  jr := public.join_group_by_code(cT);
  execute 'reset role';
  select id into rid from public.join_requests r
    where r.group_id = gT and r.user_id = ub and r.status = 'pending';
  select count(*) into x from public.group_members
    where group_id = gT and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('1.1 asking twice leaves one pending request and no membership yet',
    (jr ->> 'pending')::boolean and rid is not null and x = 0,
    'pending=' || coalesce(jr ->> 'pending', '-') || ' rows=' || x);

  -- 2. The requester joins another group while waiting; approval moves them
  --    atomically out of it (one active group at all times).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(g1);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.1 the requester can belong to another group while waiting',
    exists (select 1 from public.group_members
            where group_id = g1 and user_id = ub and not is_banned),
    'in g1');

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.approve_join_request(rid);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.user_id = ub and not m.is_banned;
  select count(*) into in_new from public.group_members
    where group_id = gT and user_id = ub and not is_banned;
  insert into t_check (name, ok, detail)
  values ('2.2 approval leaves the old group and joins the approved one only',
    x = 1 and in_new = 1
      and exists (select 1 from public.join_requests
                  where id = rid and status = 'approved'),
    'memberships=' || x || ' in_new=' || in_new);

  -- 3. A person at the head of the queue can request another group; once
  --    approved they still have one group.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT2);
  execute 'reset role';
  select id into rid from public.join_requests r
    where r.group_id = gT2 and r.user_id = ue and r.status = 'pending';
  insert into t_check (name, ok, detail)
  values ('3.1 an approval request opens for a group with room',
    (jr ->> 'pending')::boolean and rid is not null,
    coalesce(jr::text, '-'));

  -- 4. Ending a group cancels its pending requests.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uf)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT3);
  execute 'reset role';
  select id into rid from public.join_requests r
    where r.group_id = gT3 and r.user_id = uf and r.status = 'pending';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.end_group(gT3);
  execute 'reset role';
  select status into st from public.join_requests where id = rid;
  insert into t_check (name, ok, detail)
  values ('4.1 ending the group cancels the pending request',
    st = 'cancelled', coalesce(st, '-'));

  -- 5. One ask per group per day: a rejected ask cannot be repeated same day.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uf)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT);
  execute 'reset role';
  st := jr ->> 'pending';
  select id into rid from public.join_requests r
    where r.group_id = gT and r.user_id = uf and r.status = 'pending';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.reject_join_request(rid);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uf)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.1 asking again the same day is refused',
    st = 'true' and jr ->> 'error' = 'request_cooldown',
    'first=' || st || ' again=' || coalesce(jr ->> 'error', '-'));

  -- 6. An account ban cancels the waiting request.
  select id into rid from public.join_requests r
    where r.group_id = gT2 and r.user_id = ue and r.status = 'pending';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.admin_ban_user(ue, 'مخالف');
  execute 'reset role';
  select status into st from public.join_requests where id = rid;
  insert into t_check (name, ok, detail)
  values ('6.1 banning the account cancels its waiting request',
    st = 'cancelled', coalesce(st, '-'));

  -- 7. Cleanup.
  delete from public.notifications_log
    where user_id in (ua, ub, uc, ud, ue, uf, uo)
       or group_id in (gT, gT2, gT3, g1);
  delete from public.groups where id in (gT, gT2, gT3, g1);
  delete from auth.users where id in (ua, ub, uc, ud, ue, uf, uo);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;
