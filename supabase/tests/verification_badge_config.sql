-- Verification badge config and automatic blue badge for the all-time points
-- leader: editable server copy, app-admin guard, additive multi-badge output,
-- leader transfer and the auto-blue switch.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  admin_id uuid := gen_random_uuid();
  member1 uuid := gen_random_uuid();
  member2 uuid := gen_random_uuid();
  owner_id uuid := gen_random_uuid();
  plain_id uuid := gen_random_uuid();
  err text;
  n integer;
  auto_count integer;
  arr text[];
  arr2 text[];
  cfg_enabled boolean;
  cfg_gold_name text;
  cfg_gray_name text;
  cfg_blue_name text;
  cfg_gray_desc text;
  got_enabled boolean;
  got_name text;
  got_desc text;
  old_blue text;
  auto_flag boolean;
  is_owner boolean;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (admin_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'cfg-admin@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مدير التطبيق"}', now(), now()),
    (member1, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'cfg-member1@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"الأول"}', now(), now()),
    (member2, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'cfg-member2@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"الثاني"}', now(), now()),
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'hasantaha5689@gmail.com', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مالك خطوة"}', now(), now()),
    (plain_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'cfg-plain@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"عضو عادي"}', now(), now());

  update public.profiles set is_app_admin = true where id = admin_id;

  -- 1. Defaults and authenticated read.
  select c.auto_blue_enabled, c.gold_name, c.gray_name, c.blue_name,
         c.gray_description
    into cfg_enabled, cfg_gold_name, cfg_gray_name, cfg_blue_name,
         cfg_gray_desc
  from public.verification_badge_config c
  where c.id;
  insert into t_check (name, ok, detail)
  values ('1.1 defaults seed the live Arabic copy and auto-blue on',
    cfg_enabled is true
      and cfg_gold_name = 'شارة مالك التطبيق ومطوّره'
      and cfg_gray_name = 'فريق الإدارة'
      and cfg_blue_name = 'شارة توثيق'
      and cfg_gray_desc = 'تظهر هذه الشارة بجانب أسماء أعضاء فريق إدارة التطبيق والمشرفين عليه.',
    coalesce(cfg_blue_name, 'null') || ' / ' || coalesce(cfg_enabled::text, 'null'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', plain_id)::text, true);
  execute 'set local role authenticated';
  select c.auto_blue_enabled, c.blue_name, c.blue_description
    into got_enabled, got_name, got_desc
  from public.get_verification_badge_config() c;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.2 a signed-in member reads the live config',
    got_enabled is true and got_name = 'شارة توثيق' and got_desc is not null,
    coalesce(got_name, 'null'));

  -- 2. A regular member cannot update the config.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', member1)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_update_verification_badge_config(
      'blue', 'اسم ممنوع', 'وصف ممنوع'
    );
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.1 the app-admin guard refuses a regular member update',
    err = 'forbidden', coalesce(err, 'no error'));

  -- 3. Direct client writes are refused, including the auto flag.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  begin
    update public.verification_badge_config
    set blue_name = 'مباشر'
    where id;
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('3.1 direct table writes are refused even for the app admin',
    err is not null, coalesce(err, 'no error'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', member1)::text, true);
  execute 'set local role authenticated';
  begin
    update public.profiles set verification_badge_auto = true
    where id = member1;
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  select p.verification_badge_auto into auto_flag
  from public.profiles p where p.id = member1;
  insert into t_check (name, ok, detail)
  values ('3.2 a member cannot set the automatic blue flag directly',
    err is not null and auto_flag is false,
    coalesce(err, 'no error') || ' / ' || coalesce(auto_flag::text, 'null'));

  -- 4. The app admin edits a tier's name and description; read and audit agree.
  select blue_name into old_blue
  from public.verification_badge_config where id;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_update_verification_badge_config(
    'blue', 'توثيق المتصدر', 'شارة للمتصدر في النقاط.'
  );
  execute 'reset role';
  select c.blue_name, c.blue_description
    into got_name, got_desc
  from public.get_verification_badge_config() c;
  select count(*) into n from public.app_admin_actions
  where action = 'verification_badge_config_updated'
    and target is null
    and details ->> 'badge' = 'blue'
    and details -> 'before' ->> 'blue_name' = old_blue
    and details -> 'after' ->> 'blue_name' = 'توثيق المتصدر';
  insert into t_check (name, ok, detail)
  values ('4.1 an app-admin edit is saved, readable and audited',
    got_name = 'توثيق المتصدر'
      and got_desc = 'شارة للمتصدر في النقاط.'
      and n = 1,
    coalesce(got_name, 'null') || ' audit=' || n::text);

  -- 4.2 an empty description is allowed and clears the stored copy.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_update_verification_badge_config('blue', 'توثيق المتصدر', '');
  execute 'reset role';
  select c.blue_description into got_desc
  from public.get_verification_badge_config() c;
  insert into t_check (name, ok, detail)
  values ('4.2 an empty description clears the badge copy',
    got_desc = '', coalesce(got_desc, 'null'));

  -- 5. Server validation refuses empty/too-long copy and unknown tiers.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_update_verification_badge_config('blue', '', 'وصف');
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.1 an empty badge name is refused',
    err = 'title_required', coalesce(err, 'no error'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_update_verification_badge_config(
      'blue', 'اسم', repeat('س', 241)
    );
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.2 an overlong badge description is refused',
    err = 'body_too_long', coalesce(err, 'no error'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_update_verification_badge_config('purple', 'اسم', 'وصف');
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('5.3 an unknown badge tier is refused',
    err = 'invalid_badge', coalesce(err, 'no error'));

  -- 6. Automatic blue follows the all-time points leader and moves with them.
  insert into public.global_totals (user_id, points, active_days, pages)
  values
    (member1, 500, 10, 100),
    (member2, 300, 8, 80),
    (owner_id, 100, 5, 40),
    (plain_id, 0, 0, 0)
  on conflict (user_id) do update
    set points = excluded.points,
        active_days = excluded.active_days,
        pages = excluded.pages;

  perform public.evaluate_leader_badge();
  select p.verification_badge_auto into auto_flag
  from public.profiles p where p.id = member1;
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = member1;
  insert into t_check (name, ok, detail)
  values ('6.1 the points leader receives the automatic blue badge',
    auto_flag is true and arr = array['blue'],
    coalesce(auto_flag::text, 'null') || ' / ' || array_to_string(arr, ','));

  -- An admin also carrying gray keeps both gray and blue.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_set_verification_badge(member1, 'gray');
  execute 'reset role';
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = member1;
  insert into t_check (name, ok, detail)
  values ('6.2 a gray admin who leads shows both gray and blue',
    'gray' = any(arr) and 'blue' = any(arr) and array_length(arr, 1) = 2,
    array_to_string(arr, ','));

  -- The leader changes: old auto blue is removed, manual gray stays.
  update public.global_totals
  set points = 600, active_days = 11, pages = 120
  where user_id = member2;
  perform public.evaluate_leader_badge();
  select p.verification_badge_auto into auto_flag
  from public.profiles p where p.id = member1;
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = member1;
  insert into t_check (name, ok, detail)
  values ('6.3 the former leader loses auto blue but keeps manual gray',
    auto_flag is false and arr = array['gray'],
    coalesce(auto_flag::text, 'null') || ' / ' || array_to_string(arr, ','));

  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = member2;
  insert into t_check (name, ok, detail)
  values ('6.4 the new leader receives the blue badge automatically',
    arr = array['blue'], array_to_string(arr, ','));

  -- The owner is gold and blue together when leading.
  update public.global_totals
  set points = 1000, active_days = 20, pages = 200
  where user_id = owner_id;
  perform public.evaluate_leader_badge();
  select p.is_verified_owner, p.verification_badge_auto
    into is_owner, auto_flag
  from public.profiles p where p.id = owner_id;
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = owner_id;
  insert into t_check (name, ok, detail)
  values ('6.5 the owner leading shows gold and blue together',
    is_owner is true and auto_flag is true
      and 'gold' = any(arr) and 'blue' = any(arr)
      and array_length(arr, 1) = 2,
    coalesce(is_owner::text, 'null') || ' / '
      || coalesce(auto_flag::text, 'null') || ' / '
      || array_to_string(arr, ','));

  -- 7. Switching the feature off clears only automatic blue.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_update_verification_badge_config(
    null, null, null, false
  );
  execute 'reset role';
  select count(*) into auto_count
  from public.profiles p where p.verification_badge_auto;
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = owner_id;
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr2
  from public.verified_badges() b where b.user_id = member1;
  insert into t_check (name, ok, detail)
  values ('7.1 disabling auto blue removes it from everyone, keeping manual',
    auto_count = 0 and arr = array['gold'] and arr2 = array['gray'],
    auto_count::text || ' / ' || array_to_string(arr, ',') || ' / '
      || array_to_string(arr2, ','));

  insert into t_check (name, ok, detail)
  values ('7.2 the owner still keeps gold when auto blue is off',
    arr = array['gold'], array_to_string(arr, ','));

  -- A leader change while disabled grants no blue; enabling syncs the leader.
  update public.global_totals
  set points = 2000, active_days = 25, pages = 250
  where user_id = member2;
  perform public.evaluate_leader_badge();
  select p.verification_badge_auto into auto_flag
  from public.profiles p where p.id = member2;
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = member2;
  insert into t_check (name, ok, detail)
  values ('7.3 disabled auto blue does not follow a new leader',
    auto_flag is false and arr = '{}'::text[],
    coalesce(auto_flag::text, 'null') || ' / ' || array_to_string(arr, ','));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_update_verification_badge_config(
    null, null, null, true
  );
  execute 'reset role';
  select p.verification_badge_auto into auto_flag
  from public.profiles p where p.id = member2;
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = member2;
  insert into t_check (name, ok, detail)
  values ('7.4 re-enabling auto blue grants it to the current leader',
    auto_flag is true and arr = array['blue'],
    coalesce(auto_flag::text, 'null') || ' / ' || array_to_string(arr, ','));

  -- 8. A manually assigned blue is not duplicated when the member leads.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_set_verification_badge(member2, 'blue');
  execute 'reset role';
  select coalesce(array_agg(b.badge), '{}'::text[]) into arr
  from public.verified_badges() b where b.user_id = member2;
  insert into t_check (name, ok, detail)
  values ('8.1 manual blue plus auto blue appears once',
    arr = array['blue'], array_to_string(arr, ','));

  -- 9. Gold and gray copy can also be edited independently.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_update_verification_badge_config(
    'gold', 'المالك', 'وصف المالك.'
  );
  perform public.admin_update_verification_badge_config(
    'gray', 'الإدارة', 'وصف الإدارة.'
  );
  execute 'reset role';
  select c.gold_name, c.gray_name, c.blue_name
    into got_name, cfg_gray_name, cfg_blue_name
  from public.get_verification_badge_config() c;
  insert into t_check (name, ok, detail)
  values ('9.1 each tier keeps its own edited copy',
    got_name = 'المالك' and cfg_gray_name = 'الإدارة'
      and cfg_blue_name = 'توثيق المتصدر',
    coalesce(got_name, 'null') || ' / ' || coalesce(cfg_gray_name, 'null'));

  delete from public.global_totals
  where user_id in (member1, member2, owner_id, plain_id);
  delete from auth.users
  where id in (admin_id, owner_id, plain_id)
     or email in (
       'cfg-member1@khatwa.test', 'cfg-member2@khatwa.test'
     );
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
