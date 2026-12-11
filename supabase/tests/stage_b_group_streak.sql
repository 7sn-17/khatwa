-- Stage B — the group streak's home (`groups.group_streak`).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/stage_b_group_streak.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true.
--
-- The decided outcomes (succeeded / froze / broken) are written directly here:
-- *which* outcome a day gets from the members' behaviour is `finalize_group_day`
-- and is pinned by `phase_1_core_mvp.sql`. What this suite pins is everything
-- from those outcomes onwards — the counter arithmetic (a freeze neither raises
-- nor breaks, a break zeroes it, only days after the break count), that a member
-- joining after the last recompute still reads the real number, and that the
-- value has exactly one home. It removes everything it made.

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
  gnew uuid := gen_random_uuid();
  gs uuid := gen_random_uuid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  n int;
  seen int;
  cols text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-streak-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-streak-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-streak-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"جمال"}', now(), now());

  -- ---------------------------------------------------------------------
  -- A brand-new group with no history: the honest answer is a real 0,
  -- not "unknown" — nothing has succeeded yet.
  -- ---------------------------------------------------------------------
  insert into public.groups
    (id, name, type, invite_code, pages_per_day, admin_id)
  values
    (gnew, 'SB new', 'private', lpad((random() * 899999 + 100000)::int::text,
     6, '0'), 1, ua);

  insert into public.group_members (group_id, user_id, role)
  values (gnew, ua, 'admin');

  insert into public.streaks (user_id, group_id) values (ua, gnew);

  select group_streak into n from public.groups where id = gnew;
  insert into t_check (name, ok, detail)
  values ('new group: a real 0, not a guess', n = 0, 'streak=' || n);

  -- ---------------------------------------------------------------------
  -- Three successful days.
  -- ---------------------------------------------------------------------
  insert into public.groups
    (id, name, type, invite_code, pages_per_day, admin_id)
  values
    (gs, 'SB streak', 'private', lpad((random() * 899999 + 100000)::int::text,
     6, '0'), 1, ua);

  insert into public.group_members (group_id, user_id, role)
  values (gs, ua, 'admin'), (gs, ub, 'member');

  insert into public.streaks (user_id, group_id) values (ua, gs), (ub, gs);

  insert into public.group_day_results
    (group_id, day, member_count, missed_count, succeeded)
  values
    (gs, today - 10, 2, 0, true),
    (gs, today - 9, 2, 0, true),
    (gs, today - 8, 2, 0, true);

  perform public.recompute_streaks(gs);

  select group_streak into n from public.groups where id = gs;
  insert into t_check (name, ok, detail)
  values ('three successful days: the streak is 3', n = 3, 'streak=' || n);

  -- ---------------------------------------------------------------------
  -- A freeze day: one person missed, and not the second day running.
  -- The streak neither rises nor breaks (PRD 8.2).
  -- ---------------------------------------------------------------------
  insert into public.group_day_results
    (group_id, day, member_count, missed_count, succeeded, froze)
  values (gs, today - 7, 2, 1, false, true);

  perform public.recompute_streaks(gs);

  select group_streak into n from public.groups where id = gs;
  insert into t_check (name, ok, detail)
  values ('a frozen day does not raise the streak', n = 3, 'streak=' || n);

  -- ---------------------------------------------------------------------
  -- A break: the same person twice in a row, so the day is broken.
  -- ---------------------------------------------------------------------
  insert into public.group_day_results
    (group_id, day, member_count, missed_count, succeeded, broken)
  values (gs, today - 6, 2, 2, false, true);

  perform public.recompute_streaks(gs);

  select group_streak into n from public.groups where id = gs;
  insert into t_check (name, ok, detail)
  values ('a break returns the streak to 0', n = 0, 'streak=' || n);

  -- Two successful days after the break: only those count.
  insert into public.group_day_results
    (group_id, day, member_count, missed_count, succeeded)
  values
    (gs, today - 5, 2, 0, true),
    (gs, today - 4, 2, 0, true);

  perform public.recompute_streaks(gs);

  select group_streak into n from public.groups where id = gs;
  insert into t_check (name, ok, detail)
  values ('only days after the break count', n = 2, 'streak=' || n);

  -- ---------------------------------------------------------------------
  -- The case the old per-member copy got wrong: a member who joins AFTER
  -- the last recompute has an empty personal row. The group's number must
  -- read the same for them as for everyone else.
  -- ---------------------------------------------------------------------
  insert into public.group_members (group_id, user_id, role)
  values (gs, uc, 'member');

  insert into public.streaks (user_id, group_id) values (uc, gs);

  -- `group_day_view` is SECURITY DEFINER with a membership guard, so it is read
  -- as a member of the group, exactly as the app reads it. A privileged caller
  -- with no JWT identity sees nothing, which is the point of the guard.
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';

  select coalesce(max(v.group_streak), -1) into seen
  from public.group_day_view(gs) v;

  select v.group_streak into n
  from public.group_day_view(gs) v where v.user_id = uc;

  execute 'reset role';

  insert into t_check (name, ok, detail)
  values ('a member joining later reads the real streak', seen = 2,
          'group_day_view=' || seen);

  insert into t_check (name, ok, detail)
  values ('the new member is not shown a stale 0', n = 2,
          'new member=' || n);

  select group_streak into n from public.groups where id = gs;
  insert into t_check (name, ok, detail)
  values ('the card and the group screen read one number', n = seen,
          'groups=' || n || ' view=' || seen);

  -- ---------------------------------------------------------------------
  -- One home for the value.
  -- ---------------------------------------------------------------------
  select string_agg(c.column_name, ',') into cols
  from information_schema.columns c
  where c.table_schema = 'public' and c.table_name = 'streaks'
    and c.column_name = 'group_streak';

  insert into t_check (name, ok, detail)
  values ('streaks no longer copies the group streak', cols is null,
          'streaks.group_streak=' || coalesce(cols, 'absent'));

  select string_agg(c.column_name, ',') into cols
  from information_schema.columns c
  where c.table_schema = 'public' and c.table_name = 'groups'
    and c.column_name = 'group_streak';

  insert into t_check (name, ok, detail)
  values ('the group row owns it', cols = 'group_streak',
          'groups.group_streak=' || coalesce(cols, 'absent'));

  -- ---------------------------------------------------------------------
  -- Clean up everything this test made.
  -- ---------------------------------------------------------------------
  delete from public.groups where id in (gnew, gs);
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, name, ok, detail from t_check order by n;