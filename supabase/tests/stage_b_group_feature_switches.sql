-- Stage B — the per-group feature switches (PRD §6.4).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/stage_b_group_feature_switches.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true.
--
-- What this pins: every group starts with every feature on; only the group's
-- admin can flip a switch; and a switch that is off is refused **on the server**
-- for the write the feature would have produced — a bid, an encouragement
-- notification, a freeze used on that group — so turning a feature off really
-- stops it instead of only hiding it. Completing or cancelling a bid placed
-- earlier is never stranded.
--
-- It removes everything it makes.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the admin
  ub uuid := gen_random_uuid();   -- a member
  g uuid := gen_random_uuid();
  a uuid;
  fz uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  flags text;
  msg text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated',
     'authenticated', 'sb-switch-a@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'أ'), now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated',
     'authenticated', 'sb-switch-b@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'ب'), now(), now());

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values (g, 'SB switches', 'private', 'approval', '910001', 1, ua);
  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');
  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g, ub, today, 2, 2)
  returning id into a;

  -- ---------------------------------------------------------------------
  -- Defaults: every group keeps every feature, so nothing changes for a
  -- group that never opens the settings.
  -- ---------------------------------------------------------------------
  select concat_ws(
    ',', encourage_on, bidding_on, freeze_on, ranking_on
  ) into flags
  from public.groups where id = g;
  insert into t_check (name, ok, detail)
  values ('a new group has every feature on', flags = 't,t,t,t', 'flags=' || flags);

  -- ---------------------------------------------------------------------
  -- Only the admin may flip them.
  -- ---------------------------------------------------------------------
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text,
    true
  );
  begin
    perform public.set_group_settings(g, false, false, false, false);
    msg := 'allowed';
  exception when others then
    msg := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('a member cannot flip them', msg = 'not_admin', 'raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text,
    true
  );
  perform public.set_group_settings(g, false, false, false, false);
  select concat_ws(
    ',', encourage_on, bidding_on, freeze_on, ranking_on
  ) into flags
  from public.groups where id = g;
  insert into t_check (name, ok, detail)
  values ('the admin can', flags = 'f,f,f,f', 'flags=' || flags);

  -- ---------------------------------------------------------------------
  -- Off really stops it: the write the feature would have made is refused.
  -- ---------------------------------------------------------------------
  begin
    insert into public.bids (
      assignment_id, user_id, group_id, day, extra_pages,
      bid_start_page, bid_end_page
    )
    values (a, ub, g, today, 1, 3, 3);
    msg := 'allowed';
  exception when others then
    msg := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('a bid while bidding is off', msg = 'bidding_off', 'raised=' || msg);

  begin
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day
    )
    values (ub, g, 'nudge', 'sb-switch-' || ua || '-' || ub, today);
    msg := 'allowed';
  exception when others then
    msg := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('an encouragement while it is off', msg = 'encourage_off',
          'raised=' || msg);

  insert into public.freezes (user_id, period, purchased_on, status)
  values (ub, date_trunc('month', today)::date, today, 'active')
  returning id into fz;
  begin
    update public.freezes
      set status = 'used', group_id = g, used_on = today, used_at = now()
      where id = fz;
    msg := 'allowed';
  exception when others then
    msg := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('using a freeze while it is off', msg = 'freeze_off',
          'raised=' || msg);

  -- A bid placed before the switch was turned off is never stranded: closing it
  -- is not "bidding", so it stays allowed.
  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status
  )
  values (a, ub, g, today, 1, 3, 3, 'completed');
  insert into t_check (name, ok, detail)
  values ('a bid placed earlier is never stranded', true, 'completed bid inserted');

  -- ---------------------------------------------------------------------
  -- Turning them back on lets the same writes through again.
  -- ---------------------------------------------------------------------
  perform public.set_group_settings(g, true, true, true, true);
  begin
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day
    )
    values (ub, g, 'nudge', 'sb-switch-2-' || ua || '-' || ub, today);
    update public.freezes
      set status = 'used', group_id = g, used_on = today, used_at = now()
      where id = fz;
    msg := 'allowed';
  exception when others then
    msg := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('switched back on, the same writes pass', msg = 'allowed',
          'raised=' || msg);

  -- ---------------------------------------------------------------------
  -- Clean up everything this test made.
  -- ---------------------------------------------------------------------
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail from t_check order by n;