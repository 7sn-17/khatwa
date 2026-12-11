-- Stage B.4 — the 10-pages-left heads-up («بقي القليل على الختمة»).
--
-- When a group comes within ten pages of finishing the khatmah, every current
-- member gets ONE in-app heads-up for that round, and nothing is archived until
-- the round actually completes. This pins the boundary the earlier phase-6 suite
-- did not: that it does NOT fire too early, that it fires exactly in the last ten
-- pages, that it is one per member per round (a repeated day run cannot repeat
-- it), and that the payload carries what the sender's sentence needs.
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
  g uuid := gen_random_uuid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  notices int;
  archived int;
  finished int;
  left_pages int;
  payload jsonb;
  grp text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-heads-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-heads-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now());

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id,
     current_group_page)
  values (g, 'ختمة قريبة', 'private', 'approval', '959595', 5, ua, 583);

  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');

  -- ---- eleven pages left: too early, no notice ------------------------
  update public.groups set current_group_page = 593 where id = g;
  perform public.settle_khatmah(g, d);
  select count(*) into notices from public.notifications_log
    where group_id = g and type = 'khatmah_approaching';
  insert into t_check (name, ok, detail)
  values ('eleven pages left: no heads-up yet', notices = 0,
          'notices=' || notices);

  -- ---- ten pages left: one notice per member --------------------------
  update public.groups set current_group_page = 594 where id = g;
  perform public.settle_khatmah(g, d);
  select count(*) into notices from public.notifications_log
    where group_id = g and type = 'khatmah_approaching';
  select count(*) into archived from public.khatmahs where group_id = g;
  insert into t_check (name, ok, detail)
  values ('ten pages left: one heads-up per member, nothing archived yet',
          notices = 2 and archived = 0,
          'notices=' || notices || ' archived=' || archived);

  -- The sentence the sender renders needs `remaining` and the group's name.
  select n.data, p.name into payload, grp
  from public.notifications_log n
  join public.groups p on p.id = n.group_id
  where n.group_id = g and n.type = 'khatmah_approaching'
  limit 1;
  left_pages := 604 - 594;
  insert into t_check (name, ok, detail)
  values ('the heads-up carries the real pages left and the group name',
          (payload ->> 'remaining')::int = left_pages
            and payload ->> 'group' = grp
            and payload ->> 'khatmah' is not null,
          'remaining=' || coalesce(payload ->> 'remaining', '-')
            || ' group=' || coalesce(payload ->> 'group', '-'));

  -- ---- one per member per round: a repeated run cannot repeat it ------
  perform public.settle_khatmah(g, d);
  select count(*) into notices from public.notifications_log
    where group_id = g and type = 'khatmah_approaching';
  insert into t_check (name, ok, detail)
  values ('a repeated run does not send it again', notices = 2,
          'notices=' || notices);

  -- ---- the last page is still a heads-up, not the finish --------------
  update public.groups set current_group_page = 603 where id = g;
  perform public.settle_khatmah(g, d);
  select count(*) into finished from public.notifications_log
    where group_id = g and type = 'khatmah_finished';
  insert into t_check (name, ok, detail)
  values ('one page left is still a heads-up', finished = 0,
          'finished=' || finished);

  -- ---- page 604: the round closes, the finish notice replaces it ------
  update public.groups set current_group_page = 604 where id = g;
  perform public.settle_khatmah(g, d);
  select count(*) into finished from public.notifications_log
    where group_id = g and type = 'khatmah_finished';
  select count(*) into archived from public.khatmahs where group_id = g;
  insert into t_check (name, ok, detail)
  values ('the last page closes the round and archives it',
          finished = 2 and archived = 1,
          'finished=' || finished || ' archived=' || archived);

  -- ---- cleanup --------------------------------------------------------
  delete from public.notifications_log where group_id = g;
  delete from public.khatmahs where group_id = g;
  delete from public.group_members where group_id = g;
  delete from public.groups where id = g;
  delete from public.profiles where id in (ua, ub);
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail from t_check order by n;
