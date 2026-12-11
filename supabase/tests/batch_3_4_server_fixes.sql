-- Batch 3/4 server fixes — proven live.
--
-- Run as one script in the SQL editor / through MCP. It builds one scratch
-- group, exercises the real RPCs, asserts, and cleans up.
--
-- What it proves:
--   * `place_bid` accepts a bid placed **after** the day's wird is finished
--     (bidding is extra reading, not a reservation made before finishing),
--     while still refusing an assignment that is not the caller's and while
--     `complete_bid` keeps its own `finish_wird_first` guard;
--   * `group_day_view` answers `can_nudge` again, and it is the recipient's
--     real switch — true by default, false once they turn «التشجيعات» off;
--   * `enqueue_wird_notifications` tells only members who still owe the day:
--     a member who already finished gets no wird row;
--   * the prune the dispatcher runs marks a pending wird row skipped once its
--     member finishes, and the dispatcher's own source shows the second prune
--     sitting **after** the enqueues — the two halves of the late-catch-up fix.
--
-- The dispatcher itself is deliberately **not** run here: it distributes the
-- day and enqueues for every real group, which must never happen outside the
-- 06:00 job. Its structure is asserted from `pg_proc` instead, the same way
-- `stage_c_notification_enforcement.sql` asserts its predicates.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();          -- owner
  ub uuid := gen_random_uuid();          -- member
  g uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  a_a uuid;                              -- ua's assignment (finished)
  a_b uuid;                              -- ub's assignment (pending)
  b public.bids;
  cnt int;
  cn boolean;
  ok_struct boolean;
  ok_filter boolean;
  msg text;
  late timestamptz := ((current_date + time '09:00') at time zone 'Asia/Damascus');
