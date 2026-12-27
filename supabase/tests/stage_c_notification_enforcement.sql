-- Stage C — the switches are enforced on every path, and «شجّعه» has limits.
--
-- Two things are proven here, and both are proven by driving the real functions
-- rather than by reading them:
--
--   * a member who turned a switch off receives NOTHING of that kind, whichever
--     path queues it — a friend finishing, a bid, the leaderboard, a freeze, the
--     khatmah — while the other members still receive theirs (so the path really
--     ran);
--   * the encouragement rules: a muted recipient, the same sender twice, and a
--     sixth nudge to the same recipient are each refused by their own name, and
--     the roster says which members can be encouraged.
--
-- Expect: `ok = true` on every row.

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
  uf uuid := gen_random_uuid();
  ug uuid := gen_random_uuid();
  g1 uuid;                       -- the encouragement rules
  g2 uuid;                       -- the bulk enqueue paths
  today date := (now() at time zone 'Asia/Damascus')::date;
  a_ua uuid;
  a_ub uuid;
  a_uc uuid;
  refused text;
  muted_rows integer;
  kept integer;
  bulk_rows integer;
  n integer;
  can boolean;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select u, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sc-enf-' || left(u::text, 8) || '@khatwa.test',
         'x', now(), now(), '{"provider":"google"}',
         jsonb_build_object('full_name', 'عضو ' || left(u::text, 4)), now(), now()
  from unnest(array[ua, ub, uc, ud, ue, uf, ug]) as t(u);

  -- ============ group 1: the encouragement rules ========================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select g.id into g1 from public.create_group('مجموعة التشجيع', 2) g;
  insert into public.group_members (group_id, user_id, role)
  values (g1, ub, 'member'), (g1, uc, 'member'), (g1, ud, 'member'),
         (g1, ue, 'member'), (g1, uf, 'member'), (g1, ug, 'member');

  -- ub does not want to be encouraged.
  insert into public.notification_prefs (user_id, kind, enabled)
  values (ub, 'encouragement', false);

  -- ---- a muted recipient is refused, and nothing is queued ------------
  begin
    perform public.nudge_member(g1, ub);
    refused := 'ALLOWED';
  exception when others then refused := sqlerrm; end;
  select count(*) into muted_rows from public.notifications_log
   where type = 'nudge' and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('a muted member is refused and nothing is queued',
          refused = 'recipient_muted' and muted_rows = 0,
          'error=' || refused || ' rows=' || muted_rows);

  -- ---- the same sender cannot encourage twice --------------------------
  perform public.nudge_member(g1, uc);
  begin
    perform public.nudge_member(g1, uc);
    refused := 'ALLOWED';
  exception when others then refused := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('the same sender cannot encourage the same member twice',
          refused = 'already_nudged_today', 'error=' || refused);

  -- ---- five a day is the ceiling, the sixth is refused -----------------
  for n in 0..3 loop
    perform set_config('request.jwt.claims',
      json_build_object(
        'sub', (array[ub, ud, ue, uf])[n + 1], 'role', 'authenticated'
      )::text, true);
    perform public.nudge_member(g1, uc);
  end loop;
  select count(*) into kept from public.notifications_log
   where type = 'nudge' and user_id = uc;
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  begin
    perform public.nudge_member(g1, uc);
    refused := 'ALLOWED';
  exception when others then refused := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('a sixth encouragement in a day is refused',
          kept = 5 and refused = 'recipient_daily_limit',
          'received=' || kept || ' sixth=' || refused);

  -- ---- the roster says who can be encouraged ---------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select v.can_nudge into can from public.group_day_view(g1) v
   where v.user_id = ub;
  select count(*) into n from public.group_day_view(g1) v
   where v.can_nudge;
  insert into t_check (name, ok, detail)
  values ('the roster marks the muted member as not encourageable',
          can = false and n = 6, 'muted=' || can || ' can=' || n || '/7');

  -- ---- turning it back on lets the nudge through -----------------------
  insert into public.notification_prefs (user_id, kind, enabled)
  values (ub, 'encouragement', true)
  on conflict (user_id, kind) do update set enabled = true;
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.nudge_member(g1, ub);
  select count(*) into muted_rows from public.notifications_log
   where type = 'nudge' and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('once the switch is back on the nudge lands',
          muted_rows = 1, 'rows=' || muted_rows);

  -- ============ group 2: every bulk path honours the switch =============
  -- One group per member: the first fixture's memberships are cleared before
  -- the second fixture joins the same users to g2.
  delete from public.group_members where group_id = g1;
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select g.id into g2 from public.create_group('مجموعة الإشعارات العامة', 2) g;
  insert into public.group_members (group_id, user_id, role)
  values (g2, ub, 'member'), (g2, uc, 'member');

  -- ub wants none of it; every switchable kind is off.
  insert into public.notification_prefs (user_id, kind, enabled)
  select ub, k.kind, false
  from unnest(array[
    'encouragement', 'bidding', 'friend_finished', 'khatmah', 'streak'
  ]) as k(kind)
  on conflict (user_id, kind) do update set enabled = false;

  -- Give the group a near-complete khatmah so the heads-up has something to do.
  update public.groups
    set current_group_page = 600, khatmah_number = 1, status = 'active'
    where id = g2;

  -- `create_group` already distributed the creator's own assignment for today.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  values
    (g2, ub, today, 1, 2, 'pending'),
    (g2, uc, today, 1, 2, 'pending');
  select id into a_ua from public.daily_assignments
   where group_id = g2 and user_id = ua and assignment_date = today;
  select id into a_ub from public.daily_assignments
   where group_id = g2 and user_id = ub and assignment_date = today;
  select id into a_uc from public.daily_assignments
   where group_id = g2 and user_id = uc and assignment_date = today;

  -- 1. a friend finished their wird (the completion trigger queues it).
  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server
  )
  values (a_uc, uc, 'sc-enf-1', (today + time '10:00') at time zone 'Asia/Damascus');

  -- 2. a friend placed a bid.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.place_bid(a_ua, 3);

  -- 3-5. the leaderboard, the freeze and the khatmah heads-up all ride the
  -- night's finalize (ub's own assignment is left pending, which makes the
  -- group freeze rather than break).
  perform public.finalize_group_day(g2, today);

  select count(*) into bulk_rows from public.notifications_log
   where user_id = ub and group_id = g2
     and type in ('friend_finished', 'friend_bid', 'winner', 'group_frozen',
                  'khatmah_approaching', 'khatmah_finished', 'nudge');
  insert into t_check (name, ok, detail)
  values ('the member with every switch off received nothing at all',
          bulk_rows = 0, 'rows=' || bulk_rows);

  select count(*) into kept from public.notifications_log
   where user_id = uc and group_id = g2
     and type in ('friend_bid', 'winner', 'khatmah_approaching');
  insert into t_check (name, ok, detail)
  values ('the other members still received theirs, so the paths ran',
          kept >= 3, 'received=' || kept);

  select count(*) into n from public.notifications_log
   where user_id = ua and group_id = g2 and type = 'friend_finished';
  select count(*) into bulk_rows from public.notifications_log
   where user_id = ub and group_id = g2 and type = 'friend_finished';
  insert into t_check (name, ok, detail)
  values ('a friend finishing reaches everyone except the muted member',
          n = 1 and bulk_rows = 0,
          'ua=' || n || ' ub=' || bulk_rows);

  -- ============ the predicates cannot silently disappear ================
  select count(*) into n
  from (values
    ('finalize_group_day', 'winner'),
    ('finalize_group_day', 'group_frozen'),
    ('settle_khatmah', 'khatmah_finished'),
    ('settle_khatmah', 'khatmah_approaching'),
    ('enqueue_friend_finished', 'friend_finished'),
    ('place_bid', 'friend_bid')
  ) as f(fn, kind)
  where exists (
    select 1 from pg_proc p
    join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public' and p.proname = f.fn
      and pg_get_functiondef(p.oid) like
        '%notification_allowed(m.user_id, ''' || f.kind || ''')%'
  );
  insert into t_check (name, ok, detail)
  values ('all six bulk predicates are present in the live functions',
          n = 6, 'found=' || n || '/6');

  -- ============ cleanup =================================================
  delete from public.notifications_log where user_id in (ua, ub, uc, ud, ue, uf, ug);
  delete from public.bids where group_id in (g1, g2);
  delete from public.completions where assignment_id in (a_ua, a_ub, a_uc);
  delete from public.daily_assignments where group_id in (g1, g2);
  delete from public.group_members where group_id in (g1, g2);
  delete from public.groups where id in (g1, g2);
  delete from public.notification_prefs
   where user_id in (ua, ub, uc, ud, ue, uf, ug);
  delete from public.streaks where user_id in (ua, ub, uc, ud, ue, uf, ug);
  delete from auth.users
   where id in (ua, ub, uc, ud, ue, uf, ug);
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (
            select 1 from public.profiles
            where id in (ua, ub, uc, ud, ue, uf, ug)
          ),
          'users gone');
end;
$test$;

select n, name, ok, detail from t_check order by n;
