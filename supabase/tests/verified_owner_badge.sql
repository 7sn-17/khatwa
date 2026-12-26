-- Verified owner badge: the owner email is flagged by the auth trigger, the
-- flag is protected, and the authenticated RPC exposes only the verified id.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  owner_id uuid := gen_random_uuid();
  other_id uuid := gen_random_uuid();
  got uuid;
  flag boolean;
  err text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'hasantaha5689@gmail.com', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مالك خطوة"}', now(), now()),
    (other_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'member@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"عضو"}', now(), now());

  select is_verified_owner into flag from public.profiles where id = owner_id;
  insert into t_check (name, ok, detail)
  values ('1.1 the owner email gets the verified flag',
    coalesce(flag, false), coalesce(flag::text, 'missing'));

  select is_verified_owner into flag from public.profiles where id = other_id;
  insert into t_check (name, ok, detail)
  values ('1.2 a regular member is not verified',
    flag is false, coalesce(flag::text, 'missing'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', other_id)::text, true);
  execute 'set local role authenticated';
  select user_id into got from public.verified_owner();
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('2.1 the authenticated RPC exposes the owner id',
    got = owner_id, coalesce(got::text, 'missing'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', other_id)::text, true);
  execute 'set local role authenticated';
  begin
    update public.profiles set is_verified_owner = true where id = other_id;
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  select is_verified_owner into flag from public.profiles where id = other_id;
  insert into t_check (name, ok, detail)
  values ('3.1 a member cannot grant themselves the badge',
    err is not null and flag is false, coalesce(err, 'no error'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', owner_id)::text, true);
  execute 'set local role authenticated';
  begin
    update public.profiles set is_verified_owner = false where id = owner_id;
    err := null;
  exception when others then err := SQLERRM; end;
  execute 'reset role';
  select is_verified_owner into flag from public.profiles where id = owner_id;
  insert into t_check (name, ok, detail)
  values ('3.2 the owner cannot lose the badge from a client',
    err is not null and flag is true, coalesce(err, 'no error'));

  delete from auth.users where id in (owner_id, other_id);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
