-- Phase 1 core MVP verification — sub-phases 1.1, 1.2, 1.3, 1.4 and 1.6.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_1_core_mvp.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It drives the load-bearing logic of the first
-- sub-phases — the auth trigger and RLS, group create/join/regenerate/transfer/
-- leave/delete, the wird complete/undo/day rule, and the personal/group streak
-- freeze/break model (PRD §8) — with throwaway users, then removes everything it
-- made. The notification/usage paths and the trust surface have their own
-- suites (`phase_1_5_*`, `phase_1_7_*`, `phase_1_8_*`).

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
  gA uuid; gB uuid; gC uuid; gD uuid; gE uuid; gF uuid; gLone uuid;
  code text; old_code text;
  aid uuid; aid2 uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  yday date := today - 1;
  created public.groups;
  res public.group_day_results;
  x text; n int; raised text; st text; ptr int; jr jsonb;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'core-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'core-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'core-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now()),
    (ud, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'core-d@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"دعاء"}', now(), now());

  -- ===== 1.1 profiles, RLS and account deletion ==========================
  select display_name into x from public.profiles where id = ua;
  insert into t_check (name, ok, detail)
  values ('1.1 the auth trigger seeds the Google profile', x = 'أحمد', x);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  update public.profiles set display_name = 'HACKED' where id = ua;
  get diagnostics n = row_count;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.1 a user cannot edit another profile', n = 0, 'rows=' || n);

  execute 'set local role authenticated';
  update public.profiles set display_name = 'بشار الجديد' where id = ub;
  get diagnostics n = row_count;
  execute 'reset role';
  select display_name into x from public.profiles where id = ub;
  insert into t_check (name, ok, detail)
  values ('1.1 a user can edit their own name', n = 1 and x = 'بشار الجديد', x);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select * into created from public.create_group('مج-إدارة', 1); gA := created.id;
  select invite_code into code from public.groups where id = gA;

  -- Phase 5b makes approval the default for a private group; these
  -- fixtures cover the instant code path, so pin them to it.
  update public.groups set join_policy = 'code', type = 'private'
    where id = gA;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  perform public.join_group_by_code(code);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select * into created from public.create_group('مج-وحيد', 1); gLone := created.id;
  perform public.delete_my_account();
  insert into t_check (name, ok, detail)
  -- The roles model (Stage D) makes the successor the *owner*:
  -- `groups.admin_id` is kept equal to the owner row by the `groups_owner_sync`
  -- trigger, so writing it promotes that member. See stage_d_group_roles.sql.
  values ('1.1 deleting an owner hands the group to the oldest member',
          exists (select 1 from public.groups where id = gA and admin_id = ub)
          and exists (select 1 from public.group_members
                      where group_id = gA and user_id = ub and role = 'owner'),
          'owner = oldest member');
  insert into t_check (name, ok, detail)
  values ('1.1 deleting an account removes a lone group',
          not exists (select 1 from public.groups where id = gLone),
          'lone group gone');
  delete from auth.users where id = ua;

  -- ===== 1.2 groups and the invite code =================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  perform public.delete_group(gA);  -- free ub's admin slot

  select * into created from public.create_group('مج-الرمز', 2);
  gB := created.id; code := created.invite_code;

  -- Phase 5b makes approval the default for a private group; these
  -- fixtures cover the instant code path, so pin them to it.
  update public.groups set join_policy = 'code', type = 'private'
    where id = gB;
  insert into t_check (name, ok, detail)
  values ('1.2 the invite code is 6 digits', code ~ '^[0-9]{6}$', code);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  perform public.join_group_by_code(code);
  perform public.join_group_by_code(code);
  select count(*) into n from public.group_members where group_id = gB;
  insert into t_check (name, ok, detail)
  values ('1.2 joining is immediate and idempotent', n = 2, 'members=' || n);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  jr := public.join_group_by_code('999999');
  insert into t_check (name, ok, detail)
  values ('1.2 an unknown code is rejected',
          jr ->> 'error' = 'invalid_code', coalesce(jr ->> 'error', '(none)'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  old_code := code;
  code := public.regenerate_invite_code(gB);
  insert into t_check (name, ok, detail)
  values ('1.2 regenerating returns a new code', code <> old_code,
          old_code || ' -> ' || code);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  jr := public.join_group_by_code(old_code);
  insert into t_check (name, ok, detail)
  values ('1.2 the old code stops working at once',
          jr ->> 'error' = 'invalid_code', coalesce(jr ->> 'error', '(none)'));
  perform public.join_group_by_code(code);
  select count(*) into n from public.group_members where group_id = gB;
  insert into t_check (name, ok, detail)
  values ('1.2 the new code joins immediately', n = 3, 'members=' || n);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  perform public.transfer_admin(gB, uc);
  insert into t_check (name, ok, detail)
  -- `transfer_admin` is the old name for handing the group over; it requires
  -- the owner now, and the taker becomes the owner (the old owner keeps an
  -- admin seat) — the roles model, not the single-admin one this predates.
  values ('1.2 the owner can hand the group over (the taker becomes the owner)',
          exists (select 1 from public.groups where id = gB and admin_id = uc)
          and exists (select 1 from public.group_members
                      where group_id = gB and user_id = uc and role = 'owner')
          and exists (select 1 from public.group_members
                      where group_id = gB and user_id = ub and role = 'admin'),
          'handed over');

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  -- Make "oldest" unambiguous: every row in this block shares one now(), so
  -- without this the successor would be decided by random UUID order.
  update public.group_members set joined_at = now() - interval '2 hours'
    where group_id = gB and user_id = ub;
  update public.group_members set joined_at = now() - interval '1 hour'
    where group_id = gB and user_id = ud;
  perform public.leave_group(gB);
  insert into t_check (name, ok, detail)
  values ('1.2 an admin leaving without a successor gives the oldest member',
          exists (select 1 from public.groups where id = gB and admin_id = ub),
          'admin = ub (oldest)');
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  perform public.end_group(gB);
  insert into t_check (name, ok, detail)
  values ('1.2 ending a group marks it finished',
          exists (select 1 from public.groups where id = gB and status = 'finished'),
          'finished');
  perform public.delete_group(gB);

  -- ===== 1.3 the daily wird ==============================================
  select * into created from public.create_group('مج-الورد', 2); gC := created.id;
  select id into aid from public.daily_assignments
  where group_id = gC and user_id = ub and assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('1.3 the creator gets today''s wird from page 1',
          (select start_page from public.daily_assignments where id = aid) = 1
          and (select end_page from public.daily_assignments where id = aid) = 2,
          'aid=' || coalesce(aid::text, 'null'));

  perform public.complete_wird(aid, 'core-key-00000001', now());
  perform public.complete_wird(aid, 'core-key-00000002', now());
  select count(*) into n from public.completions where assignment_id = aid;
  select status into st from public.daily_assignments where id = aid;
  select personal_page_pointer into ptr from public.group_members
  where group_id = gC and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('1.3 a double press counts once and advances the pointer',
          st = 'completed' and n = 1 and ptr = 2,
          'completions=' || n || ' status=' || st || ' pointer=' || ptr);

  perform public.update_group_pages(gC, 5);
  select end_page into n from public.daily_assignments where id = aid;
  insert into t_check (name, ok, detail)
  values ('1.3 changing the pages leaves today''s wird untouched', n = 2,
          'end=' || n);

  perform public.undo_wird(aid);
  select status into st from public.daily_assignments where id = aid;
  select personal_page_pointer into ptr from public.group_members
  where group_id = gC and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('1.3 undo before midnight clears the finish and the pointer',
          st = 'pending' and ptr = 0, 'status=' || st || ' pointer=' || ptr);

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values (gC, ub, yday, 3, 4, 'pending') returning id into aid2;
  begin perform public.complete_wird(aid2, 'core-key-00000003', now()); raised := null;
  exception when others then raised := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('1.3 a finish on the wrong day is rejected',
          coalesce(raised, '') like '%wrong_day%', coalesce(raised, '(none)'));

  perform public.complete_wird(
    aid2, 'core-key-00000004', (yday + time '23:50') at time zone 'Asia/Damascus'
  );
  select status into st from public.daily_assignments where id = aid2;
  insert into t_check (name, ok, detail)
  values ('1.3 an offline finish before midnight keeps its real day',
          st = 'completed', 'status=' || st);

  begin perform public.undo_wird(aid2); raised := null;
  exception when others then raised := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('1.3 undo after midnight is rejected',
          coalesce(raised, '') like '%undo_after_midnight%',
          coalesce(raised, '(none)'));
  perform public.delete_group(gC);

  -- ===== 1.4 streaks: succeed, freeze, break =============================
  select * into created from public.create_group('مج-السلاسل', 1); gD := created.id;
  select invite_code into code from public.groups where id = gD;
  -- Phase 5b makes approval the default; this fixture needs the instant path.
  update public.groups set join_policy = 'code', type = 'private'
    where id = gD;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  perform public.join_group_by_code(code);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ud)::text, true);
  perform public.join_group_by_code(code);
  update public.groups set created_at = now() - interval '30 days' where id = gD;

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values
    (gD, ub, today - 5, 1, 1, 'completed'),
    (gD, uc, today - 5, 1, 1, 'completed'),
    (gD, ud, today - 5, 1, 1, 'completed');
  perform public.finalize_group_day(gD, today - 5);
  select * into res from public.group_day_results where group_id = gD and day = today - 5;
  insert into t_check (name, ok, detail)
  values ('1.4 an all-completed day succeeds',
          res.succeeded and not res.broken and not res.froze, 'succeeded');

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values
    (gD, ub, today - 4, 1, 1, 'completed'),
    (gD, uc, today - 4, 1, 1, 'completed'),
    (gD, ud, today - 4, 1, 1, 'missed');
  perform public.finalize_group_day(gD, today - 4);
  select * into res from public.group_day_results where group_id = gD and day = today - 4;
  insert into t_check (name, ok, detail)
  values ('1.4 below 70% completed breaks the group streak',
          res.broken and not res.froze and not res.succeeded,
          format('succeeded=%s froze=%s broken=%s',
                 res.succeeded, res.froze, res.broken));

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values
    (gD, ub, today - 3, 1, 1, 'completed'),
    (gD, uc, today - 3, 1, 1, 'completed'),
    (gD, ud, today - 3, 1, 1, 'missed');
  perform public.finalize_group_day(gD, today - 3);
  select * into res from public.group_day_results where group_id = gD and day = today - 3;
  insert into t_check (name, ok, detail)
  values ('1.4 the same person missing twice in a row breaks the streak',
          res.broken, 'broken');

  perform public.recompute_streaks(gD);
  select group_streak into n from public.groups where id = gD;
  select personal_streak into ptr from public.streaks where group_id = gD and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('1.4 the group streak is 0 after the break', n = 0, 'group_streak=' || n);
  insert into t_check (name, ok, detail)
  values ('1.4 a member who read every day keeps a 3-day personal streak',
          ptr = 3, 'personal=' || ptr);

  -- ===== 1.6 lifecycle cleanup ==========================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  perform public.delete_group(gD);
  insert into t_check (name, ok, detail)
  values ('1.6 deleting a group removes the group and everything it owns',
          not exists (select 1 from public.groups where id = gD)
          and not exists (select 1 from public.group_members where group_id = gD)
          and not exists (select 1 from public.daily_assignments where group_id = gD),
          'cascade');

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  select * into created from public.create_group('مج-فردي', 1); gE := created.id;
  update public.groups set created_at = now() - interval '30 days' where id = gE;
  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page, status)
  values (gE, ub, today - 2, 1, 1, 'missed');
  perform public.finalize_group_day(gE, today - 2);
  select * into res from public.group_day_results where group_id = gE and day = today - 2;
  insert into t_check (name, ok, detail)
  values ('1.4 a lone member''s miss breaks the streak', res.broken, 'broken');
  perform public.delete_group(gE);

  select * into created from public.create_group('مج-الأخير', 1); gF := created.id;
  perform public.leave_group(gF);
  insert into t_check (name, ok, detail)
  values ('1.6 the last member leaving deletes the group',
          not exists (select 1 from public.groups where id = gF), 'deleted');

  -- ===== cleanup ========================================================
  delete from public.notifications_log where user_id in (ub, uc, ud);
  delete from public.groups where id in (gA, gB, gC, gD, gE, gF, gLone);
  delete from auth.users where id in (ub, uc, ud);
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (select 1 from public.profiles where id in (ub, uc, ud))
          and not exists (select 1 from public.groups
                          where id in (gA, gB, gC, gD, gE, gF, gLone)),
          'clean');
end;
$test$;

select n, name, ok, detail from t_check order by n;
