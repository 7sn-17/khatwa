-- Phase 5 verification — public groups, reporting, banning, advanced admin,
-- and the invite-code attempt limit (PRD §6.2–§6.5, §13, §15.5, §16.7, §16.12,
-- §16.13).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_5_public_groups_reports_bans.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It creates throwaway users, drives the real RPCs, and
-- removes everything it made.
--
-- It proves: a public group is discoverable and joinable without a code while a
-- private one is not; conversion keeps members; a report reaches its group admin
-- with the reason; a group ban survives a code
-- change and blocks the public list while a kick does not; the app-admin account
-- ban stops creating and joining; ten wrong codes pause entry; and every
-- membership change is announced.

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
  uadm uuid := gen_random_uuid();
  gA uuid;
  gB uuid;
  code2 text;
  rid uuid;
  jr jsonb;
  b boolean;
  x integer;
  y integer;
  z integer;
  raised text;
  st text;
  created public.groups;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دعاء"}', now(), now()),
    (ue, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5-e@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"هاني"}', now(), now()),
    (uadm, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p5-adm@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"حسن"}', now(), now());

  update public.profiles set is_app_admin = true where id = uadm;

  -- ===== 1. Public groups: create, discover, join (§6.2, §6.3) ==========
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-عام', 2, 'public');
  gA := created.id;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.1 a public group is created with its type', created.type = 'public',
          created.type);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select count(*) into x from public.public_groups_list(30, 0) l
    where l.id = gA;
  select l.member_count, l.is_member, l.admin_name into y, b, st
    from public.public_groups_list(30, 0) l where l.id = gA;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.2 a public group shows in the list with its admin and size',
          x = 1 and y = 1 and not b and st = 'أحمد',
          'rows=' || x || ' members=' || y || ' mine=' || b || ' admin=' || st);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(gA);
  execute 'reset role';
  select count(*) into x from public.notifications_log
    where group_id = gA and type = 'member_joined' and user_id = ua;
  select count(*) into y from public.group_members m
    where m.group_id = gA and not m.is_banned;
  insert into t_check (name, ok, detail)
  values ('1.3 a public group is joined without a code', x = 1 and y = 2,
          'joined_notice=' || x || ' members=' || y);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(gA);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = gA and not m.is_banned;
  insert into t_check (name, ok, detail)
  values ('1.4 a third member joins the same way', x = 3, 'members=' || x);

  -- ===== 2. A private group is invisible and not joinable without a code ==
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-خاص', 2, 'private');
  gB := created.id;
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  select count(*) into x from public.public_groups_list(50, 0) l
    where l.id = gB;
  begin
    perform public.join_public_group(gB);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.1 a private group is not in the list and refuses a codeless join',
          x = 0 and raised = 'not_public', 'listed=' || x || ' err=' || raised);

  -- ===== 3. Ten wrong codes pause entry for an hour (§15.5) ==============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  -- (ue owns gB; the wrong-code attempts still count before membership is read.)
  for i in 1..10 loop
    jr := public.join_group_by_code('000000');
  end loop;
  st := jr ->> 'error';  -- the tenth attempt is still just "invalid_code"
  jr := public.join_group_by_code('000000');
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 ten wrong codes are counted, the eleventh is paused',
          st = 'invalid_code' and jr ->> 'error' = 'too_many_attempts',
          'tenth=' || st || ' eleventh=' || coalesce(jr ->> 'error', '-'));

  select invite_code into code2 from public.groups where id = gB;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ue)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(code2);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.2 even the right code is paused while the limit holds',
          jr ->> 'error' = 'too_many_attempts',
          coalesce(jr ->> 'error', 'allowed'));

  -- ===== 4. Reporting (§13.1) ===========================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  rid := (public.report_member(gA, uc, 'اسم مخالف', 'يؤذي الأعضاء')).id;
  begin
    perform public.report_member(gA, ub, 'سبب', null);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  st := raised;
  begin
    perform public.report_member(gA, uc, 'سبب آخر', null);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.1 a member reports another member once, never themselves',
          rid is not null and st = 'cannot_report_self'
            and raised = 'already_reported_today',
          'self=' || coalesce(st, '-') || ' twice=' || coalesce(raised, '-'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select t.reason into st
  from public.group_reports(gA, 'open') t where t.id = rid;
  begin
    perform public.review_report(rid, 'escalated');
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.2 the group admin sees the reason; escalation is refused',
          st = 'اسم مخالف' and raised = 'invalid_status',
          'reason=' || coalesce(st, '-') || ' escalate='
            || coalesce(raised, '-'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.group_reports(gA, 'open');
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.4 a non-admin cannot read the group reports',
          raised = 'not_admin', coalesce(raised, 'allowed'));

  -- A report stays inside its group: an app admin who does not administer it
  -- cannot settle it.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uadm)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.review_report(rid, 'dismissed');
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.5 an app admin from outside the group cannot review the report',
          raised = 'not_admin', coalesce(raised, 'allowed'));

  -- ===== 5. Ban inside a group (§13.2) ==================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.ban_member(gA, uc, 'مخالف للقوانين');
  code2 := public.regenerate_invite_code(gA);
  execute 'reset role';

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  b := public.is_group_member(gA);
  begin
    perform public.join_public_group(gA);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  st := raised;
  jr := public.join_group_by_code(code2);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.1 a banned member is out, and cannot return by list or new code',
          not b and st = 'banned' and jr ->> 'error' = 'banned',
          'member=' || b || ' list=' || coalesce(st, '-')
            || ' code=' || coalesce(jr ->> 'error', '-'));

  select count(*) into x from public.daily_assignments
    where group_id = gA and user_id = uc and status = 'pending';
  select count(*) into y from public.notifications_log
    where group_id = gA and type = 'member_banned';
  insert into t_check (name, ok, detail)
  values ('5.2 the ban leaves no pending wird and tells the group',
          x = 0 and y = 3, 'pending=' || x || ' notices=' || y);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.unban_member(gA, uc);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(gA);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = gA and not m.is_banned;
  insert into t_check (name, ok, detail)
  values ('5.3 an unbanned member can come back', x = 3, 'members=' || x);

  -- ===== 6. Kick is not a ban (§6.5) ====================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.kick_member(gA, ub);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  jr := public.join_group_by_code(code2);
  b := public.is_group_member(gA);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('6.1 a kicked member may rejoin with a live code', b,
          'member_again=' || b);

  select count(*) into x from public.notifications_log
    where group_id = gA and type = 'member_kicked';
  insert into t_check (name, ok, detail)
  values ('6.2 the kick was announced', x >= 2, 'notices=' || x);

  -- ===== 7. App admin: account and IP bans (§13.3) ======================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uadm)::text, true);
  execute 'set local role authenticated';
  b := public.my_app_admin();
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_ban_user(ub, 'مخالف');
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  x := (public.my_app_admin())::int;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('7.1 only the app admin may ban accounts',
          b and raised = 'forbidden' and x = 0,
          'adm=' || b || ' err=' || coalesce(raised, '-') || ' mine=' || x);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uadm)::text, true);
  execute 'set local role authenticated';
  perform public.admin_ban_user(ub, 'مخالف متكرر');
  perform public.admin_ban_ip('203.0.113.9', 'إساءة');
  execute 'reset role';
  select public.is_ip_blocked('203.0.113.9') into b;
  insert into t_check (name, ok, detail)
  values ('7.2 an account ban and an IP ban are recorded', b,
          'ip_blocked=' || b);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  begin
    created := public.create_group('مج-ممنوع', 2, 'private');
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  st := raised;
  jr := public.join_group_by_code(code2);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('7.3 a banned account can neither create nor join',
          st = 'account_blocked' and jr ->> 'error' = 'account_blocked',
          'create=' || coalesce(st, '-')
            || ' join=' || coalesce(jr ->> 'error', '-'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uadm)::text, true);
  execute 'set local role authenticated';
  perform public.admin_unban_user(ub);
  perform public.admin_unban_ip('203.0.113.9');
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-بعد-الرفع', 2, 'private');
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('7.4 lifting the ban lets them work again',
          created.id is not null, coalesce(created.name, '-'));

  -- ===== 8. Conversion, leaving, and successor (§6.3, §6.5) =============
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.set_join_policy(gA, 'code');
  select count(*) into x from public.group_members m
    where m.group_id = gA and not m.is_banned;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('8.1 switching to private keeps every member',
          created.type = 'private' and created.join_policy = 'code' and x = 2,
          created.type || '/' || created.join_policy || ' members=' || x);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.set_join_policy(gA, 'open');
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('8.2 a non-admin cannot switch the join policy',
          raised = 'not_admin', coalesce(raised, 'allowed'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  -- Every row here shares one now(), so make "oldest" explicit or the
  -- successor would be decided by random UUID order.
  update public.group_members set joined_at = now() - interval '2 hours'
    where group_id = gA and user_id = uc;
  update public.group_members set joined_at = now() - interval '1 hour'
    where group_id = gA and user_id = ub;
  execute 'set local role authenticated';
  perform public.leave_group(gA);
  execute 'reset role';
  select p.display_name into st
  from public.groups g
  join public.profiles p on p.id = g.admin_id
  where g.id = gA;
  select count(*) into x from public.notifications_log
    where group_id = gA and type = 'member_left';
  insert into t_check (name, ok, detail)
  values ('8.3 leaving hands the group to the oldest member and tells them',
          st = 'جهاد' and x >= 1,
          'successor=' || coalesce(st, '-') || ' notices=' || x);

  select count(*) into x from public.group_members m where m.group_id = gA;
  select count(*) into y from public.groups g where g.id = gA and g.status = 'active';
  insert into t_check (name, ok, detail)
  values ('8.4 the group survives with its remaining members', x = 2 and y = 1,
          'rows=' || x || ' active=' || y);

  -- ===== Cleanup ========================================================
  delete from public.groups where id in (gA, gB);
  delete from public.groups where admin_id = ub;
  delete from auth.users where id in (ua, ub, uc, ud, ue, uadm);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;