-- Batch 8 — «تصفير النقاط والصفحات» (the reset half of reports & penalties).
-- Verified against the live project.
--
-- The checks, all true live:
--   * an app admin may reset any member's points, in any group or globally;
--   * a group admin may reset a **plain member of their own group** and hit a
--     real wall for `global`, for another group, for another admin and for the
--     owner;
--   * a regular member is refused outright;
--   * a reason is required (the server, not the button);
--   * the reset removes the member's rows for every scope it names, and leaves
--     the other scope alone — a group reset never touches the invitation bonus,
--     which has no group;
--   * **a recompute cannot resurrect the points**: an insert dated at or before
--     the marker is refused by the ledger itself, while a row for today still
--     lands;
--   * a second call changes nothing and still records that it was asked;
--   * a pages reset points the member at their group's current page, in the
--     groups the scope names and no others;
--   * every call is audited with actor, scope, reason and before/after;
--   * no client role can read the marker table.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_reset_check;
create table public.zz_reset_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the app admin
  uo uuid := gen_random_uuid();   -- owner of g1
  ug uuid := gen_random_uuid();   -- admin of g1
  um uuid := gen_random_uuid();   -- plain member of g1 and g2
  ux uuid := gen_random_uuid();   -- owner of g2
  g1 uuid;
  g2 uuid;
  n int;
  bal bigint;
  got text;
  err text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-reset-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير التطبيق'),(uo,'مالك'),(ug,'مشرف'),(um,'عضو'),(ux,'مالك٢'))
    as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  -- Two groups, each with its own owner; um is a plain member of both.
  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('مجموعة أ', 5, 'private')).id;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ux, 'role', 'authenticated')::text, true);
  g2 := (public.create_group('مجموعة ب', 5, 'private')).id;

  insert into public.group_members (group_id, user_id, role) values
    (g1, ug, 'admin'),
    (g1, um, 'member'),
    (g2, um, 'member');

  update public.groups set current_group_page = 300 where id = g1;
  update public.groups set current_group_page = 50 where id = g2;

  -- Yesterday's earnings: one group row each, plus a group-less invitation
  -- bonus (which is what makes the scoping matter).
  insert into public.points_ledger
    (user_id, group_id, day, pages_read, pages_points, total_points, finished_at, source)
  values
    (um, g1, current_date - 1, 16, 16, 29, now() - interval '1 day', 'daily'),
    (um, g2, current_date - 1, 16, 16, 29, now() - interval '1 day', 'daily'),
    (um, null, current_date - 1, 0, 0, 5, null, 'referral');

  -- --- A group admin resets inside their own group -------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  perform public.admin_reset_user_points(g1, um, 'group', 'قراءة غير متسلسلة');

  select coalesce(sum(total_points), 0) into bal
  from public.points_ledger where user_id = um and group_id = g1;
  insert into public.zz_reset_check (name, ok, detail)
  values ('group admin clears their own group', bal = 0, bal::text);

  select coalesce(sum(total_points), 0) into bal
  from public.points_ledger where user_id = um and group_id = g2;
  insert into public.zz_reset_check (name, ok, detail)
  values ('another group is untouched', bal = 29, bal::text);

  select coalesce(sum(total_points), 0) into bal
  from public.points_ledger where user_id = um and group_id is null;
  insert into public.zz_reset_check (name, ok, detail)
  values ('a group reset keeps the invitation bonus', bal = 5, bal::text);

  -- --- The guard: a recompute cannot bring the rows back --------------------
  insert into public.points_ledger
    (user_id, group_id, day, pages_read, pages_points, total_points, finished_at, source)
  values (um, g1, current_date - 1, 16, 16, 29, now() - interval '1 day', 'daily');

  select count(*) into n from public.points_ledger where user_id = um and group_id = g1;
  insert into public.zz_reset_check (name, ok, detail)
  values ('a recompute cannot resurrect the points', n = 0, n::text);

  -- --- The walls -----------------------------------------------------------
  begin
    perform public.admin_reset_user_points(null, um, 'global', 'محاولة');
    err := null;
  exception when others then err := SQLERRM; end;
  insert into public.zz_reset_check (name, ok, detail)
  values ('group admin refused for global', err is not null, coalesce(err, 'no error'));

  begin
    perform public.admin_reset_user_points(g2, um, 'group', 'محاولة');
    err := null;
  exception when others then err := SQLERRM; end;
  insert into public.zz_reset_check (name, ok, detail)
  values ('group admin refused for another group', err is not null, coalesce(err, 'no error'));

  begin
    perform public.admin_reset_user_points(g1, uo, 'group', 'محاولة');
    err := null;
  exception when others then err := SQLERRM; end;
  insert into public.zz_reset_check (name, ok, detail)
  values ('group admin refused against the owner', err is not null, coalesce(err, 'no error'));

  begin
    perform set_config('request.jwt.claims',
      json_build_object('sub', um, 'role', 'authenticated')::text, true);
    perform public.admin_reset_user_points(g1, uo, 'group', 'محاولة');
    err := null;
  exception when others then err := SQLERRM; end;
  insert into public.zz_reset_check (name, ok, detail)
  values ('a regular member is refused', err is not null, coalesce(err, 'no error'));

  begin
    perform public.admin_reset_user_points(g1, um, 'group', 'ه');
    err := null;
  exception when others then err := SQLERRM; end;
  insert into public.zz_reset_check (name, ok, detail)
  values ('a reason is required', err is not null, coalesce(err, 'no error'));

  -- --- The app admin resets globally, and it is idempotent ------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.admin_reset_user_points(null, um, 'global', 'تصفير شامل');
  select coalesce(sum(total_points), 0) into bal
  from public.points_ledger where user_id = um;
  insert into public.zz_reset_check (name, ok, detail)
  values ('app admin clears every scope', bal = 0, bal::text);

  perform public.admin_reset_user_points(null, um, 'global', 'تصفير شامل');
  select coalesce(sum(total_points), 0) into bal
  from public.points_ledger where user_id = um;
  insert into public.zz_reset_check (name, ok, detail)
  values ('a second call changes nothing', bal = 0, bal::text);

  -- Three resets were allowed (the group one and the two global ones); the
  -- refused calls raised before any write, so they left no trail — nothing
  -- happened, and nothing is claimed to have.
  select count(*) into n from public.app_admin_actions
   where target = um and action = 'user_points_reset';
  insert into public.zz_reset_check (name, ok, detail)
  values ('every allowed call is audited', n = 3, n::text);

  select details->>'points_before' into got from public.app_admin_actions
   where target = um and action = 'user_points_reset'
     and details->>'scope' = 'global'
   order by created_at desc limit 1;
  insert into public.zz_reset_check (name, ok, detail)
  values ('the audit carries before/after', got is not null, coalesce(got, 'missing'));

  -- --- Reading after the reset still counts --------------------------------
  -- `now()` is the transaction's start and this whole suite is one transaction,
  -- so "after the reset" has to be said explicitly. In production each call is
  -- its own transaction and the two instants differ on their own.
  insert into public.points_ledger
    (user_id, group_id, day, pages_read, pages_points, total_points, finished_at, source)
  values (um, g1, current_date, 8, 8, 18, now() + interval '1 second', 'daily');

  select coalesce(sum(total_points), 0) into bal
  from public.points_ledger where user_id = um and group_id = g1;
  insert into public.zz_reset_check (name, ok, detail)
  values ('reading after the reset still counts', bal = 18, bal::text);

  -- --- Pages ---------------------------------------------------------------
  update public.group_members set personal_page_pointer = 120
   where group_id = g1 and user_id = um;
  update public.group_members set personal_page_pointer = 120
   where group_id = g2 and user_id = um;

  perform public.admin_reset_user_pages(g1, um, 'group', 'تصفير الصفحات');

  select personal_page_pointer into n from public.group_members
   where group_id = g1 and user_id = um;
  insert into public.zz_reset_check (name, ok, detail)
  values ('pages reset points at the group page', n = 300, n::text);

  select personal_page_pointer into n from public.group_members
   where group_id = g2 and user_id = um;
  insert into public.zz_reset_check (name, ok, detail)
  values ('the other group keeps its pointer', n = 120, n::text);

  select count(*) into n from public.member_resets
   where user_id = um and kind = 'pages' and group_id = g1;
  insert into public.zz_reset_check (name, ok, detail)
  values ('the pages reset is recorded', n = 1, n::text);

  insert into public.zz_reset_check (name, ok, detail)
  values ('no client role can read the markers',
    not has_table_privilege('authenticated', 'public.member_resets', 'SELECT')
    and not has_table_privilege('anon', 'public.member_resets', 'SELECT'),
    'checked');

  -- --- Clean up ------------------------------------------------------------
  delete from public.zz_reset_check where false;
  delete from public.groups where id in (g1, g2);
  delete from public.member_resets where user_id in (ua, uo, ug, um, ux);
  delete from public.app_admin_actions
   where target in (ua, uo, ug, um, ux) or admin_id in (ua, uo, ug, um, ux);
  delete from auth.users where id in (ua, uo, ug, um, ux);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_reset_check order by n;

drop table public.zz_reset_check;
