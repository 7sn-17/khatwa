-- Stage C — only the first three finishers of a day are pushed.
--
-- The tail of "a friend finished their wird" is the biggest burst the app
-- produces: one row per other member, so a fifty-member group wrote forty-nine
-- pushes for one person's reading. This pins the rule that replaced it — the
-- day's first three finishers are pushed, the rest are delivered into the inbox
-- with `push_enabled = false` — and that every one of those rows still exists,
-- because a member who opens the app must still see that their friend finished.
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
  g uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  i integer;
  pushed integer;
  in_app integer;
  rows_n integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select u, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sc-cap-' || left(u::text, 8) || '@khatwa.test',
         'x', now(), now(), '{"provider":"google"}',
         jsonb_build_object('full_name', 'عضو ' || left(u::text, 4)), now(), now()
  from unnest(array[ua, ub, uc, ud, ue]) as t(u);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select gr.id into g from public.create_group('مجموعة الإتمام', 2) gr;
  insert into public.group_members (group_id, user_id, role)
  values (g, ub, 'member'), (g, uc, 'member'), (g, ud, 'member'),
         (g, ue, 'member');

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status
  )
  select g, u.user_id, today, 1, 2, 'pending'
  from public.group_members m, lateral (select m.user_id) as u
  where m.group_id = g
  -- create_group already handed the creator their own assignment for today.
  on conflict (group_id, user_id, assignment_date) do nothing;

  -- Everyone finishes, in a known order, one minute apart.

  for i in 1..5 loop
    insert into public.completions (
      assignment_id, user_id, idempotency_key, completed_at_server
    )
    select a.id, a.user_id, 'sc-cap-' || i,
           (today + (time '10:00') + ((i - 1) || ' minutes')::interval)
             at time zone 'Asia/Damascus'
    from public.daily_assignments a
    where a.group_id = g and a.user_id = (array[ua, ub, uc, ud, ue])[i];
  end loop;

  -- ---- every finisher was announced -------------------------------------
  select count(distinct n.data ->> 'name') into rows_n
  from public.notifications_log n
  where n.group_id = g and n.type = 'friend_finished';
  insert into t_check (name, ok, detail)
  values ('all five finishers were announced', rows_n = 5,
          'finishers announced=' || rows_n);

  -- ---- the first three were pushed --------------------------------------
  select count(distinct n.data ->> 'name') into pushed
  from public.notifications_log n
  where n.group_id = g and n.type = 'friend_finished' and n.push_enabled;
  insert into t_check (name, ok, detail)
  values ('exactly the first three finishers are pushed', pushed = 3,
          'pushed finishers=' || pushed);

  -- ---- the fourth and fifth are in-app only -----------------------------
  select count(distinct n.data ->> 'name') into in_app
  from public.notifications_log n
  where n.group_id = g and n.type = 'friend_finished' and not n.push_enabled;
  insert into t_check (name, ok, detail)
  values ('the fourth and fifth finishers are delivered in-app only',
          in_app = 2, 'in-app finishers=' || in_app);

  -- ---- and the rows really are one per other member ---------------------
  select count(*) into rows_n from public.notifications_log n
  where n.group_id = g and n.type = 'friend_finished';
  insert into t_check (name, ok, detail)
  values ('a finisher still reaches every other member', rows_n = 20,
          'rows=' || rows_n || '/20');

  -- ---- the third is pushed, the fourth is not ---------------------------
  select count(*) into rows_n from public.notifications_log n
  where n.group_id = g and n.type = 'friend_finished'
    and n.data ->> 'name' = (select p.display_name from public.profiles p
                             where p.id = uc)
    and n.push_enabled;
  insert into t_check (name, ok, detail)
  values ('the third finisher is still a push', rows_n = 4, 'rows=' || rows_n);

  select count(*) into rows_n from public.notifications_log n
  where n.group_id = g and n.type = 'friend_finished'
    and n.data ->> 'name' = (select p.display_name from public.profiles p
                             where p.id = ud)
    and n.push_enabled;
  insert into t_check (name, ok, detail)
  values ('the fourth finisher is not', rows_n = 0, 'pushed rows=' || rows_n);

  -- ---- other kinds are untouched ----------------------------------------
  insert into public.notifications_log (user_id, group_id, type, dedupe_key, day, data)
  values (ua, g, 'member_warning', 'sc-cap-default:' || today, today, '{}'::jsonb)
  on conflict (dedupe_key) do nothing;
  select count(*) into rows_n from public.notifications_log n
  where n.dedupe_key = 'sc-cap-default:' || today and n.push_enabled;
  insert into t_check (name, ok, detail)
  values ('a kind that sets no flag is pushed as before', rows_n = 1,
          'rows=' || rows_n);

  -- ---- cleanup ---------------------------------------------------------
  delete from public.completions
  where assignment_id in (
    select a.id from public.daily_assignments a where a.group_id = g
  );
  delete from public.notifications_log where group_id = g;
  delete from public.daily_assignments where group_id = g;
  delete from public.group_members where group_id = g;
  delete from public.groups where id = g;
  delete from public.streaks where group_id = g;
  delete from public.points_ledger where group_id = g;
  delete from auth.users where id in (ua, ub, uc, ud, ue);
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (select 1 from public.profiles
                      where id in (ua, ub, uc, ud, ue)),
          'users gone');
end;
$test$;

select n, name, ok, detail from t_check order by n;
