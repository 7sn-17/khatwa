-- ============================================================================
-- Pre-launch audit (2026-12-12): the guarantees v1.0.0 depends on.
--
--   1. Concurrency  — the group cap under a row lock, and the discovery read
--                     agreeing with it.
--   2. Rollover     — whose clock decides the day, and the offline finish.
--   3. Tampering    — a member cannot bid, complete or score for a day or a row
--                     that is not theirs, nor write a private table directly.
--   4. RLS + admin  — read through the client's own role, not the owner's.
--
-- Its own fixtures only (its own users and groups, removed at the end); it never
-- reads or changes real data. Expect: 0 failing.
-- ============================================================================
create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();  -- owner of g, gp, g2
  ub uuid := gen_random_uuid();  -- member of g and gp
  uc uuid := gen_random_uuid();  -- third member of g / second of gp / in g2
  ux uuid := gen_random_uuid();  -- in no group at all
  ue uuid := gen_random_uuid();  -- owner of gp and g2 fixture
  uf uuid := gen_random_uuid();
  ug uuid := gen_random_uuid();
  u uuid;
  g uuid; gp uuid; g2 uuid;
  a uuid;        -- today's assignment (ub, g) — the one the bids attach to
  ay uuid;       -- yesterday's (ub, g) — the rollover checks
  apast uuid;    -- two days ago (ub, g) — a bid outside today
  aold uuid;     -- five days ago (ub, g) — the backdate check
  b uuid;        -- ub's bid on `a`
  def text;
  got jsonb;
  n int;
  seen int;
  st text;
  raised text;
  flag boolean;
  today date := (now() at time zone 'Asia/Damascus')::date;
  yday date := (now() at time zone 'Asia/Damascus')::date - 1;
