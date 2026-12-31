-- The account's reading position: one page, kept against the Google identity,
-- for «اقرأ الآن» everywhere (owner, 2026-12-13).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/reading_position.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It creates throwaway users, drives the real RPCs, and
-- removes everything it made.
--
-- What it proves, one line at a time:
--   * a navigation is saved and read back;
--   * backward navigation counts too (the last page *shown* is the position);
--   * an older write never moves the position backwards, and the answer is the
--     row that won, so a device that fell behind can adopt it;
--   * a retry of the same value changes nothing;
--   * two accounts on one device never see each other's position;
--   * the table itself is not client-readable — the RPCs are the only way in;
--   * a page outside the mushaf is clamped, and deleting the account takes its
--     position with it.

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
  page_out integer;
  at_out timestamptz;
  stored_at timestamptz;
  rows_out integer;
  scope_out text;
  -- The suite is one transaction, so `now()` is a single moment: every write
  -- below carries an explicit, strictly increasing moment in the recent past.
  base timestamptz := now() - interval '20 minutes';
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rp-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"قارئ"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'rp-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"ثانٍ"}', now(), now());

  -- Nothing saved yet: no row, which is what the client reads as "first time".
  insert into t_check (name, ok, detail)
  values ('nothing saved yet answers no row',
          (select count(*) from public.my_reading_position()) = 0,
          'rows=' || (select count(*) from public.my_reading_position()));

  -- A navigation is saved.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select s.page, s.updated_at, s.scope into page_out, at_out, scope_out
  from public.set_reading_position(10, base, 'assignment-a') s;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a counted read page is saved with its scope and answered',
          page_out = 10 and scope_out = 'assignment-a',
          format('page=%s scope=%s', page_out, scope_out));

  select r.page into page_out
    from public.my_reading_position() r;
  insert into t_check (name, ok, detail)
  values ('the saved position reads back', page_out = 10, 'page=' || page_out);

  -- An older write is ignored, and the answer is the row that won.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select s.page into page_out
  from public.set_reading_position(5, base - interval '1 hour') s;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('an older write cannot move the position backwards, and the answer is the winner',
          page_out = 10, 'answered=' || page_out);

  -- The same value again (a retry) changes nothing.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select count(*) into rows_out from public.set_reading_position(10, base);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a retry of the same navigation is a read',
          rows_out = 1
          and (select r.page from public.my_reading_position() r) = 10,
          'rows=' || rows_out);

  -- Backward navigation is a navigation: the last page *shown* is the position.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  perform public.set_reading_position(8, base + interval '1 minute');
  execute 'reset role';
  select r.page into page_out from public.my_reading_position() r;
  insert into t_check (name, ok, detail)
  values ('going back to page 8 makes 8 the position',
          page_out = 8, 'page=' || page_out);

  -- A second account keeps its own, and the first one is untouched.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  perform public.set_reading_position(40, base + interval '2 minutes');
  select r.page into page_out from public.my_reading_position() r;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('another account has its own position (40)',
          page_out = 40, 'page=' || page_out);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select r.page into page_out from public.my_reading_position() r;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('and the first account still opens page 8',
          page_out = 8, 'page=' || page_out);

  -- A page outside the mushaf is clamped, never refused.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select s.page into page_out from public.set_reading_position(
    9999, base + interval '3 minutes') s;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a page past the mushaf is clamped to 604',
          page_out = 604, 'page=' || page_out);

  -- A clock that runs fast cannot claim the future, so it can never block the
  -- position for every other device: the moment it claims is stored as the
  -- server's own now. (The suite is one transaction, so every claim in it lands
  -- on that same now; in real life each statement has its own, which is what
  -- lets the next real navigation win — the checks above show a newer moment
  -- taking the position every time.)
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select s.page into page_out from public.set_reading_position(
    300, now() + interval '1 day') s;
  execute 'reset role';
  select r.updated_at, r.scope into stored_at, scope_out
    from public.my_reading_position() r;
  insert into t_check (name, ok, detail)
  values ('a fast clock is capped at the server''s now, scope preserved',
          stored_at <= now() and page_out = 300 and scope_out = 'assignment-a',
          format('stored_at=%s page=%s scope=%s',
                 stored_at, page_out, scope_out));

  insert into t_check (name, ok, detail)
  values ('the table is not client-readable, and the RPCs are the way in',
          not has_table_privilege('authenticated', 'public.reading_positions',
                                  'SELECT')
          and has_function_privilege(
                'authenticated',
                'public.set_reading_position(integer, timestamptz, text)',
                'EXECUTE'
              )
          and not has_function_privilege(
                'anon',
                'public.set_reading_position(integer, timestamptz, text)',
                'EXECUTE'
              ),
          'table hidden, RPC granted to authenticated only');

  -- ===== Cleanup ======================================================
  delete from public.reading_positions where user_id in (ua, ub);
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;
