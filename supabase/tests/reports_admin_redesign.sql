-- Reports & penalties redesign (owner device-test round, 2026-12-28).
--
-- Proves:
--   * every new group or global report notifies all app admins and not group
--     admins; an idempotent retry of an open global report does not notify
--     twice;
--   * reports and their queue/settle/delete are app-admin only;
--   * deleting a report audits report_deleted, clears penalty references and
--     removes that report's report_received notices;
--   * a penalty can settle a global report (report_id no longer FK-bound);
--   * points_deduction with an amount really deducts part of the total
--     durably, while legacy empty params still reset; pages_reset resets pages
--     (not points); a timed penalty notice carries type/amount/preset/ends_at;
--   * app-admin warnings and broadcasts are queued as expected (warning ->
--     app_warning row; in-app broadcast -> sent inbox row; push broadcast ->
--     pending push row);
--   * member_profile_summary exposes the member's current group only to an app
--     admin, never to the member themselves or another regular member;
--   * admin_users_list orders by application join (auth.users.created_at),
--     never last sign-in.

drop table if exists public.zz_rep_redesign_check;
create table public.zz_rep_redesign_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- app admin
  ub uuid := gen_random_uuid();   -- second app admin
  uo uuid := gen_random_uuid();   -- owner of g1
  ug uuid := gen_random_uuid();   -- group admin of g1
  um uuid := gen_random_uuid();   -- member / reporter
  uw uuid := gen_random_uuid();   -- target member
  ux uuid := gen_random_uuid();   -- unrelated member
  g1 uuid;
  rep_group uuid;
  r1 jsonb;
  r1_id uuid;
  pen public.penalties;
  got text;
  n int;
  b boolean;
  out jsonb;
  first_id uuid;
  third_id uuid;
  join_at timestamptz;
  auth_join timestamptz;
  before_points bigint;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-redesign-' || x.id || '@khatwa.test', 'x',
         now(), now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير التطبيق'),(ub,'مدير ثانٍ'),(uo,'مالك المجموعة'),
               (ug,'مشرف المجموعة'),(um,'عضو'),(uw,'العضو المستهدف'),
               (ux,'عضو آخر')) as x(id, nm);

  update public.profiles set is_app_admin = true where id in (ua, ub);

  -- Controlled join dates and last sign-ins: uw joined most recently but has
  -- not signed in for days; um joined earlier and signed in just now.
  update auth.users set created_at = now() - interval '1 day',
    last_sign_in_at = now() - interval '5 days' where id = uw;
  update auth.users set created_at = now() - interval '5 days',
    last_sign_in_at = now() where id = um;
  update auth.users set created_at = now() - interval '3 days',
    last_sign_in_at = now() - interval '1 day' where id = ug;
  update auth.users set created_at = now() - interval '15 days' where id = ux;
  update auth.users set created_at = now() - interval '20 days' where id in (ua, ub);
  update auth.users set created_at = now() - interval '25 days' where id = uo;

  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('مجموعة الاختبار', 5, 'private')).id;

  insert into public.group_members (group_id, user_id, role) values
    (g1, ug, 'admin'),
    (g1, um, 'member'),
    (g1, uw, 'member');

  -- =======================================================================
  -- 1. Filing reports notifies every app admin only
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  rep_group := (public.report_member(
    g1, uw, 'إزعاج متكرّر', 'تفاصيل البلاغ', 'spam')).id;

  select count(*) into n from public.notifications_log
   where user_id = ua and type = 'report_received'
     and data ->> 'report_id' = rep_group::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('group report notifies the first app admin', n = 1, n::text);

  select count(*) into n from public.notifications_log
   where user_id = ub and type = 'report_received'
     and data ->> 'report_id' = rep_group::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('group report notifies every app admin', n = 1, n::text);

  select count(*) into n from public.notifications_log
   where user_id in (ua, ub) and type = 'report_received'
     and data ->> 'report_id' = rep_group::text
     and push_enabled is true and status = 'pending';
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('group report notices are push-enabled for app admins',
    n = 2, n::text);

  select count(*) into n from public.notifications_log
   where user_id in (uo, ug, um, uw) and type = 'report_received';
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('group report never notifies group admins or members', n = 0, n::text);

  select (data ->> 'scope') || '/' || (data ->> 'reported') into got
  from public.notifications_log
   where user_id = ua and type = 'report_received'
     and data ->> 'report_id' = rep_group::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('the report notice carries its scope and target',
    got = 'group/العضو المستهدف', coalesce(got,'null'));

  r1 := public.report_user_global(
    uw, 'كلام مسيء في الترتيب', 'تفاصيل عامة', 'harassment');
  r1_id := (r1 ->> 'id')::uuid;

  select count(*) into n from public.notifications_log
   where user_id in (ua, ub) and type = 'report_received'
     and data ->> 'report_id' = r1_id::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('global report notifies every app admin', n = 2, n::text);

  select count(*) into n from public.notifications_log
   where user_id in (ua, ub) and type = 'report_received'
     and data ->> 'report_id' = r1_id::text
     and push_enabled is true and status = 'pending';
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('global report notices are push-enabled for app admins',
    n = 2, n::text);

  select count(*) into n from public.notifications_log
   where user_id in (uo, ug, um, uw) and type = 'report_received'
     and data ->> 'report_id' = r1_id::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('global report notifies no group admin or member', n = 0, n::text);

  -- A retry returns the same open row and must not notify again.
  r1 := public.report_user_global(
    uw, 'كلام مسيء في الترتيب', 'تفاصيل عامة', 'harassment');
  select count(*) into n from public.notifications_log
   where type = 'report_received' and data ->> 'report_id' = r1_id::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('retrying an open global report does not notify twice',
    n = 2 and (r1 ->> 'id')::uuid = r1_id, n::text);

  -- =======================================================================
  -- 2. The queue, settle and delete are app-admin only
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  begin
    perform * from public.admin_report_list(g1, 'open');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a group admin cannot read the queue', got = '42501', got);

  begin
    perform public.admin_report_resolve(rep_group, 'reviewed', 'لا');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a group admin cannot settle a report', got = '42501', got);

  begin
    perform public.admin_report_delete(rep_group);
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a group admin cannot delete a report', got = '42501', got);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select count(*) into n from public.admin_report_list(null, null)
   where id in (rep_group, r1_id);
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('an app admin reads both the group and global report', n = 2, n::text);

  begin
    perform * from public.admin_report_list(null, null);
    got := 'ok';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('an app admin may read the queue', got = 'ok', got);

  -- =======================================================================
  -- 3. Penalty effects, variety and notices
  -- =======================================================================
  insert into public.global_points_days (user_id, day, points, pages)
  values (uw, current_date - 1, 100, 10)
  on conflict (user_id, day) do update set points = 100, pages = 10;

  pen := public.admin_penalty_apply(
    'app', null, uw, 'points_deduction', 'خصم جزئي للنقاط',
    '{"amount": 25}'::jsonb, null, r1_id, null);

  select coalesce(points, 0) into before_points
  from public.member_points_pages(uw);
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a points deduction with an amount deducts just that amount',
    before_points = 75, before_points::text);

  select count(*) into n from public.member_adjustments
   where user_id = uw and points_delta = -25;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('partial deduction is a durable adjustment', n = 1, n::text);

  select (data ->> 'amount') || '/' || (data ->> 'kind') into got
  from public.notifications_log
   where user_id = uw and type = 'points_deduction_admin'
     and data ->> 'reason' = 'خصم جزئي للنقاط';
  select count(*) into n from public.notifications_log
   where user_id = uw and type = 'penalty' and data ->> 'penalty_id' = pen.id::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('the target gets one deduction notice with its amount, not a duplicate penalty row',
    got = '25/adjustment' and n = 0, coalesce(got,'null') || '/penalty=' || n::text);

  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a penalty can settle a global report',
    pen.report_id = r1_id, coalesce(pen.report_id::text, 'null'));

  -- pages_reset must reset the page pointer, not zero points.
  update public.groups set current_group_page = 10 where id = g1;
  update public.group_members set personal_page_pointer = 50
   where group_id = g1 and user_id = uw;

  pen := public.admin_penalty_apply(
    'group', g1, uw, 'pages_reset', 'إعادة تقدّم القراءة', '{}'::jsonb);

  select personal_page_pointer into n from public.group_members
   where group_id = g1 and user_id = uw;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('pages_reset moves the page pointer to the group page',
    n = 10, n::text);

  select coalesce(points, 0) into before_points
  from public.member_points_pages(uw);
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('pages_reset leaves points untouched', before_points = 75,
    before_points::text);

  select data ->> 'type' into got from public.notifications_log
   where user_id = uw and type = 'penalty' and data ->> 'penalty_id' = pen.id::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('pages_reset notice reports its type', got = 'pages_reset',
    coalesce(got,'null'));

  -- A timed penalty carries its server preset and end in the notice.
  pen := public.admin_penalty_apply(
    'app', null, uw, 'mute', 'إسكات مؤقت', '{}'::jsonb, null, null, '7d');

  select (data ->> 'preset') || '/' || ((data ->> 'ends_at') is not null)::text
    into got
  from public.notifications_log
   where user_id = uw and type = 'penalty' and data ->> 'penalty_id' = pen.id::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a timed penalty notice carries preset and ends_at',
    got = '7d/true', coalesce(got,'null'));

  -- streak_reset updates the group member streak (and the other tables if present).
  update public.group_members set personal_streak = 9
   where group_id = g1 and user_id = uw;
  pen := public.admin_penalty_apply(
    'group', g1, uw, 'streak_reset', 'تصفير السلسلة', '{}'::jsonb);
  select personal_streak into n from public.group_members
   where group_id = g1 and user_id = uw;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('streak_reset zeroes the member streak', n = 0, n::text);

  -- Legacy empty-params points_deduction still runs the points reset RPC.
  perform public.admin_penalty_apply(
    'app', null, uw, 'points_deduction', 'تصفير النقاط كاملة', '{}'::jsonb);
  select count(*) into n from public.member_resets
   where user_id = uw and kind = 'points' and group_id is null
     and reason = 'تصفير النقاط كاملة';
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('legacy points deduction without amount still resets',
    n = 1, n::text);

  -- =======================================================================
  -- 4. Deleting reports: audit, penalty unlinking, notices removed
  -- =======================================================================
  pen := public.admin_penalty_apply(
    'group', g1, uw, 'warning', 'تنبيه مرتبط بالبلاغ', '{}'::jsonb,
    null, rep_group, null);

  perform public.admin_report_delete(rep_group);
  select count(*) into n from public.reports where id = rep_group;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('deleting a group report removes it from the log', n = 0, n::text);

  select count(*) into n from public.app_admin_actions
   where action = 'report_deleted' and target = uw
     and details ->> 'report_id' = rep_group::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('report deletion is audited', n = 1, n::text);

  select count(*) into n from public.penalties
   where id = pen.id and report_id is null;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('deleting a report clears the penalty reference', n = 1, n::text);

  select count(*) into n from public.notifications_log
   where type = 'report_received' and data ->> 'report_id' = rep_group::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('deleting a report removes its report notices', n = 0, n::text);

  perform public.admin_report_delete(r1_id);
  select count(*) into n from public.global_reports where id = r1_id;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('deleting a global report removes it from the log', n = 0, n::text);

  select count(*) into n from public.app_admin_actions
   where action = 'report_deleted' and details ->> 'scope' = 'global'
     and details ->> 'report_id' = r1_id::text;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('global report deletion is audited', n = 1, n::text);

  -- =======================================================================
  -- 5. Warnings and broadcasts are queued for real delivery/inbox
  -- =======================================================================
  perform public.admin_warn_user(uw, 'هذا تنبيه من إدارة التطبيق');
  select count(*) into n from public.notifications_log
   where user_id = uw and type = 'app_warning'
     and data ->> 'message' = 'هذا تنبيه من إدارة التطبيق';
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('an admin warning queues an app_warning notice', n = 1, n::text);

  perform public.admin_broadcast('in_app', 'عنوان إعلان', 'نص الإعلان');
  select count(*) into n from public.notifications_log
   where user_id = uw and type = 'app_announcement' and status = 'sent'
     and title = 'عنوان إعلان' and body = 'نص الإعلان';
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('an in-app broadcast lands immediately in the inbox', n = 1, n::text);

  perform public.admin_broadcast('push', 'عنوان دفع', 'نص الدفع');
  select count(*) into n from public.notifications_log
   where user_id = uw and type = 'app_broadcast_push' and status = 'pending'
     and push_enabled is true;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a push broadcast queues one pushable row per member', n = 1, n::text);

  -- =======================================================================
  -- 6. Profile group is app-admin only (never the member's own profile)
  -- =======================================================================
  select public.member_profile_summary(null, uw) into out;
  select (out -> 'member_group') ->> 'name' into got;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('an app admin profile summary shows the member''s group',
    got = 'مجموعة الاختبار', coalesce(got,'null'));

  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  select public.member_profile_summary(null, uw) into out;
  select out -> 'member_group' = 'null'::jsonb into b;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('another regular member does not get the private group field',
    b, coalesce((out -> 'member_group')::text, 'null'));

  select public.member_profile_summary(null, null) into out;
  select out -> 'member_group' = 'null'::jsonb into b;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('a member''s own summary withholds the group row',
    b, coalesce((out -> 'member_group')::text, 'null'));

  -- =======================================================================
  -- 7. Admin users list: application join date, never last sign-in
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select id into first_id from public.admin_users_list(null, 50, 0) limit 1;
  select id into third_id from public.admin_users_list(null, 50, 0) offset 2 limit 1;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('admin users list starts with the newest joined account',
    first_id = uw and third_id = um,
    coalesce(first_id::text, 'null') || '/' || coalesce(third_id::text, 'null'));

  select created_at into join_at from public.admin_users_list(null, 50, 0)
   where id = uw;
  select created_at into auth_join from auth.users where id = uw;
  insert into public.zz_rep_redesign_check (name, ok, detail)
  values ('the returned join date is the auth account creation date',
    join_at = auth_join, coalesce(join_at::text, 'null'));

  -- --- Clean up ------------------------------------------------------------
  delete from public.notifications_log
   where user_id in (ua, ub, uo, ug, um, uw, ux)
      or type = 'report_received';
  delete from public.warnings where member_id in (ua, ub, uo, ug, um, uw, ux);
  delete from public.member_adjustments where user_id in (ua, ub, uo, ug, um, uw, ux);
  delete from public.penalties where target_id in (ua, ub, uo, ug, um, uw, ux);
  delete from public.reports where reporter_id in (ua, ub, uo, ug, um, uw, ux);
  delete from public.global_reports where reporter_id in (ua, ub, uo, ug, um, uw, ux);
  delete from public.global_points_days where user_id in (ua, ub, uo, ug, um, uw, ux);
  delete from public.groups where id = g1;
  delete from public.app_admin_actions
   where target in (ua, ub, uo, ug, um, uw, ux)
      or admin_id in (ua, ub, uo, ug, um, uw, ux);
  delete from auth.users where id in (ua, ub, uo, ug, um, uw, ux);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_rep_redesign_check order by n;

drop table public.zz_rep_redesign_check;
