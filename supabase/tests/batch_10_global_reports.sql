-- Batch 10 — global reports (`report_user`).
-- Written for the owner-approved task; **verified on a scratch/branch database
-- first, and not applied to production until the owner approves.**
--
-- The checks, all expected true:
--   * a signed-out caller is refused;
--   * reporting oneself is refused (`cannot_report_self`);
--   * reporting someone you share a group with is refused (`use_group_report`) —
--     that is `report_member`'s road, and one report must not have two homes;
--   * reporting a stranger succeeds, and the row carries `group_id IS NULL`;
--   * a second report on the same person the same day is refused
--     (`already_reported_today`), whichever road filed the first;
--   * a bad reason is refused with a clean code (`invalid_reason`);
--   * **a group admin cannot see the global row** — their queue is their own
--     group's, and naming no group is refused outright (`forbidden`);
--   * the app admin sees it with `p_group` null;
--   * `anon` cannot execute it.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_global_check;
create table public.zz_global_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the app admin
  ur uuid := gen_random_uuid();   -- the reporter
  ut uuid := gen_random_uuid();   -- the stranger (no shared group)
  ug uuid := gen_random_uuid();   -- owner of grp, and a plain member of it
  uo uuid := gen_random_uuid();   -- owner of ur's group
  grp uuid;
  mine uuid;
  row public.reports;
  got text;
  n int;
  gid uuid;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-global-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير'),(ur,'مُبلِّغ'),(ut,'غريب'),(ug,'مشرف'),(uo,'مالك'))
    as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  grp := (public.create_group('مجموعة', 10, 'private')).id;
  insert into public.group_members (group_id, user_id, role) values
    (grp, ur, 'member'),
    (grp, ug, 'admin');

  -- --- Signed out ---------------------------------------------------------
  perform set_config('request.jwt.claims', '', true);
  begin
    perform public.report_user(ut, 'إزعاج', null);
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_global_check (name, ok, detail)
  values ('a signed-out caller is refused', got = '28000', got);

  -- --- Self ---------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ur, 'role', 'authenticated')::text, true);
  begin
    perform public.report_user(ur, 'إزعاج', null);
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_global_check (name, ok, detail)
  values ('reporting oneself is refused', got = 'P0001', got);

  -- --- A shared group is a group report -----------------------------------
  begin
    perform public.report_user(ug, 'إزعاج', null);
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_global_check (name, ok, detail)
  values ('a shared group must use report_member', got = 'use_group_report', got);

  -- --- A stranger succeeds, with no group ---------------------------------
  row := public.report_user(ut, 'إزعاج متكرر', 'تفاصيل');
  mine := row.id;

  insert into public.zz_global_check (name, ok, detail)
  values ('a stranger can be reported, with group_id NULL',
    row.group_id is null and row.reported_id = ut,
    coalesce(row.group_id::text, 'null'));

  select count(*) into n from public.reports where id = mine;
  insert into public.zz_global_check (name, ok, detail)
  values ('the row exists exactly once', n = 1, n::text);

  -- --- One per reporter per target per day --------------------------------
  begin
    perform public.report_user(ut, 'إزعاج متكرر', null);
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_global_check (name, ok, detail)
  values ('a second report on the same person today is refused',
    got = 'already_reported_today', got);

  -- --- A bad reason -------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ut, 'role', 'authenticated')::text, true);
  begin
    perform public.report_user(ur, 'x', null);
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_global_check (name, ok, detail)
  values ('a reason the table would reject is refused cleanly',
    got = 'invalid_reason', got);

  -- --- A group admin cannot see it ----------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);

  select count(*) into n from public.admin_report_list(grp, null)
   where admin_report_list.id = mine;
  insert into public.zz_global_check (name, ok, detail)
  values ('a group admin does not see the global report', n = 0, n::text);

  begin
    perform * from public.admin_report_list(null, null);
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_global_check (name, ok, detail)
  values ('a group admin cannot ask for every group', got = '42501', got);

  -- --- The app admin sees it ---------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  select count(*) into n from public.admin_report_list(null, null)
   where admin_report_list.id = mine;
  insert into public.zz_global_check (name, ok, detail)
  values ('the app admin sees the global report', n = 1, n::text);

  select r.group_id into gid from public.reports r where r.id = mine;
  insert into public.zz_global_check (name, ok, detail)
  values ('the row carries no group at all', gid is null,
    coalesce(gid::text, 'null'));

  -- --- anon cannot execute it ---------------------------------------------
  insert into public.zz_global_check (name, ok, detail)
  values ('anon cannot file a global report',
    not has_function_privilege('anon',
      'public.report_user(uuid, text, text)', 'EXECUTE'),
    'checked');

  -- --- Clean up -----------------------------------------------------------
  delete from public.reports where reporter_id in (ua, ur, ut, ug, uo);
  delete from public.groups where id = grp;
  delete from auth.users where id in (ua, ur, ut, ug, uo);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_global_check order by n;

drop table public.zz_global_check;