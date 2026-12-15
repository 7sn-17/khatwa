-- Phase 6 verification — the khatmah finishes, is archived, and restarts.
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_6_khatmah.sql
--
-- It proves: ten pages before the end one "nearly there" notice goes out;
-- the night the schedule reaches 604 the khatmah is archived with the data a
-- certificate needs and every member is told; a non-member cannot read the
-- archive; restarting is refused while the khatmah is unfinished and by anyone
-- but the admin; and a restart puts the group and every member back on page 1
-- with the khatmah number incremented.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();  -- admin
  ub uuid := gen_random_uuid();  -- member
  uc uuid := gen_random_uuid();  -- stranger
  g uuid;
  code text;
  d1 date := (now() at time zone 'Asia/Damascus')::date - 3;
  d2 date := (now() at time zone 'Asia/Damascus')::date - 2;
  created public.groups;
  x int;
  y int;
  st text;
  ptr int;
  cert jsonb;
  aid uuid;
  priv boolean;
  raised text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p6-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p6-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p6-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جهاد"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.create_group('مج-الختمة', 4, 'public');
  execute 'reset role';
  g := created.id;
  code := created.invite_code;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.join_public_group(g);
  execute 'reset role';

  insert into t_check (name, ok, detail)
  values ('fixtures: a 4-page group with two members',
          (select count(*) from public.group_members m
            where m.group_id = g and not m.is_banned) = 2,
          'members=2');

  -- The group must exist on the finalized days (finalize ignores days before
  -- the group was created).
  update public.groups
    set created_at = now() - interval '30 days',
        khatmah_started_at = now() - interval '30 days'
    where id = g;

  -- ===== 1. Ten pages or fewer: one heads-up ============================
  update public.groups set current_group_page = 596 where id = g;
  -- `due_start_page`/`due_end_page` are the group's own issued portion, and
  -- they are what the day advances by (the day-advance rework): a group parked
  -- at 596 with 4 a day was issued 597–600 that day. `start_page`/`end_page`
  -- stay what the member actually read.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page
  )
  values (g, ub, d1, 1, 4, 597, 600)
  returning id into aid;
  -- The real path: a completion row drives the assignment and the points.
  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server
  )
  values (
    aid, ub, 'p6-test-d1-0001',
    (d1 + time '10:00') at time zone 'Asia/Damascus'
  );
  perform public.finalize_group_day(g, d1);

  select current_group_page into ptr from public.groups where id = g;
  select count(*) into x from public.notifications_log
    where group_id = g and type = 'khatmah_approaching';
  select count(*) into y from public.khatmahs where group_id = g;
  insert into t_check (name, ok, detail)
  values ('1.1 four pages left: one notice each, nothing archived yet',
          ptr = 600 and x = 2 and y = 0,
          'pointer=' || ptr || ' notices=' || x || ' archived=' || y);

  -- Re-finalizing the same day must not send it again.
  perform public.finalize_group_day(g, d1);
  select count(*) into x from public.notifications_log
    where group_id = g and type = 'khatmah_approaching';
  insert into t_check (name, ok, detail)
  values ('1.2 the same day run twice does not repeat the notice', x = 2,
          'notices=' || x);

  -- ===== 2. The khatmah closes and is archived ==========================
  update public.group_members set personal_page_pointer = 604
    where group_id = g and user_id = ub;
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page
  )
  values (g, ub, d2, 1, 4, 601, 604)
  returning id into aid;
  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server
  )
  values (
    aid, ub, 'p6-test-d2-0001',
    (d2 + time '10:00') at time zone 'Asia/Damascus'
  );
  perform public.finalize_group_day(g, d2);

  select current_group_page into ptr from public.groups where id = g;
  select number, member_count, certificate into x, y, cert
  from public.khatmahs where group_id = g;
  insert into t_check (name, ok, detail)
  values ('2.1 the last page archives the khatmah with its members',
          ptr = 604 and x = 1 and y = 1
            and cert ->> 'group' = 'مج-الختمة'
            and (cert ->> 'started_day') is not null
            and jsonb_array_length(cert -> 'members') = 1
            and (cert -> 'members' -> 0 ->> 'name') = 'بشار'
            and (cert -> 'members' -> 0 ->> 'pages_read')::int = 8,
          'pointer=' || ptr || ' number=' || coalesce(x::text, '-')
            || ' members=' || coalesce(y::text, '-')
            || ' cert=' || coalesce(cert ->> 'group', '-')
            || ' read=' || coalesce(cert -> 'members' -> 0 ->> 'pages_read', '-'));

  select count(*) into x from public.notifications_log
    where group_id = g and type = 'khatmah_finished';
  insert into t_check (name, ok, detail)
  values ('2.2 every member is told the khatmah finished', x = 2,
          'notices=' || x);

  -- ===== 3. Who may read the archive ====================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select count(*) into x from public.group_khatmahs(g);
  execute 'reset role';
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.group_khatmahs(g);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 a member reads it, a stranger does not',
          x = 1 and raised = 'not_member',
          'member_rows=' || x || ' stranger=' || coalesce(raised, '-'));

  -- ===== 4. Only the admin restarts, and only after finishing ===========
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  begin
    created := public.restart_khatmah(g);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.1 a member cannot restart the khatmah',
          raised = 'not_admin', coalesce(raised, '-'));

  -- ===== 5. Restarting goes back to page 1 for everyone =================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  created := public.restart_khatmah(g);
  execute 'reset role';
  select count(*) into x from public.group_members m
    where m.group_id = g and m.personal_page_pointer <> 0;
  select count(*) into y from public.khatmahs where group_id = g;
  insert into t_check (name, ok, detail)
  values ('5.1 restart: page 1, khatmah 2, and the archive kept',
          created.current_group_page = 0 and created.khatmah_number = 2
            and x = 0 and y = 1,
          'page=' || created.current_group_page
            || ' number=' || created.khatmah_number
            || ' non_zero_pointers=' || x || ' archive=' || y);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  begin
    created := public.restart_khatmah(g);
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.2 restarting an unfinished khatmah is refused',
          raised = 'khatmah_not_finished', coalesce(raised, '-'));

  select not has_function_privilege(
           'authenticated', 'public.settle_khatmah(uuid,date)', 'EXECUTE'
         ) into priv;
  insert into t_check (name, ok, detail)
  values ('5.3 the closing helper stays server-side', priv,
          'client_can_execute=' || not priv);

  -- ===== Cleanup ========================================================
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;