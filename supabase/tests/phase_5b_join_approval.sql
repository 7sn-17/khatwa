-- Phase 5b verification — joining by moderator approval.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_5b_join_approval.sql
--
-- It proves the owner's rule: a public group is joined straight from the list,
-- a private group needs the code *and* the moderator's approval, the moderator
-- can switch between open / approval / instant-code, a request is not
-- duplicated by asking twice, and approving adds the member with today's wird
-- exactly as a direct join would.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();  -- the moderator
  ub uuid := gen_random_uuid();  -- requests, then gets approved
  uc uuid := gen_random_uuid();  -- gets rejected, later joins instantly
  ud uuid := gen_random_uuid();  -- cancels, later joins from the list
  today date := (now() at time zone 'Asia/Damascus')::date;
  g uuid;
  code text;
  jr jsonb;
  req public.join_requests;
  created public.groups;
  rid uuid;
  x int;
  y int;
  z int;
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
     'authenticated', 'p5b-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5b-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5b-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5b-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دعاء"}', now(), now());

  -- ===== 1. A private group asks first (§6.2) ===========================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-الموافقة', 2, 'private');
  execute 'reset role';
  g := created.id;
  code := created.invite_code;
  insert into t_check (name, ok, detail)
  values ('1.1 a new private group requires approval',
          created.join_policy = 'approval' and created.type = 'private',
          created.type || '/' || created.join_policy);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(code);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = g and m.user_id = ub;
  select count(*) into y from public.join_requests r
    where r.group_id = g and r.user_id = ub and r.status = 'pending';
  insert into t_check (name, ok, detail)
  values ('1.2 the code opens a request, it does not add a member',
          (jr ->> 'ok')::boolean and (jr ->> 'pending')::boolean
            and x = 0 and y = 1,
          'ok=' || (jr ->> 'ok') || ' pending=' || (jr ->> 'pending')
            || ' members=' || x || ' requests=' || y);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(code);
  execute 'reset role';
  select count(*) into x from public.join_requests r
    where r.group_id = g and r.user_id = ub and r.status = 'pending';
  select count(*) into y from public.notifications_log n
    where n.group_id = g and n.type = 'join_requested' and n.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('1.3 asking twice leaves one request and one notice',
          x = 1 and y = 1, 'requests=' || x || ' notices=' || y);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select count(*) into x from public.my_join_requests();
  begin
    perform public.group_join_requests(g);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.4 the requester sees the wait, and the queue stays private',
          x = 1 and raised = 'not_admin',
          'mine=' || x || ' other=' || coalesce(raised, 'allowed'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select t.id, t.display_name into rid, st
  from public.group_join_requests(g) t;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.5 the moderator sees who is asking', st = 'بشار', coalesce(st, '-'));

  -- ===== 2. Approving is a normal join (§6.4) ===========================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.approve_join_request(rid);
  execute 'reset role';
  select status into st from public.join_requests where id = rid;
  select count(*) into x from public.group_members m
    where m.group_id = g and m.user_id = ub;
  select start_page, end_page into y, z from public.daily_assignments a
    where a.group_id = g and a.user_id = ub and a.assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('2.1 approval adds the member with today''s wird',
          st = 'approved' and x = 1 and y = 1 and z = 2,
          'status=' || coalesce(st, '-') || ' members=' || x
            || ' pages=' || coalesce(y::text, '-') || '-' || coalesce(z::text, '-'));

  select count(*) into x from public.notifications_log n
    where n.group_id = g and n.type = 'join_approved' and n.user_id = ub;
  select count(*) into y from public.notifications_log n
    where n.group_id = g and n.type = 'member_joined' and n.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('2.2 both sides are told', x = 1 and y = 1,
          'approved=' || x || ' joined=' || y);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.approve_join_request(rid);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.3 a decided request cannot be approved again',
          raised = 'request_not_pending', coalesce(raised, 'allowed'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select count(*) into x from public.my_join_requests();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.4 the approved request leaves the waiting list', x = 0,
          'waiting=' || x);

  -- ===== 3. Refusing, and withdrawing ===================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(code);
  execute 'reset role';
  select id into rid from public.join_requests r
    where r.group_id = g and r.user_id = uc and r.status = 'pending';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  req := public.reject_join_request(rid);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = g and m.user_id = uc;
  select count(*) into y from public.notifications_log n
    where n.group_id = g and n.type = 'join_rejected' and n.user_id = uc;
  insert into t_check (name, ok, detail)
  values ('3.1 a refusal adds nobody and tells the requester',
          req.status = 'rejected' and x = 0 and y = 1,
          req.status || ' members=' || x || ' notices=' || y);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(code);
  execute 'reset role';
  select id into rid from public.join_requests r
    where r.group_id = g and r.user_id = ud and r.status = 'pending';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  req := public.cancel_join_request(rid);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = g and m.user_id = ud;
  insert into t_check (name, ok, detail)
  values ('3.2 a requester can withdraw', req.status = 'cancelled' and x = 0,
          req.status || ' members=' || x);

  -- ===== 4. The moderator's switch (§6.3) ===============================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.set_join_policy(g, 'open');
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.1 switching to open makes it public',
          created.join_policy = 'open' and created.type = 'public',
          created.type || '/' || created.join_policy);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(g);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = g and m.user_id = ud;
  insert into t_check (name, ok, detail)
  values ('4.2 an open group is joined without a code or a wait', x = 1,
          'members=' || x);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.set_join_policy(g, 'code');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(code);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = g and m.user_id = uc;
  insert into t_check (name, ok, detail)
  values ('4.3 the instant-code mode still exists when an admin wants it',
          (jr ->> 'pending')::boolean = false and x = 1,
          'pending=' || (jr ->> 'pending') || ' members=' || x);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  begin
    created := public.set_join_policy(g, 'nonsense');
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.4 an unknown mode is refused', raised = 'invalid_policy',
          coalesce(raised, 'allowed'));

  -- ===== 5. Defaults for new groups =====================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-خاص-ثان', 1, 'private');
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.1 a new private group defaults to approval',
          created.join_policy = 'approval', created.join_policy);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-عام-ثان', 1, 'public');
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.2 a new public group is open', created.join_policy = 'open',
          created.join_policy);

  -- ===== Cleanup ========================================================
  delete from public.groups where admin_id = ua;
  delete from auth.users where id in (ua, ub, uc, ud);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;