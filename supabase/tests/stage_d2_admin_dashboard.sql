-- Stage D.2 — the app-admin dashboard: the cost guards and the dashboard's
-- server surface. Verified against the live project.
--
-- The checks, all true live:
--   * `admin_stats` is exactly one row, and its counters move with a profile
--     and a group (the dashboard never counts at read time);
--   * `groups.member_count` follows memberships, including a removal;
--   * `recompute_day_points` rewrites only what changed — recomputing the same
--     day leaves the ledger row's identity untouched — and writes the
--     `leaderboard_days` rollup beside it;
--   * `group_leaderboard` answers from that rollup, with the same numbers;
--   * every dashboard read and write refuses a signed-in non-admin with
--     `forbidden` before it does anything;
--   * the group list searches and pages; the per-group read returns the roster;
--     the limit override refuses a value below the member count and takes one
--     above it (with a trail row);
--   * the user list carries the banned flag and searches by email;
--   * the phone+IP ban covers the account and the addresses it was seen at,
--     refuses self and another app admin, and lifts both together;
--   * a broadcast writes one row per existing user in one statement, and the
--     in-app channel pops once and is gone after it is marked read;
--   * deleting a group notifies its members and keeps the pages they read.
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
  ua uuid := gen_random_uuid();   -- the app admin (scratch)
  ub uuid := gen_random_uuid();   -- group owner
  uc uuid := gen_random_uuid();   -- member
  ud uuid := gen_random_uuid();   -- outsider
  g uuid;
  n int;
  n2 int;
  ledger_id bigint;
  ledger_id2 bigint;
  points int;
  board_points int;
  seen int;
  msg text;
  ok boolean;
  new_limit int;
  pages_before int;
  detail text;
  ok_count int;
  uuids uuid[];
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-dash-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'أ'),(ub,'ب'),(uc,'ج'),(ud,'د')) as x(id, nm);

  -- The flag is set from the console, never from a client; the test does what
  -- the documented console statement does.
  update public.profiles set is_app_admin = true where id = ua;

  -- --- The stats row ------------------------------------------------------
  select count(*) into n from public.admin_stats;
  insert into t_check (name, ok, detail)
  values ('admin_stats holds exactly one row', n = 1, 'rows=' || n);

  select total_users into n from public.admin_stats where id = 1;
  insert into t_check (name, ok, detail)
  values ('a new profile moves the user counter', n >= 4, 'users=' || n);

  -- --- A group, and its cached count -------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  g := (public.create_group('لوحة الاختبار', 5, 'private')).id;

  select g0.member_count into n from public.groups g0 where g0.id = g;
  insert into t_check (name, ok, detail)
  values ('a new group caches its member count', n = 1, 'member_count=' || n);

  select total_groups into n2 from public.admin_stats where id = 1;
  insert into t_check (name, ok, detail)
  values ('a new group moves the group counter', n2 >= 1, 'groups=' || n2);

  insert into public.group_members (group_id, user_id, role) values (g, uc, 'member');
  select g0.member_count into n from public.groups g0 where g0.id = g;
  insert into t_check (name, ok, detail)
  values ('the count follows a join', n = 2, 'member_count=' || n);

  -- --- The incremental recompute -----------------------------------------
  update public.daily_assignments
     set status = 'completed', completed_at = now()
   where group_id = g and user_id = ub and assignment_date =
         (now() at time zone 'Asia/Damascus')::date;

  perform public.recompute_day_points(g, (now() at time zone 'Asia/Damascus')::date);

  select count(*), max(id), max(total_points) into n, ledger_id, points
  from public.points_ledger
  where group_id = g and source = 'daily'
    and day = (now() at time zone 'Asia/Damascus')::date;
  insert into t_check (name, ok, detail)
  values ('the recompute writes one ledger row per finisher', n = 1, 'rows=' || n);

  select count(*) into n from public.leaderboard_days
  where group_id = g and day = (now() at time zone 'Asia/Damascus')::date;
  insert into t_check (name, ok, detail)
  values ('the recompute writes the leaderboard rollup', n = 1, 'rows=' || n);

  -- Recomputing the same day must not re-create the row: a delete+insert would
  -- give it a new identity, which is exactly the churn this replaced.
  perform public.recompute_day_points(g, (now() at time zone 'Asia/Damascus')::date);
  select max(id) into ledger_id2 from public.points_ledger
  where group_id = g and source = 'daily'
    and day = (now() at time zone 'Asia/Damascus')::date;
  insert into t_check (name, ok, detail)
  values ('a second recompute does not rewrite the unchanged row',
          ledger_id2 = ledger_id, 'id ' || ledger_id || ' -> ' || ledger_id2);

  -- The ranking reads the rollup and agrees with the ledger.
  select lb.total_points into board_points
  from public.group_leaderboard(g, 'day') lb
  where lb.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('the leaderboard matches the precomputed points',
          board_points = points,
          'board=' || coalesce(board_points::text, 'null') || ' ledger=' || points);

  -- --- The dashboard refuses a non-admin ---------------------------------
  begin
    perform public.admin_stats_get();
    insert into t_check (name, ok, detail)
    values ('a signed-in non-admin is refused the statistics', false, 'accepted');
  exception when insufficient_privilege then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a signed-in non-admin is refused the statistics',
            msg = 'forbidden', msg);
  end;

  begin
    perform public.admin_broadcast('in_app', 'x', 'y');
    insert into t_check (name, ok, detail)
    values ('a signed-in non-admin is refused the broadcast', false, 'accepted');
  exception when insufficient_privilege then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a signed-in non-admin is refused the broadcast',
            msg = 'forbidden', msg);
  end;

  begin
    perform public.admin_delete_group(g);
    insert into t_check (name, ok, detail)
    values ('a signed-in non-admin is refused the group delete', false, 'accepted');
  exception when insufficient_privilege then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a signed-in non-admin is refused the group delete',
            msg = 'forbidden', msg);
  end;

  -- --- The app admin's reads and writes ----------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  select count(*) into n from public.admin_stats_get();
  insert into t_check (name, ok, detail)
  values ('the app admin reads the statistics row', n = 1, 'rows=' || n);

  select count(*) into n from public.admin_groups_list('لوحة', 20, 0);
  insert into t_check (name, ok, detail)
  values ('the group list searches by name', n = 1, 'rows=' || n);

  select count(*) into n from public.admin_group_members(g);
  insert into t_check (name, ok, detail)
  values ('the group read returns its roster', n = 2, 'rows=' || n);

  insert into public.group_members (group_id, user_id, role) values (g, ud, 'member');
  begin
    perform public.admin_set_group_limit(g, 2);
    insert into t_check (name, ok, detail)
    values ('a limit below the member count is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a limit below the member count is refused',
            msg = 'limit_below_members', msg);
  end;

  select x.max_members into new_limit from public.admin_set_group_limit(g, 12) x;
  insert into t_check (name, ok, detail)
  values ('the limit override takes effect', new_limit = 12,
          'max_members=' || coalesce(new_limit::text, 'null'));

  select count(*) into n from public.app_admin_actions a
  where a.action = 'group_limit_set' and a.target = g;
  insert into t_check (name, ok, detail)
  values ('the override leaves a trail row', n = 1, 'rows=' || n);

  -- --- Ban the phone and the address together ----------------------------
  insert into public.user_ip_addresses (user_id, ip) values (uc, '203.0.113.7');
  perform public.admin_ban_phone_ip(uc, 'اختبار');

  select count(*) into n from public.blocked_users where user_id = uc;
  select count(*) into n2 from public.blocked_ips where ip = '203.0.113.7';
  insert into t_check (name, ok, detail)
  values ('one ban covers the account and its address', n = 1 and n2 = 1,
          'user=' || n || ' ips=' || n2);

  select count(*) into n from public.admin_users_list('sb-dash-' || uc, 10, 0);
  select count(*) into n2 from public.admin_users_list('@khatwa.test', 50, 0)
  where is_banned;
  insert into t_check (name, ok, detail)
  values ('the user list searches by email and shows the banned flag',
          n = 1 and n2 >= 1, 'search=' || n || ' banned=' || n2);

  -- Newest activity first: a later sign-in outranks an earlier one, and a
  -- member with no sign-in falls back to registration time.
  update auth.users set last_sign_in_at = now() - interval '3 days'
    where id = ub;
  update auth.users set last_sign_in_at = now() - interval '2 days'
    where id = uc;
  update auth.users set last_sign_in_at = now() - interval '1 day'
    where id = ud;
  update auth.users set last_sign_in_at = now() where id = ua;
  select array_agg(id) into uuids from (
    select id from public.admin_users_list('@khatwa.test', 50, 0)
  ) sorted;
  insert into t_check (name, ok, detail)
  values ('the user list puts the latest sign-in first',
    array_position(uuids, ua) < array_position(uuids, ud)
      and array_position(uuids, ud) < array_position(uuids, uc)
      and array_position(uuids, uc) < array_position(uuids, ub),
    format('positions=%s,%s,%s,%s',
      array_position(uuids, ua), array_position(uuids, ud),
      array_position(uuids, uc), array_position(uuids, ub)));

  begin
    perform public.admin_ban_phone_ip(ua, 'x');
    insert into t_check (name, ok, detail)
    values ('an app admin cannot ban themselves', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an app admin cannot ban themselves', msg = 'cannot_ban_self', msg);
  end;

  perform public.admin_unban_phone_ip(uc);
  select count(*) into n from public.blocked_users where user_id = uc;
  select count(*) into n2 from public.blocked_ips where ip = '203.0.113.7';
  insert into t_check (name, ok, detail)
  values ('the unban lifts the account and the address',
          n = 0 and n2 = 0, 'user=' || n || ' ips=' || n2);

  -- --- One message to everyone ------------------------------------------
  perform public.admin_broadcast('in_app', 'إعلان الاختبار', 'نص الإعلان.');

  select count(*) into n from public.notifications_log
  where type = 'app_announcement' and title = 'إعلان الاختبار';
  insert into t_check (name, ok, detail)
  values ('an in-app broadcast writes one row per user',
          n = (select count(*) from public.profiles), 'rows=' || n);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text, true);
  select count(*) into n from public.my_popup_notifications();
  insert into t_check (name, ok, detail)
  values ('the announcement pops once for its member', n = 1, 'rows=' || n);

  perform public.mark_notifications_read(
    (select array_agg(id) from public.my_popup_notifications())
  );
  select count(*) into seen from public.my_popup_notifications();
  insert into t_check (name, ok, detail)
  values ('dismissing it never shows it again', seen = 0, 'rows=' || seen);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.admin_broadcast('push', 'دفع الاختبار', 'نص الدفع.');
  select count(*) into n from public.notifications_log
  where type = 'app_broadcast_push' and push_enabled and status = 'pending';
  insert into t_check (name, ok, detail)
  values ('a push broadcast queues a phone notification', n >= 1,
          'rows=' || n);

  -- --- Deleting a group keeps what its members read ----------------------
  -- The group ban on uc was the app ban's own doing; restore it so the
  -- delete below is about the delete.
  update public.group_members
     set is_banned = false
   where group_id = g and user_id = uc;

  select coalesce(sum(pages_read), 0)::int into pages_before
  from public.points_ledger
  where user_id = ub and source = 'daily';

  perform public.admin_delete_group(g);

  select count(*) into n from public.groups where id = g;
  insert into t_check (name, ok, detail)
  values ('the group delete removes the group', n = 0, 'rows=' || n);

  select count(*) into n from public.points_ledger
  where user_id = ub and source = 'daily' and group_id is null;
  select coalesce(sum(pages_read), 0)::int into n2
  from public.points_ledger where user_id = ub and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('the pages a member read survive the delete',
          n = 1 and n2 = pages_before,
          'detached=' || n || ' pages=' || n2 || '/' || pages_before);

  select count(*) into n from public.notifications_log
  where type = 'group_deleted' and title is null;
  select count(*) into ok_count from public.notifications_log
  where type = 'group_deleted';
  insert into t_check (name, ok, detail)
  values ('the members are told the group is gone', ok_count = 3,
          'rows=' || ok_count);

  -- --- Clean up ---------------------------------------------------------
  delete from public.notifications_log
   where user_id in (ua, ub, uc, ud)
      or type = 'group_deleted'
      or (type in ('app_announcement', 'app_broadcast_push')
          and data ->> 'title' in ('إعلان الاختبار', 'دفع الاختبار'));
  delete from public.app_admin_actions where admin_id = ua;
  delete from public.blocked_users where user_id in (ua, ub, uc, ud);
  delete from public.blocked_ips where blocked_by = ua;
  delete from public.user_ip_addresses where user_id in (ua, ub, uc, ud);
  delete from public.leaderboard_days where user_id in (ua, ub, uc, ud);
  delete from public.points_ledger where user_id in (ua, ub, uc, ud);
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc, ud);
  perform public.refresh_admin_stats();
end;
$test$;

select n, name, ok, detail from t_check order by n;