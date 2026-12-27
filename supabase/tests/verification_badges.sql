-- Verification badges: server-owned tiers, protected writes, app-admin
-- assignment/removal, audit trail and the compact effective-badge read.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  admin_id uuid := gen_random_uuid();
  member_id uuid := gen_random_uuid();
  owner_id uuid := gen_random_uuid();
  plain_id uuid := gen_random_uuid();
  got text;
  flag boolean;
  err text;
  n integer;
  admin_owner boolean;
  raw_badge text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (admin_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'badge-admin@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مدير التطبيق"}', now(), now()),
    (member_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'badge-member@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"عضو"}', now(), now()),
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'hasantaha5689@gmail.com', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مالك خطوة"}', now(), now()),
    (plain_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'badge-plain@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"عضو عادي"}', now(), now());

  update public.profiles set is_app_admin = true where id = admin_id;

  -- 1. New members start with no manual verification badge.
  select verification_badge into raw_badge
  from public.profiles where id = member_id;
  insert into t_check (name, ok, detail)
  values ('1.1 a new member starts with no verification badge',
    raw_badge = 'none', coalesce(raw_badge, 'missing'));

  -- 2. The owner starts gold through the existing AOSP owner flag.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', member_id)::text, true);
  execute 'set local role authenticated';
  select badge into got from public.verified_badges()
  where user_id = owner_id;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.1 verified_badges reports the owner as gold',
    got = 'gold', coalesce(got, 'missing'));

  -- 3. A direct client update of the manual badge is refused.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', member_id)::text, true);
  execute 'set local role authenticated';
  begin
    update public.profiles set verification_badge = 'gray'
    where id = member_id;
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  select verification_badge into raw_badge
  from public.profiles where id = member_id;
  insert into t_check (name, ok, detail)
  values ('3.1 a member cannot assign themselves a badge',
    err is not null and raw_badge = 'none',
    coalesce(err, 'no error') || ' / ' || coalesce(raw_badge, 'missing'));

  -- 4. A non-admin cannot call the admin assignment RPC.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', member_id)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_set_verification_badge(member_id, 'gray');
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('4.1 the app-admin guard refuses a regular member',
    err = 'forbidden', coalesce(err, 'no error'));

  -- 5. The app admin assigns gray; the effective map and audit agree.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_set_verification_badge(member_id, 'gray');
  select badge into got from public.verified_badges()
  where user_id = member_id;
  execute 'reset role';
  select count(*) into n from public.app_admin_actions
  where action = 'verification_badge_set'
    and target = member_id
    and details ->> 'from' = 'none'
    and details ->> 'to' = 'gray';
  insert into t_check (name, ok, detail)
  values ('5.1 gray is assigned and audited',
    got = 'gray' and n = 1,
    coalesce(got, 'missing') || ' audit=' || n::text);

  -- 6. Blue replaces gray (one manual badge per member).
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_set_verification_badge(member_id, 'blue');
  select badge into got from public.verified_badges()
  where user_id = member_id;
  execute 'reset role';
  select count(*) into n from public.app_admin_actions
  where action = 'verification_badge_set'
    and target = member_id
    and details ->> 'from' = 'gray'
    and details ->> 'to' = 'blue';
  insert into t_check (name, ok, detail)
  values ('6.1 blue replaces gray and is audited',
    got = 'blue' and n = 1,
    coalesce(got, 'missing') || ' audit=' || n::text);

  -- 7. Clearing removes the effective badge.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_set_verification_badge(member_id, 'none');
  select count(*) into n from public.verified_badges()
  where user_id = member_id;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('7.1 clearing removes the badge from the map',
    n = 0, n::text);

  -- 7.2 Every badge grant/switch/removal notified the member.
  select count(*) into n from public.notifications_log
  where user_id = member_id and type = 'verification_badge';
  insert into t_check (name, ok, detail)
  values ('7.2 badge changes enqueue one notification each',
    n = 3, n::text);

  select count(*) into n from public.notifications_log
  where user_id = member_id
    and type = 'verification_badge'
    and data ->> 'badge' = 'none'
    and data ->> 'previous' = 'blue';
  insert into t_check (name, ok, detail)
  values ('7.3 the removal notification says the badge was removed',
    n = 1, n::text);

  -- 8. Invalid values are refused.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_set_verification_badge(member_id, 'gold');
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('8.1 gold cannot be assigned manually',
    err = 'invalid_badge', coalesce(err, 'no error'));

  -- 9. Gold takes precedence when a manual badge is stored on the owner.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  perform public.admin_set_verification_badge(owner_id, 'blue');
  select badge into got from public.verified_badges()
  where user_id = owner_id;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('9.1 the owner still displays gold over a manual flag',
    got = 'gold', coalesce(got, 'missing'));

  -- 9.2 The owner (always gold) receives no manual-badge notification.
  select count(*) into n from public.notifications_log
  where user_id = owner_id and type = 'verification_badge';
  insert into t_check (name, ok, detail)
  values ('9.2 changing a manual flag on the owner does not notify',
    n = 0, n::text);

  -- 10. The admin users list carries the owner flag and raw manual badge.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', admin_id)::text, true);
  execute 'set local role authenticated';
  select ul.is_verified_owner, ul.verification_badge
    into admin_owner, raw_badge
  from public.admin_users_list(null, 20, 0) ul
  where ul.id = owner_id;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('10.1 admin_users_list exposes owner and manual badge fields',
    admin_owner is true and raw_badge = 'blue',
    coalesce(admin_owner::text, 'null') || ' / ' || coalesce(raw_badge, 'null'));

  -- 11. The old verified_owner() read still works for older installed builds.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', plain_id)::text, true);
  execute 'set local role authenticated';
  select user_id into member_id from public.verified_owner();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('11.1 verified_owner() remains available for old builds',
    member_id = owner_id, coalesce(member_id::text, 'missing'));

  delete from auth.users
  where id in (admin_id, owner_id, plain_id)
     or email = 'badge-member@khatwa.test';
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