begin
  -- ---- fixtures ----------------------------------------------------------
  foreach u in array array[ua, ub, uc, ux, ue, uf, ug] loop
    insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
      email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
      created_at, updated_at)
    values (u, '00000000-0000-0000-0000-000000000000', 'authenticated',
      'authenticated', 'sb-audit-' || u || '@khatwa.test', 'x', now(), now(),
      jsonb_build_object('provider', 'google'),
      jsonb_build_object('full_name', 'عضو'), now(), now());
    insert into public.profiles (id, display_name) values (u, 'عضو')
      on conflict (id) do update set display_name = excluded.display_name;
  end loop;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);

  select (public.create_group('تدقيق-١', 5, 'private')).id into g;

  gp := gen_random_uuid();
  g2 := gen_random_uuid();
  insert into public.groups (
    id, name, type, join_policy, invite_code, pages_per_day,
    max_members, admin_id, status
  )
  values
    (gp, 'تدقيق-عام', 'public', 'open', 'AUD1', 5, 3, ue, 'active'),
    (g2, 'تدقيق-٢', 'private', 'approval', 'AUD2', 5, 10, ue, 'active');
  insert into public.group_members (group_id, user_id, role) values
    (gp, ue, 'owner'), (gp, uf, 'member'), (gp, ug, 'member');

  update public.groups
    set join_policy = 'code', max_members = 2, bidding_on = true,
        encourage_on = true, freeze_on = true, ranking_on = true
    where id = g;

  -- g: just the owner, cap 2 — one slot left.
  -- gp: a public group at its cap (owner + uf + ug = 3).
  -- g2: the "other" group, for the RLS checks (ub is not in it).
  perform public.join_group_core(g2, uc);

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page,
     due_start_page, due_end_page, status)
  values
    (g, ub, today,     1, 5, 1, 5, 'pending'),
    (g, ub, yday,      1, 5, 1, 5, 'pending'),
    (g, ub, today - 2, 1, 5, 1, 5, 'pending'),
    (g, ub, today - 5, 1, 5, 1, 5, 'pending');
  select id into ay    from public.daily_assignments
   where group_id = g and user_id = ub and assignment_date = yday;
  select id into apast from public.daily_assignments
   where group_id = g and user_id = ub and assignment_date = today - 2;
  select id into aold  from public.daily_assignments
   where group_id = g and user_id = ub and assignment_date = today - 5;

  -- =======================================================================
  -- 1. Concurrency: the cap is decided under a lock on the group row
  -- =======================================================================
  select pg_get_functiondef(p.oid) into def
    from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'public' and p.proname = 'join_group_core';
  insert into t_check (name, ok, detail) values
    ('join_group_core locks the group row, so two joins cannot both pass',
     def like '%from public.groups%' and def like '%for update%',
     case when def like '%for update%' then 'select … for update'
          else 'NO ROW LOCK' end);

  raised := null;
  begin perform public.join_group_core(g, ub);
  exception when others then raised := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a join fills the last slot at the cap', raised is null,
     coalesce(raised, 'joined'));

  raised := null;
  begin perform public.join_group_core(g, uc);
  exception when others then raised := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('the join past max_members is refused (group_full)',
     coalesce(raised, '') like '%group_full%', coalesce(raised, 'accepted'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ux)::text, true);
  select count(*) into n from public.public_groups_list(50, 0)
   where id = gp and is_full;
  insert into t_check (name, ok, detail) values
    ('the discovery read reports the full public group as full', n = 1,
     'rows=' || n);

  raised := null;
  begin perform public.join_public_group(gp);
  exception when others then raised := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a discovery join into a full group is refused too',
     coalesce(raised, '') like '%group_full%', coalesce(raised, 'accepted'));

  update public.groups set max_members = 3 where id = g;
  raised := null;
  begin perform public.join_group_core(g, uc);
  exception when others then raised := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a raised cap makes the very next join succeed', raised is null,
     coalesce(raised, 'joined'));

  -- `join_group_core` above is what created today's row for ub, so it is only
  -- readable now (the earlier assignments were inserted by hand).
  select id into a from public.daily_assignments
   where group_id = g and user_id = ub and assignment_date = today;

  -- =======================================================================
  -- 2. Midnight rollover: the assignment's own day decides, not the phone
  -- =======================================================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  raised := null;
  begin
    perform public.complete_wird(ay, 'audit-key-00000001', now());
  exception when others then raised := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('finishing yesterday''s wird with the server''s clock is refused',
     coalesce(raised, '') like '%wrong_day%', coalesce(raised, 'accepted'));

  raised := null;
  begin
    perform public.complete_wird(
      ay, 'audit-key-00000002',
      (yday + time '23:50') at time zone 'Asia/Damascus');
  exception when others then raised := sqlerrm; end;
  select status into st from public.daily_assignments where id = ay;
  insert into t_check (name, ok, detail) values
    ('an offline finish claimed before midnight keeps its real day',
     raised is null and st = 'completed',
     'status=' || coalesce(st, '-') || ' raised=' || coalesce(raised, '-'));

  -- The anti-cheat check: a finish claimed for a day long past must not stick.
  raised := null;
  begin
    perform public.complete_wird(
      aold, 'audit-key-00000003',
      ((today - 5) + time '12:00') at time zone 'Asia/Damascus');
  exception when others then raised := sqlerrm; end;
  select status into st from public.daily_assignments where id = aold;
  insert into t_check (name, ok, detail) values
    ('a finish backdated to an old day is refused',
     coalesce(raised, '') like '%wrong_day%' and st <> 'completed',
     'status=' || coalesce(st, '-') || ' raised=' || coalesce(raised, '-'));

  -- A future claim is clamped to the server's now: it completes today, and the
  -- day's points were scored on the server clock (finished_at is never ahead).
  raised := null;
  begin
    perform public.complete_wird(
      a, 'audit-key-00000004',
      ((today + 1) + time '09:00') at time zone 'Asia/Damascus');
  exception when others then raised := sqlerrm; end;
  select status into st from public.daily_assignments where id = a;
  select count(*) into n from public.points_ledger
   where user_id = ub and group_id = g and day = today
     and finished_at <= now() + interval '1 minute';
  insert into t_check (name, ok, detail) values
    ('a future client time is clamped and never scores ahead',
     raised is null and st = 'completed' and n = 1,
     'status=' || coalesce(st, '-') || ' ledger_rows=' || n);

  -- =======================================================================
  -- 3. Tamper-resistance: a member writes only their own row, only today
  -- =======================================================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  raised := null; got := null;
  begin
    execute 'set local role authenticated';
    execute format('select to_jsonb(public.place_bid(%L, 3))', a) into got;
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('bidding on someone else''s assignment is refused',
     coalesce(raised, '') like '%not_your_assignment%',
     coalesce(raised, 'accepted'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  raised := null; got := null;
  begin
    execute 'set local role authenticated';
    execute format('select to_jsonb(public.place_bid(%L, 9999))', a) into got;
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a bid is clamped to the pages the khatmah still holds',
     raised is null and (got ->> 'extra_pages')::int = 599,
     'extra=' || coalesce(got ->> 'extra_pages', '-') ||
     ' raised=' || coalesce(raised, '-'));

  select id into b from public.bids where assignment_id = a;

  raised := null; got := null;
  begin
    execute 'set local role authenticated';
    execute format('select to_jsonb(public.place_bid(%L, 0))', a) into got;
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a bid of zero is clamped up to one page',
     raised is null and (got ->> 'extra_pages')::int = 1,
     'extra=' || coalesce(got ->> 'extra_pages', '-') ||
     ' raised=' || coalesce(raised, '-'));

  raised := null;
  begin
    execute 'set local role authenticated';
    execute format('select to_jsonb(public.place_bid(%L, 3))', apast);
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('bidding outside today is refused (not_today)',
     coalesce(raised, '') like '%not_today%', coalesce(raised, 'accepted'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  raised := null;
  begin
    execute 'set local role authenticated';
    execute format('select to_jsonb(public.cancel_bid(%L))', b);
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('cancelling someone else''s bid is refused',
     coalesce(raised, '') like '%not_your_bid%', coalesce(raised, 'accepted'));

  -- The private tables: no write path but the RPCs.
  raised := null;
  begin
    execute 'set local role authenticated';
    execute format(
      'insert into public.points_ledger '
      '(user_id, group_id, day, total_points, source) '
      'values (%L, %L, %L, 99999, %L)', ub, g, today, 'daily');
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a member cannot write the points ledger directly',
     coalesce(raised, '') like '%permission denied%',
     coalesce(raised, 'INSERTED'));

  raised := null;
  begin
    execute 'set local role authenticated';
    execute format(
      'insert into public.bids (assignment_id, user_id, group_id, day, extra_pages) '
      'values (%L, %L, %L, %L, 50)', a, ub, g, today);
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a member cannot insert a bid directly',
     coalesce(raised, '') like '%permission denied%',
     coalesce(raised, 'INSERTED'));

  raised := null;
  begin
    execute 'set local role authenticated';
    execute format(
      'insert into public.completions (assignment_id, user_id, idempotency_key) '
      'values (%L, %L, %L)', a, ub, 'audit-direct-0001');
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a member cannot insert a completion directly',
     coalesce(raised, '') like '%permission denied%',
     coalesce(raised, 'INSERTED'));

  raised := null;
  begin
    execute 'set local role authenticated';
    execute format(
      'update public.profiles set total_points_lifetime = 999999 where id = %L', ub);
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  select total_points_lifetime into n from public.profiles where id = ub;
  insert into t_check (name, ok, detail) values
    ('a member cannot raise their own lifetime points',
     n <> 999999,
     'points=' || n || ' raised=' || coalesce(raised, '-'));

  raised := null;
  begin
    execute 'set local role authenticated';
    execute format(
      'update public.profiles set is_app_admin = true where id = %L', ub);
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  select is_app_admin into flag from public.profiles where id = ub;
  insert into t_check (name, ok, detail) values
    ('a member cannot make themselves the app admin',
     flag = false,
     'is_app_admin=' || flag || ' raised=' || coalesce(raised, '-'));

  -- =======================================================================
  -- 4. RLS and the app-admin guard, through the client's own role
  -- =======================================================================
  raised := null;
  begin
    execute 'set local role anon';
    execute 'select count(*) from public.profiles' into seen;
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('anon cannot read profiles at all',
     coalesce(raised, '') like '%permission denied%',
     coalesce(raised, 'rows=' || seen));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select count(*) into seen from public.groups where id = g2;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a member cannot read another group''s row under RLS', seen = 0,
     'visible=' || seen);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ux)::text, true);
  execute 'set local role authenticated';
  execute format(
    'select count(*) from public.group_day_view(%L)', g) into seen;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a non-member reads no rows of a group''s day view', seen = 0,
     'rows=' || seen);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  raised := null;
  begin
    execute 'set local role authenticated';
    execute 'select public.admin_stats_get()';
    execute 'reset role';
  exception when others then raised := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a non-admin cannot call an app-admin RPC',
     coalesce(raised, '') like '%forbidden%', coalesce(raised, 'ACCEPTED'));

  execute 'set local role authenticated';
  execute 'select public.my_app_admin()' into flag;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the app-admin flag reads false for a normal member', flag = false,
     'flag=' || flag);

  -- ---- clean up (its own fixtures only) ----------------------------------
  delete from public.notifications_log where group_id in (g, gp, g2);
  delete from public.bids where group_id in (g, gp, g2);
  delete from public.completions where user_id in (ua, ub, uc, ux);
  delete from public.points_ledger where group_id in (g, gp, g2);
  delete from public.leaderboard_days where group_id in (g, gp, g2);
  delete from public.group_day_results where group_id in (g, gp, g2);
  delete from public.daily_assignments where group_id in (g, gp, g2);
  delete from public.streaks where group_id in (g, gp, g2);
  delete from public.group_events where group_id in (g, gp, g2);
  delete from public.warnings where group_id in (g, gp, g2);
  delete from public.announcements where group_id in (g, gp, g2);
  delete from public.reports where group_id in (g, gp, g2);
  delete from public.join_requests where group_id in (g, gp, g2);
  delete from public.member_limit_requests where group_id in (g, gp, g2);
  delete from public.freezes where group_id in (g, gp, g2);
  delete from public.khatmah_members
   where khatmah_id in (select id from public.khatmahs where group_id in (g, gp, g2));
  delete from public.khatmahs where group_id in (g, gp, g2);
  delete from public.notification_prefs
   where user_id in (ua, ub, uc, ux, ue, uf, ug);
  delete from public.device_tokens
   where user_id in (ua, ub, uc, ux, ue, uf, ug);
  delete from public.global_points_days
   where user_id in (ua, ub, uc, ux, ue, uf, ug);
  delete from public.global_totals
   where user_id in (ua, ub, uc, ux, ue, uf, ug);
  delete from public.user_ip_addresses
   where user_id in (ua, ub, uc, ux, ue, uf, ug);
  delete from public.code_attempts
   where user_id in (ua, ub, uc, ux, ue, uf, ug);
  delete from public.group_members where group_id in (g, gp, g2);
  delete from public.groups where id in (g, gp, g2);
  delete from public.profiles where id in (ua, ub, uc, ux, ue, uf, ug);
  delete from auth.users where id in (ua, ub, uc, ux, ue, uf, ug);
  perform public.refresh_admin_stats();
end;
$test$;

select n, name, ok, detail from t_check order by n;