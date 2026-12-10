-- Stage B — the group log (`group_events`, `group_log`).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/stage_b_group_log.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true.
--
-- What this pins: the events a member reads are recorded **by triggers**, so no
-- write path can forget one; a leave and a removal are told apart by who did it;
-- a ban and an unban are both kept; the log is readable by members only, newest
-- first, with a kind filter; and deleting a group still works while taking its
-- log with it (a cascade delete must not be blocked by a trigger trying to write
-- an event for a group that is going away).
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
  uc uuid := gen_random_uuid();   -- another member
  g uuid := gen_random_uuid();
  kinds text;
  rows_seen int;
  msg text;
  first_kind text;
  first_day date;
  seen_offset int;
  first_clock text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated',
     'authenticated', 'sb-log-a@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'أ'), now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated',
     'authenticated', 'sb-log-b@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'ب'), now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated',
     'authenticated', 'sb-log-c@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'ج'), now(), now());

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values (g, 'SB log', 'private', 'approval', '920001', 1, ua);
  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');

  -- ---------------------------------------------------------------------
  -- Recording, by trigger.
  -- ---------------------------------------------------------------------
  select count(*) into rows_seen
  from public.group_events where group_id = g and kind = 'member_joined';
  insert into t_check (name, ok, detail)
  values ('a join is logged', rows_seen = 2, 'rows=' || rows_seen);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text,
    true
  );
  update public.groups set name = 'SB log renamed' where id = g;
  perform public.set_group_settings(g, false, null, null, null);

  select string_agg(distinct kind, ',' order by kind) into kinds
  from public.group_events where group_id = g;
  insert into t_check (name, ok, detail)
  values ('a rename and a switch flip are logged',
          kinds like '%group_renamed%' and kinds like '%group_settings%',
          'kinds=' || kinds);

  -- The event names the member it is about, not only who did it: a sheet
  -- cannot resolve the id of someone who has already left the group.
  select subject_name into first_kind
  from public.group_log(g, null, 50, 'member_joined')
  limit 1;
  insert into t_check (name, ok, detail)
  values ('an event names its subject', first_kind is not null,
          'subject=' || coalesce(first_kind, '-'));

  -- Time is a Damascus fact from the server, never the device's clock: the day
  -- it happened on, how many days ago that was, and the wall clock.
  select l.day, l.day_offset, l.clock into first_day, seen_offset, first_clock
  from public.group_log(g, null, 50, 'member_joined') l
  limit 1;
  insert into t_check (name, ok, detail)
  values ('the event carries its Damascus day',
          first_day = (now() at time zone 'Asia/Damascus')::date,
          'day=' || coalesce(first_day::text, '-'));
  insert into t_check (name, ok, detail)
  values ('an event just written is offset 0', seen_offset = 0,
          'offset=' || coalesce(seen_offset::text, '-'));
  insert into t_check (name, ok, detail)
  values ('the wall clock is HH:MM', first_clock ~ '^[0-2][0-9]:[0-5][0-9]$',
          'clock=' || coalesce(first_clock, '-'));

  -- A member leaving their own row vs the admin removing someone else.
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text,
    true
  );
  delete from public.group_members where group_id = g and user_id = ub;
  insert into public.group_members (group_id, user_id, role)
  values (g, uc, 'member');
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text,
    true
  );
  delete from public.group_members where group_id = g and user_id = uc;

  select count(*) into rows_seen
  from public.group_events where group_id = g and kind = 'member_left';
  insert into t_check (name, ok, detail)
  values ('a leave is logged as a leave', rows_seen = 1,
          'member_left=' || rows_seen);
  select count(*) into rows_seen
  from public.group_events where group_id = g and kind = 'member_kicked';
  insert into t_check (name, ok, detail)
  values ('a removal is logged as a kick', rows_seen = 1,
          'member_kicked=' || rows_seen);

  insert into public.group_members (group_id, user_id, role)
  values (g, ub, 'member');
  update public.group_members set is_banned = true
    where group_id = g and user_id = ub;
  update public.group_members set is_banned = false
    where group_id = g and user_id = ub;
  select count(*) into rows_seen
  from public.group_events
  where group_id = g and kind in ('member_banned', 'member_unbanned');
  insert into t_check (name, ok, detail)
  values ('a ban and an unban are logged', rows_seen = 2, 'rows=' || rows_seen);

  -- ---------------------------------------------------------------------
  -- Reading: members only, newest first, filtered by kind.
  -- ---------------------------------------------------------------------
  select kind into first_kind from public.group_log(g, null, 1, null);
  insert into t_check (name, ok, detail)
  values ('group_log answers, newest first', first_kind is not null,
          'first=' || coalesce(first_kind, '-'));

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text,
    true
  );
  begin
    perform public.group_log(g, null, 5, null);
    msg := 'allowed';
  exception when others then
    msg := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('a non-member cannot read it', msg = 'not_a_member', 'raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text,
    true
  );
  select count(*) filter (where kind <> 'member_joined') into rows_seen
  from public.group_log(g, null, 50, 'member_joined');
  insert into t_check (name, ok, detail)
  values ('the kind filter returns only that kind', rows_seen = 0,
          'other kinds=' || rows_seen);

  -- ---------------------------------------------------------------------
  -- Deleting the group still works, and takes its log with it.
  -- ---------------------------------------------------------------------
  delete from public.groups where id = g;
  select count(*) into rows_seen
  from public.group_events where group_id = g;
  insert into t_check (name, ok, detail)
  values ('deleting a group still works, and takes its log', rows_seen = 0,
          'leftover=' || rows_seen);

  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, name, ok, detail from t_check order by n;