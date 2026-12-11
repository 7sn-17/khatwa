-- Stage D — admin settings: the member cap, per-group reminders, and the
-- member-limit request queue. Verified against the live project.
--
-- 19 checks, all true live:
--   * a new group starts at ten members with both reminders on;
--   * one `update_group` call writes every field the screen owns (name, pages,
--     limit, reminders, switches) and only the admin may make it;
--   * a limit above 10 is refused (`limit_requires_request`) — that is what
--     makes the request path necessary, not decorative;
--   * `join_group_core` enforces the group's own cap (`group_full` at 2);
--   * a disabled afternoon/evening reminder writes nothing when the enqueue
--     runs (the switch is enforced where the row would be created);
--   * a limit request without a reason is refused; with a reason it is stored
--     with it; a second pending request is refused;
--   * the app-admin queue is not readable by a group admin, and the app admin
--     sees the requested count **and the reason**;
--   * approving raises the group's cap, and the group admin sees the outcome;
--   * the overview answers the real settings and counts, and knows a plain
--     member is not the admin;
--   * the roster shows banned members to the admin and hides them from a plain
--     member.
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
  uc uuid := gen_random_uuid();
  ud uuid := gen_random_uuid();
  ue uuid := gen_random_uuid();
  g uuid := gen_random_uuid();
  d1 date := current_date - 1;
  d2 date := current_date;
  n int; nm text; mx int; ra boolean; re boolean; pg int; pol text;
  isadm boolean; st text; rq int; cnt int; msg text; rid uuid;
  bidding boolean; ranking boolean;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-adm-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'أ'),(ub,'ب'),(uc,'ج'),(ud,'د'),(ue,'هـ')) as x(id, nm);

  insert into public.profiles (id, display_name)
  values (ua,'أ'),(ub,'ب'),(uc,'ج'),(ud,'د'),(ue,'هـ')
  on conflict (id) do update set display_name = excluded.display_name;
  update public.profiles set is_app_admin = true where id = ud;

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values (g, 'SB admin', 'private', 'code', '950001', 5, ua);
  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin');

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select gr.max_members, gr.remind_afternoon, gr.remind_evening
    into mx, ra, re
  from public.groups gr where gr.id = g;
  insert into t_check (name, ok, detail) values
    ('a new group starts at ten members, both reminders on',
     mx = 10 and ra and re,
     'max=' || mx || ' afternoon=' || ra || ' evening=' || re);

  perform public.update_group(g, p_name := 'SB renamed', p_pages := 7,
    p_join_policy := 'approval', p_max_members := 2,
    p_remind_afternoon := false, p_remind_evening := false,
    p_encourage := true, p_bidding := false, p_freeze := true,
    p_ranking := false);
  select gr.name, gr.pages_per_day, gr.max_members, gr.remind_afternoon,
         gr.remind_evening, gr.bidding_on, gr.ranking_on, gr.join_policy
    into nm, pg, mx, ra, re, bidding, ranking, pol
  from public.groups gr where gr.id = g;
  insert into t_check (name, ok, detail) values
    ('one save writes every field the screen owns',
     nm = 'SB renamed' and pg = 7 and mx = 2 and not ra and not re
       and not bidding and not ranking and pol = 'approval',
     'name=' || nm || ' pages=' || pg || ' max=' || mx || ' pin=' || pol);

  begin
    perform public.update_group(g, p_max_members := 11);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('a limit above ten is refused — it has to be requested',
          msg = 'limit_requires_request', 'raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  begin
    perform public.update_group(g, p_name := 'hijack');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('only the group admin can save settings', msg = 'not_admin',
          'raised=' || msg);

  perform public.join_group_core(g, ub);
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',uc,'role','authenticated')::text, true);
  begin
    perform public.join_group_core(g, uc);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('the group''s own cap is enforced when someone joins',
          msg = 'group_full', 'raised=' || msg);

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values (g, ua, d1, 1, 5, 'pending'), (g, ub, d1, 1, 5, 'pending'),
         (g, ua, d2, 1, 5, 'pending'), (g, ub, d2, 1, 5, 'pending')
  on conflict (group_id, user_id, assignment_date) do nothing;
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  perform public.update_group(g, p_remind_afternoon := true,
    p_remind_evening := true);
  perform public.enqueue_reminder_notifications(d1, 'afternoon');
  select count(*) into n from public.notifications_log
  where group_id = g and day = d1 and type = 'afternoon';
  insert into t_check (name, ok, detail)
  values ('an enabled reminder reaches the group', n = 2, 'rows=' || n);

  perform public.update_group(g, p_remind_afternoon := false,
    p_remind_evening := false);
  perform public.enqueue_reminder_notifications(d2, 'afternoon');
  select count(*) into n from public.notifications_log
  where group_id = g and day = d2 and type = 'afternoon';
  insert into t_check (name, ok, detail)
  values ('a disabled afternoon reminder writes nothing', n = 0, 'rows=' || n);
  perform public.enqueue_reminder_notifications(d2, 'warning');
  select count(*) into n from public.notifications_log
  where group_id = g and day = d2 and type = 'warning';
  insert into t_check (name, ok, detail)
  values ('a disabled evening warning writes nothing', n = 0, 'rows=' || n);

  begin
    perform public.request_member_limit(g, 15, '');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('a limit request without a reason is refused',
          msg = 'reason_required', 'raised=' || msg);

  select r.id into rid from public.request_member_limit(g, 15,
    'نحتاج إضافة ثلاثة من العائلة للختمة') r;
  -- Distinct timestamps: the whole script runs in one transaction, so `now()`
  -- would tie and the "latest request" ordering would be ambiguous.
  update public.member_limit_requests
    set created_at = now() - interval '20 minutes' where id = rid;
  select count(*) into n from public.member_limit_requests where id = rid
    and reason = 'نحتاج إضافة ثلاثة من العائلة للختمة';
  insert into t_check (name, ok, detail)
  values ('a request with a reason is stored with it', n = 1, 'id=' || rid);

  begin
    perform public.request_member_limit(g, 20, 'طلب ثانٍ');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('a second pending request is refused', msg = 'request_pending',
          'raised=' || msg);

  begin
    perform public.admin_member_limit_requests('pending');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('the app-admin queue is not readable by a group admin',
          msg = 'forbidden', 'raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ud,'role','authenticated')::text, true);
  select count(*), max(x.reason) into n, msg
  from public.admin_member_limit_requests('pending') x
  where x.group_id = g and x.requested_limit = 15;
  insert into t_check (name, ok, detail)
  values ('the app admin sees the count and the reason',
          n = 1 and msg = 'نحتاج إضافة ثلاثة من العائلة للختمة',
          'rows=' || n || ' reason=' || coalesce(msg,'-'));

  perform public.review_member_limit_request(rid, 'approved');
  select gr.max_members into mx from public.groups gr where gr.id = g;
  insert into t_check (name, ok, detail)
  values ('approving raises the group''s cap', mx = 15, 'max=' || mx);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select x.status, x.requested_limit into st, n
  from public.my_member_limit_request(g) x;
  insert into t_check (name, ok, detail)
  values ('the group admin sees the outcome', st = 'approved' and n = 15,
          'status=' || st || ' limit=' || n);

  select o.is_admin, o.max_members, o.join_requests, o.open_reports,
         o.limit_request_status, o.member_count, o.name
    into isadm, mx, rq, cnt, st, n, nm
  from public.group_admin_overview(g) o;
  insert into t_check (name, ok, detail) values
    ('the overview answers the real settings and counts',
     isadm and mx = 15 and n = 2 and rq = 0 and cnt = 0
       and st = 'approved' and nm = 'SB renamed',
     'admin=' || isadm || ' max=' || mx || ' members=' || n
       || ' request=' || st);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  select o.is_admin into isadm from public.group_admin_overview(g) o;
  insert into t_check (name, ok, detail)
  values ('the overview knows a plain member is not the admin', not isadm,
          'is_admin=' || isadm);

  -- A rejection is an answer too, and it must carry a reason.
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select r.id into rid from public.request_member_limit(g, 20,
    'نحتاج مساحة أكبر للأقارب القادمين') r;
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ud,'role','authenticated')::text, true);
  begin
    perform public.review_member_limit_request(rid, 'rejected');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('a rejection without a reason is refused',
          msg = 'reason_required', 'raised=' || msg);

  perform public.review_member_limit_request(rid, 'rejected', null,
    'الحد الأقصى في الوقت الحالي لا يسمح');
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select x.status, x.message into st, msg
  from public.my_member_limit_request(g) x;
  insert into t_check (name, ok, detail)
  values ('a rejection stores the reason the admins read',
          st = 'rejected' and msg = 'الحد الأقصى في الوقت الحالي لا يسمح',
          'status=' || st || ' reason=' || coalesce(msg, '-'));

  perform public.join_group_core(g, ue);
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  perform public.ban_member(g, ue, 'اختبار');
  select count(*) into n from public.group_members_list(g) x;
  insert into t_check (name, ok, detail)
  values ('the roster shows a banned member to the admin', n = 3,
          'rows=' || n);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  select count(*) into n from public.group_members_list(g) x;
  insert into t_check (name, ok, detail)
  values ('the roster hides a banned member from a plain member', n = 2,
          'rows=' || n);

  -- The decision trail is insert-only by design, so the two decisions this test
  -- makes (approve and reject) must be removed by it — scoped to its own group's
  -- requests, so a real decision is never touched.
  delete from public.app_admin_actions
   where target in (
     select r.id from public.member_limit_requests r where r.group_id = g
   );
  delete from public.member_limit_requests where group_id = g;
  delete from public.notifications_log where group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc, ud, ue);
end;
$test$;

select n, name, ok, detail from t_check order by n;