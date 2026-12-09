-- Phase 5b verification — the request-limit scenarios.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_5b_join_request_limits.sql
--
-- The owner's question: what happens when someone is waiting on several groups
-- and gets accepted into one, two, or past the limit? Every answer is here:
--
--   * a request that can no longer succeed is refused up front;
--   * a request that was opened before the person reached the limit still fails
--     cleanly at approval — nobody is added, nothing is half-written, and the
--     request stays pending;
--   * the moderator sees the requester's room before deciding;
--   * leaving a group makes the waiting request approvable again;
--   * re-asking the same group the same day is refused;
--   * ending a group or banning an account cancels its pending requests.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();  -- moderator of gT, gT2, gT3
  ub uuid := gen_random_uuid();  -- reaches five groups while waiting
  uc uuid := gen_random_uuid();  -- admin of g1..g3, and the app admin
  ud uuid := gen_random_uuid();  -- admin of g4, g5
  ue uuid := gen_random_uuid();  -- four groups: one pending at most
  uf uuid := gen_random_uuid();  -- cooldown and end_group
  gT uuid;
  gT2 uuid;
  gT3 uuid;
  g1 uuid;
  g2 uuid;
  g3 uuid;
  g4 uuid;
  g5 uuid;
  cT text;
  cT2 text;
  cT3 text;
  created public.groups;
  rid uuid;
  jr jsonb;
  x int;
  y int;
  b boolean;
  raised text;
  st text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دعاء"}', now(), now()),
    (ue, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-e@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"هاني"}', now(), now()),
    (uf, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5l-f@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"فادي"}', now(), now());

  update public.profiles set is_app_admin = true where id = uc;

  -- ===== fixtures: three approval groups + five open ones ===============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-الطلب', 2, 'private'); gT := created.id;
  cT := created.invite_code;
  created := public.create_group('مج-الطلب-2', 2, 'private'); gT2 := created.id;
  cT2 := created.invite_code;
  created := public.create_group('مج-الطلب-3', 2, 'private'); gT3 := created.id;
  cT3 := created.invite_code;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-عام-1', 1, 'public'); g1 := created.id;
  created := public.create_group('مج-عام-2', 1, 'public'); g2 := created.id;
  created := public.create_group('مج-عام-3', 1, 'public'); g3 := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-عام-4', 1, 'public'); g4 := created.id;
  created := public.create_group('مج-عام-5', 1, 'public'); g5 := created.id;
  execute 'reset role';

  insert into t_check (name, ok, detail)
  values ('fixtures: 3 approval groups and 5 open groups',
          gT is not null and gT2 is not null and gT3 is not null
            and g1 is not null and g2 is not null and g3 is not null
            and g4 is not null and g5 is not null, 'ok');

  -- ===== 1. A request opened before the person hit the limit =============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT);
  execute 'reset role';
  select id into rid from public.join_requests r
    where r.group_id = gT and r.user_id = ub and r.status = 'pending';
  insert into t_check (name, ok, detail)
  values ('1.1 a request is accepted while there is room',
          (jr ->> 'pending')::boolean and rid is not null,
          'pending=' || (jr ->> 'pending'));

  -- ub joins five other groups while the request waits.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(g1);
  perform public.join_public_group(g2);
  perform public.join_public_group(g3);
  perform public.join_public_group(g4);
  perform public.join_public_group(g5);
  execute 'reset role';
  select count(*) into x from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = ub and m.role = 'member' and g.status = 'active'
      and not m.is_banned;
  insert into t_check (name, ok, detail)
  values ('1.2 the requester is now in five groups', x = 5, 'member_of=' || x);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  begin
    created := public.approve_join_request(rid);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = gT and m.user_id = ub;
  select status into st from public.join_requests where id = rid;
  insert into t_check (name, ok, detail)
  values ('1.3 approving past the limit adds nobody and keeps the request',
          raised = 'too_many_groups' and x = 0 and st = 'pending',
          'error=' || coalesce(raised, '-') || ' members=' || x
            || ' request=' || coalesce(st, '-'));

  -- ===== 2. The moderator sees the room before deciding =================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select t.member_of, t.at_group_limit, t.display_name into x, b, st
  from public.group_join_requests(gT) t;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.1 the queue shows five groups and the limit flag',
          x = 5 and b and st = 'بشار',
          'member_of=' || x || ' at_limit=' || b || ' name=' || coalesce(st, '-'));

  -- ===== 3. A person at the limit cannot open another request ===========
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT2);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 a sixth group is refused at request time',
          jr ->> 'error' = 'too_many_groups', coalesce(jr ->> 'error', '-'));

  -- ===== 4. Open requests are capped by the room left ===================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(g1);
  perform public.join_public_group(g2);
  perform public.join_public_group(g3);
  perform public.join_public_group(g4);
  jr := public.join_group_by_code(cT);
  execute 'reset role';
  st := jr ->> 'pending';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT2);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.1 with four groups only one request is allowed',
          st = 'true' and jr ->> 'error' = 'too_many_requests',
          'first_pending=' || st || ' second=' || coalesce(jr ->> 'error', '-'));

  -- ===== 5. Leaving a group makes the waiting request approvable ========
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.leave_group(g1);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.approve_join_request(rid);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = gT and m.user_id = ub;
  select status into st from public.join_requests where id = rid;
  insert into t_check (name, ok, detail)
  values ('5.1 after leaving one group the same request is approved',
          x = 1 and st = 'approved', 'members=' || x || ' request=' || st);

  -- ===== 6. Ending a group cancels its waiting requests =================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uf)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(cT3);
  execute 'reset role';
  select id into rid from public.join_requests r
    where r.group_id = gT3 and r.user_id = uf and r.status = 'pending';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.end_group(gT3);
  execute 'reset role';
  select status into st from public.join_requests where id = rid;
  insert into t_check (name, ok, detail)
  values ('6.1 ending the group cancels the pending request',
          st = 'cancelled', coalesce(st, '-'));

  -- ===== 7. One ask per group per day ===================================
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
  values ('7.1 asking again the same day is refused',
          st = 'true' and jr ->> 'error' = 'request_cooldown',
          'first=' || st || ' again=' || coalesce(jr ->> 'error', '-'));

  -- ===== 8. An account ban cancels the waiting request ==================
  select id into rid from public.join_requests r
    where r.group_id = gT and r.user_id = ue and r.status = 'pending';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.admin_ban_user(ue, 'مخالف');
  execute 'reset role';
  select status into st from public.join_requests where id = rid;
  insert into t_check (name, ok, detail)
  values ('8.1 banning the account cancels its waiting request',
          st = 'cancelled', coalesce(st, '-'));

  -- ===== Cleanup ========================================================
  delete from public.groups where admin_id in (ua, uc, ud);
  delete from auth.users where id in (ua, ub, uc, ud, ue, uf);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;