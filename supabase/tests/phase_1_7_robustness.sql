-- Phase 1.7 verification — robustness and hardening, updated for one-group.
--
-- Proves: a member belongs to one active group (creating another leaves the
-- previous one; ending a group keeps its history), the empty-day rule, the
-- distribution watermark and catch-up, the notification pause, the column-
-- scoped client write surface, and that a completion advances the pointer.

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
  g1 uuid; g2 uuid; g3 uuid; gtmp uuid; gx uuid;
  code text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  empty_day date := today - 5;
  raised text; jr jsonb;
  ptr_before int; ptr_after int;
  mc int; watermark date;
  assignments int; wird_rows int; pending_paused int;
  flag_was boolean; note_was text;
  assignment uuid; ptr0 int; ptr1 int;
  n int;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p17-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p17-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p17-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now());

  -- ===== 1. one active group per user; ending keeps history ================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select id into g1 from public.create_group('ح1', 1);
  select id into g2 from public.create_group('ح2', 1);
  select count(*) into n from public.group_members m
    where m.user_id = ua and not m.is_banned;
  insert into t_check (name, ok, detail)
  values ('creating another group leaves the previous one, keeping one membership',
          n = 1 and not exists (select 1 from public.groups where id = g1)
            and exists (select 1 from public.groups where id = g2),
          'memberships=' || n);

  perform public.end_group(g2);
  insert into t_check (name, ok, detail)
  values ('an ended group stays as history',
          exists (select 1 from public.groups where id = g2
                  and status = 'finished'),
          'g2 is finished');

  select id into g3 from public.create_group('ح3', 1);
  select invite_code into code from public.groups where id = g3;
  update public.groups set join_policy = 'code', type = 'private'
    where id = g3;

  -- ===== 2. joining/creating while in one keeps exactly one ================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  jr := public.join_group_by_code(code);
  select count(*) into n from public.group_members m
    where m.user_id = ub and not m.is_banned;
  insert into t_check (name, ok, detail)
  values ('a member joins the target group and has one membership',
          coalesce((jr ->> 'pending')::boolean, false) = false and n = 1,
          'memberships=' || n);

  select id into gtmp from public.create_group('ح-مؤقت', 1);
  select count(*) into n from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = ub and not m.is_banned and g.status = 'active';
  insert into t_check (name, ok, detail)
  values ('creating a new group automatically leaves the old one',
          n = 1
            and exists (select 1 from public.group_members
                        where group_id = gtmp and user_id = ub)
            and not exists (select 1 from public.group_members
                            where group_id = g3 and user_id = ub),
          'memberships=' || n);

  perform public.leave_group(gtmp);
  insert into t_check (name, ok, detail)
  values ('the sole member leaving deletes the temporary group',
          not exists (select 1 from public.groups where id = gtmp),
          'deleted');

  jr := public.join_group_by_code(code);
  insert into t_check (name, ok, detail)
  values ('a former member can rejoin by code',
          coalesce((jr ->> 'ok')::boolean, false)
            and exists (select 1 from public.group_members
                        where group_id = g3 and user_id = ub),
          coalesce(jr::text, '-'));

  -- ===== 3. an empty day does not skip pages ===============================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  select id into gx from public.create_group('ح-فارغ', 3);
  update public.groups
    set created_at = now() - interval '10 days', current_group_page = 10
    where id = gx;
  select current_group_page into ptr_before from public.groups where id = gx;
  perform public.finalize_group_day(gx, empty_day, true);
  select current_group_page into ptr_after from public.groups where id = gx;
  select member_count into mc
    from public.group_day_results where group_id = gx and day = empty_day;
  insert into t_check (name, ok, detail)
  values ('a day with no participants does not advance the pointer',
          ptr_before = 10 and ptr_after = 10,
          'before=' || ptr_before || ' after=' || ptr_after);
  insert into t_check (name, ok, detail)
  values ('the empty day is still recorded',
          mc = 0, 'member_count=' || coalesce(mc::text, 'null'));

  -- ===== 4. the distribution records its watermark =========================
  delete from public.job_state where job = 'distribute';
  perform public.distribute_daily_wird();
  select last_day into watermark from public.job_state where job = 'distribute';
  insert into t_check (name, ok, detail)
  values ('the distribution records its watermark',
          watermark = today, 'last_day=' || coalesce(watermark::text, 'null'));

  -- ===== 5. the dispatcher catches up a missed distribution ================
  delete from public.daily_assignments where group_id in (g3, gx);
  update public.job_state set last_day = today - 1 where job = 'distribute';
  delete from public.job_state where job = 'wird_notifications';
  delete from public.notifications_log
  where day = today and group_id in (g2, g3, gx);

  perform public.dispatch_notifications(
    (today + time '06:05') at time zone 'Asia/Damascus'
  );
  select count(*) into assignments from public.daily_assignments
    where assignment_date = today and group_id in (g3, gx);
  select count(*) into wird_rows from public.notifications_log
    where type = 'wird' and day = today and group_id in (g3, gx);
  select last_day into watermark from public.job_state where job = 'distribute';
  insert into t_check (name, ok, detail)
  values ('the dispatcher recreates a missed distribution',
          assignments > 0, 'assignments=' || assignments);
  insert into t_check (name, ok, detail)
  values ('the catch-up also queues the wird',
          wird_rows > 0, 'wird rows=' || wird_rows);
  insert into t_check (name, ok, detail)
  values ('the catch-up moves the watermark to today',
          watermark = today, 'last_day=' || coalesce(watermark::text, 'null'));

  -- ===== 6. the 90% pause is applied after queueing ========================
  select enabled, note into flag_was, note_was
    from public.feature_flags where key = 'notifications_paused';
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values (
    ua, g3, 'friend_finished', 'p17-pause-probe:' || today, today, '{}'::jsonb
  )
  on conflict (dedupe_key) do nothing;
  update public.job_state set last_day = today where job = 'distribute';
  update public.feature_flags set enabled = true
    where key = 'notifications_paused';

  perform public.dispatch_notifications(
    (today + time '16:30') at time zone 'Asia/Damascus'
  );
  select count(*) into pending_paused from public.notifications_log
    where dedupe_key = 'p17-pause-probe:' || today and status = 'pending';
  insert into t_check (name, ok, detail)
  values ('while paused, a friend-finished notice never slips out',
          pending_paused = 0, 'pending friend_finished=' || pending_paused);

  update public.feature_flags set enabled = flag_was, note = note_was
    where key = 'notifications_paused';

  -- ===== 7. the client write surface is column-scoped ======================
  insert into t_check (name, ok, detail)
  values ('a user can edit their own name',
          has_column_privilege('authenticated', 'public.profiles',
                               'display_name', 'UPDATE'),
          'display_name update');
  insert into t_check (name, ok, detail)
  values ('a user cannot set their lifetime points',
          not has_column_privilege('authenticated', 'public.profiles',
                                   'total_points_lifetime', 'UPDATE'),
          'points update denied');
  insert into t_check (name, ok, detail)
  values ('a user cannot make themselves an app admin',
          not has_column_privilege('authenticated', 'public.profiles',
                                   'is_app_admin', 'UPDATE'),
          'is_app_admin update denied');
  insert into t_check (name, ok, detail)
  values ('group rows are not directly editable',
          not has_table_privilege('authenticated', 'public.groups', 'UPDATE'),
          'groups update denied');
  insert into t_check (name, ok, detail)
  values ('member rows are not directly editable',
          not has_table_privilege('authenticated', 'public.group_members',
                                  'UPDATE'),
          'group_members update denied');
  insert into t_check (name, ok, detail)
  values ('the internal search paths are pinned',
          (select count(*)
             from pg_proc p
             join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public'
              and p.proname in ('generate_invite_code', 'set_updated_at')
              and p.proconfig is not null
              and array_to_string(p.proconfig, ',') like '%search_path=%') = 2,
          'both pinned');

  -- ===== 8. a completion still advances the pointer ========================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  select id into assignment from public.daily_assignments
    where group_id = g3 and user_id = ub and assignment_date = today;
  select personal_page_pointer into ptr0 from public.group_members
    where group_id = g3 and user_id = ub;
  perform public.complete_wird(assignment, 'p17-key-regression-0001', now());
  select personal_page_pointer into ptr1 from public.group_members
    where group_id = g3 and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('a completion still advances the personal pointer',
          ptr1 > ptr0, 'pointer ' || ptr0 || ' -> ' || ptr1);

  -- ===== cleanup ===========================================================
  delete from public.notifications_log
  where day = today and group_id in (g2, g3, gx);
  delete from public.groups where id in (g2, g3, gx);
  delete from public.job_state
  where job in ('distribute', 'notifications', 'wird_notifications');
  delete from auth.users where id in (ua, ub, uc);
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (select 1 from public.profiles where id in (ua, ub, uc))
            and not exists (select 1 from public.groups where admin_id in (ua, uc)),
          'users and groups gone');
end;
$test$;

select n, name, ok, detail from t_check order by n;