begin
  -- -----------------------------------------------------------------------
  -- Fixtures
  -- -----------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    last_sign_in_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-b34-a@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'أ'), now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-b34-b@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'ب'), now(), now());

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select (public.create_group('مجموعة الفحص', 3, 'private')).id into g;

  -- Phase 5b made approval the default for a private group; this test needs the
  -- instant code path, where a join makes the member at once and hands them
  -- today's wird. Pin it, exactly like the other suites.
  update public.groups set join_policy = 'code' where id = g;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  perform public.join_group_by_code(
    (select invite_code from public.groups where id = g));

  select id into a_a from public.daily_assignments
  where group_id = g and user_id = ua and assignment_date = today;
  select id into a_b from public.daily_assignments
  where group_id = g and user_id = ub and assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('fixtures: both members have today''s wird',
          a_a is not null and a_b is not null,
          'a=' || coalesce(a_a::text, 'null') || ' b=' ||
          coalesce(a_b::text, 'null'));

  -- -----------------------------------------------------------------------
  -- 1. A bid can be placed *after* the wird is finished
  -- -----------------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.complete_wird(a_a, 'b34-finished-key-aaaaaaaa');

  select a.status into msg from public.daily_assignments a where a.id = a_a;
  insert into t_check (name, ok, detail)
  values ('the owner''s wird is really finished first',
          msg = 'completed', 'status=' || coalesce(msg, 'null'));

  select * into b from public.place_bid(a_a, 4);
  insert into t_check (name, ok, detail)
  values ('place_bid accepts a bid after the wird is finished',
          b.id is not null and b.status = 'active',
          'status=' || coalesce(b.status, 'null'));
  insert into t_check (name, ok, detail)
  values ('the bid starts right after the day''s portion',
          b.bid_start_page = (select end_page + 1 from public.daily_assignments
                              where id = a_a),
          'start=' || coalesce(b.bid_start_page::text, 'null'));

  -- It is still refused on someone else's assignment.
  begin
    perform public.place_bid(a_b, 2);
    insert into t_check (name, ok, detail)
    values ('place_bid still refuses someone else''s assignment', false,
            'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('place_bid still refuses someone else''s assignment',
            msg = 'not_your_assignment', msg);
  end;

  -- And completing the bid still needs the wird first: ub has not finished.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  select * into b from public.place_bid(a_b, 2);
  begin
    perform public.complete_bid(b.id);
    insert into t_check (name, ok, detail)
    values ('complete_bid still requires the wird first', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('complete_bid still requires the wird first',
            msg = 'finish_wird_first', msg);
  end;

  -- -----------------------------------------------------------------------
  -- 2. group_day_view answers can_nudge from the recipient's own switch
  -- -----------------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select v.can_nudge into cn from public.group_day_view(g) v where v.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('can_nudge is true by default (a missing row means on)',
          cn is true, 'can_nudge=' || coalesce(cn::text, 'null'));

  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  perform public.set_notification_pref('encouragement', false);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select v.can_nudge into cn from public.group_day_view(g) v where v.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('can_nudge is false once the member mutes encouragement',
          cn is false, 'can_nudge=' || coalesce(cn::text, 'null'));

  -- -----------------------------------------------------------------------
  -- 3. The wird is only announced to members who still owe it
  -- -----------------------------------------------------------------------
  delete from public.notifications_log where group_id = g;
  select public.enqueue_wird_notifications(today) into cnt;
  insert into t_check (name, ok, detail)
  values ('the wird enqueue skips the finished member and keeps the other',
          cnt = 1, 'queued=' || cnt);

  select count(*) into cnt from public.notifications_log
  where group_id = g and type = 'wird' and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('the member who finished gets no wird row',
          cnt = 0, 'rows=' || cnt);

  select count(*) into cnt from public.notifications_log
  where group_id = g and type = 'wird' and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('the member who still owes the day gets their row',
          cnt = 1, 'rows=' || cnt);

  -- -----------------------------------------------------------------------
  -- 4. The two halves of the late-catch-up fix
  -- -----------------------------------------------------------------------
  -- Behaviour: a pending wird row whose member finishes is marked skipped by
  -- the prune the dispatcher runs.
  delete from public.notifications_log where group_id = g;
  insert into public.notifications_log
    (user_id, group_id, type, dedupe_key, day, data)
  values (ub, g, 'wird', 'b34-stale-wird', today,
          jsonb_build_object('start_page', 1, 'end_page', 3));
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  perform public.complete_wird(a_b, 'b34-finished-key-bbbbbbbb');
  perform public.prune_notifications(late);

  select n.status into msg from public.notifications_log n
  where n.dedupe_key = 'b34-stale-wird';
  insert into t_check (name, ok, detail)
  values ('the prune marks a stale wird row skipped once the member finishes',
          msg = 'skipped', 'status=' || coalesce(msg, 'null'));

  -- Structure: the dispatcher prunes a *second* time, after the enqueues, and
  -- the wordt enqueue only looks at assignments that are still pending. (The
  -- dispatcher itself is deliberately not run here: it distributes the day and
  -- enqueues for every real group, which must not happen outside the 06:00
  -- job.)
  select (select count(*) from regexp_matches(d.prosrc, 'prune_notifications', 'g')) >= 2
     and regexp_instr(d.prosrc, 'prune_notifications', 1, 2)
         > strpos(d.prosrc, 'enqueue_wird_notifications')
    into ok_struct
  from pg_proc d
  join pg_namespace ns on ns.oid = d.pronamespace
  where ns.nspname = 'public' and d.proname = 'dispatch_notifications';
  insert into t_check (name, ok, detail)
  values ('the dispatcher prunes after it enqueues, not only before',
          coalesce(ok_struct, false), 'source check');

  select d.prosrc like '%a.status = ''pending''%' into ok_filter
  from pg_proc d
  join pg_namespace ns on ns.oid = d.pronamespace
  where ns.nspname = 'public' and d.proname = 'enqueue_wird_notifications';
  insert into t_check (name, ok, detail)
  values ('the wordt enqueue only reaches assignments still pending',
          coalesce(ok_filter, false), 'source check');

  -- -----------------------------------------------------------------------
  -- Clean up
  -- -----------------------------------------------------------------------
  delete from public.notifications_log where group_id = g;
  delete from public.bids where group_id = g;
  delete from public.group_members where group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
  perform public.refresh_admin_stats();
end;
$test$;

select n, name, ok, detail from t_check order by n;
