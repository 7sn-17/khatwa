-- Round 3: dense ranking places (three tied at 1st -> next is 2nd) across
-- get_ranking_board and my_ranking_position.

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
  today date := (now() at time zone 'Asia/Damascus')::date;
  places integer[];
  first_place integer;
  fourth_place integer;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (u1, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'dense1@khatwa.test', 'x', now(), now(), '{"provider":"google"}', '{"full_name":"أول"}', now(), now()),
    (u2, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'dense2@khatwa.test', 'x', now(), now(), '{"provider":"google"}', '{"full_name":"ثاني"}', now(), now()),
    (u3, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'dense3@khatwa.test', 'x', now(), now(), '{"provider":"google"}', '{"full_name":"ثالث"}', now(), now()),
    (u4, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'dense4@khatwa.test', 'x', now(), now(), '{"provider":"google"}', '{"full_name":"رابع"}', now(), now());

  insert into public.global_points_days (
    user_id, day, points, pages, wird_pages, wird_points
  )
  values
    (u1, today, 20, 10, 10, 20),
    (u2, today, 20, 10, 10, 20),
    (u3, today, 20, 10, 10, 20),
    (u4, today, 10, 5, 5, 10);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', u1)::text, true);
  execute 'set local role authenticated';
  select array_agg(place order by
    case when user_id = u4 then 1 else 0 end, user_id)
    into places
  from public.get_ranking_board('points', 'weekly', 100, 0, today);
  execute 'reset role';

  insert into t_check (name, ok, detail)
  values ('1.1 three tied first share place 1 and the next member is place 2',
    places = array[1, 1, 1, 2],
    coalesce(places::text, 'null'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', u4)::text, true);
  execute 'set local role authenticated';
  select place into fourth_place
  from public.my_ranking_position('points', 'weekly', today);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.2 my_ranking_position agrees (fourth member is place 2)',
    fourth_place = 2, coalesce(fourth_place::text, 'null'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', u1)::text, true);
  execute 'set local role authenticated';
  select place into first_place
  from public.my_ranking_position('points', 'weekly', today);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('1.3 a tied first member reads place 1',
    first_place = 1, coalesce(first_place::text, 'null'));

  delete from auth.users where id in (u1, u2, u3, u4);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail
from t_check
order by n;
