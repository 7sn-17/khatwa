-- One-group migration verification.
--
-- Simulates legacy multi-group rows (the production unique index is dropped
-- only inside this disposable test), runs migrate_to_one_group(), and proves
-- the keep rule (last finished wird, else oldest joined), admin transfer,
-- sole-member group deletion, notifications, personal progress preservation
-- and idempotency.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid();
  u4 uuid := gen_random_uuid();
  u5 uuid := gen_random_uuid();
  gA uuid := gen_random_uuid();
  gB uuid := gen_random_uuid();
  gC uuid := gen_random_uuid();
  gD uuid := gen_random_uuid();
  gE uuid := gen_random_uuid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  report jsonb;
  x int;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'ogm-' || x.n || '@khatwa.test', 'x', now(), now(),
         '{"provider":"google"}', jsonb_build_object('full_name', x.nm),
         now(), now()
  from (values (u1,'1','أحمد'),(u2,'2','بشار'),(u3,'3','جهاد'),
               (u4,'4','دعاء'),(u5,'5','هاني')) as x(id, n, nm);
  perform public.ensure_profile(u1);
  perform public.ensure_profile(u2);
  perform public.ensure_profile(u3);
  perform public.ensure_profile(u4);
  perform public.ensure_profile(u5);

  insert into public.groups (
    id, name, type, join_policy, invite_code, pages_per_day, admin_id, status,
    created_at
  )
  values
    (gA, 'مج-أ', 'private', 'code', 'MGA1', 5, u3, 'active',
     now() - interval '5 days'),
    (gB, 'مج-ب', 'private', 'code', 'MGB1', 5, u1, 'active',
     now() - interval '4 days'),
    (gC, 'مج-ج', 'private', 'code', 'MGC1', 5, u4, 'active',
     now() - interval '5 days'),
    (gD, 'مج-د', 'private', 'code', 'MGD1', 5, u1, 'active',
     now() - interval '3 days'),
    (gE, 'مج-ه', 'private', 'code', 'MGE1', 5, u4, 'active',
     now() - interval '2 days');

  drop index public.group_members_one_active_per_user_idx;

  insert into public.group_members (
    group_id, user_id, role, joined_at, personal_page_pointer,
    personal_streak
  )
  values
    (gA, u3, 'owner', now() - interval '5 days', 10, 2),
    (gA, u1, 'member', now() - interval '4 days', 40, 5),
    (gB, u1, 'owner', now() - interval '4 days', 20, 3),
    (gB, u5, 'member', now() - interval '3 days', 0, 0),
    (gD, u1, 'owner', now() - interval '3 days', 5, 1),
    (gC, u4, 'owner', now() - interval '5 days', 0, 0),
    (gC, u2, 'member', now() - interval '4 days', 30, 4),
    (gE, u4, 'member', now() - interval '2 days', 0, 0),
    (gE, u2, 'member', now() - interval '1 day', 10, 1);

  -- u1 finished in gB yesterday and in gA today: keep gA.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status,
    completed_at
  )
  values
    (gA, u1, today, 1, 5, 'completed', now()),
    (gB, u1, today - 1, 1, 5, 'completed', now() - interval '1 day');

  -- Personal progress is the furthest across the old memberships.
  update public.user_progress
    set page_pointer = 40, personal_streak = 5
    where user_id = u1;
  update public.user_progress
    set page_pointer = 30, personal_streak = 4
    where user_id = u2;

  report := public.migrate_to_one_group();

  insert into t_check (name, ok, detail)
  values ('1.1 migration counts users, memberships, groups and transfers',
    (report ->> 'users_migrated')::int = 2
      and (report ->> 'memberships_removed')::int = 3
      and (report ->> 'groups_deleted')::int = 1
      and (report ->> 'admin_transfers')::int = 1
      and (report ->> 'groups_involved')::int = 5,
    report::text);

  select count(*) into x from public.group_members
    where user_id = u1 and not is_banned;
  insert into t_check (name, ok, detail)
  values ('1.2 u1 stays only in the last group where he finished his wird',
    x = 1 and exists (select 1 from public.group_members
                      where group_id = gA and user_id = u1),
    'memberships=' || x);

  select count(*) into x from public.group_members
    where user_id = u2 and not is_banned;
  insert into t_check (name, ok, detail)
  values ('1.3 a user with no finished wird stays in the oldest joined group',
    x = 1 and exists (select 1 from public.group_members
                      where group_id = gC and user_id = u2),
    'memberships=' || x);

  insert into t_check (name, ok, detail)
  values ('1.4 the sole-member group was deleted',
    not exists (select 1 from public.groups where id = gD),
    'gD deleted');

  insert into t_check (name, ok, detail)
  values ('1.5 admin transferred to the oldest remaining member and was told',
    (select admin_id from public.groups where id = gB) = u5
      and exists (select 1 from public.group_members
                  where group_id = gB and user_id = u5 and role = 'owner')
      and exists (select 1 from public.notifications_log
                  where user_id = u5 and group_id = gB
                    and type = 'admin_transferred'),
    'admin=g5');

  select count(*) into x from public.notifications_log
    where type = 'group_migrated' and user_id in (u1, u2);
  insert into t_check (name, ok, detail)
  values ('1.6 each migrated user got one short notice',
    x = 2, 'notices=' || x);

  insert into t_check (name, ok, detail)
  values ('1.7 personal progress is preserved',
    (select page_pointer from public.user_progress where user_id = u1) = 40
      and (select personal_streak from public.user_progress where user_id = u1) = 5
      and (select personal_page_pointer from public.group_members
            where group_id = gA and user_id = u1) = 40
      and (select personal_page_pointer from public.group_members
            where group_id = gC and user_id = u2) = 30,
    'u1=40 u2=30');

  report := public.migrate_to_one_group();
  insert into t_check (name, ok, detail)
  values ('1.8 re-running the migration changes nothing',
    (report ->> 'users_migrated')::int = 0
      and (report ->> 'memberships_removed')::int = 0
      and (report ->> 'groups_deleted')::int = 0
      and (report ->> 'admin_transfers')::int = 0,
    report::text);

  create unique index group_members_one_active_per_user_idx
    on public.group_members (user_id) where not is_banned;

  delete from public.notifications_log
    where user_id in (u1, u2, u3, u4, u5)
       or group_id in (gA, gB, gC, gE);
  delete from public.completions where user_id in (u1, u2, u3, u4, u5);
  delete from public.daily_assignments where user_id in (u1, u2, u3, u4, u5);
  delete from public.groups where id in (gA, gB, gC, gE);
  delete from public.user_progress where user_id in (u1, u2, u3, u4, u5);
  delete from auth.users where id in (u1, u2, u3, u4, u5);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;
