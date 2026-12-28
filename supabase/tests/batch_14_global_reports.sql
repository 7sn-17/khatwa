-- Batch 14 — reports that name no group (owner, 2026-12-15).
--
-- The leaderboard is app-wide, so a member can see someone they share no group
-- with. Until now there was nothing to do about it: `report_member` needs a
-- group. This suite proves the app-wide path is complete and safe:
--
--   * the report lands with the reporter's own category and reason, stored
--     exactly as sent — never silently «أخرى»;
--   * the target must exist, may not be the caller, and a bad category or a
--     short reason is refused by name;
--   * **one open report per (reporter, target)**: a second call answers the row
--     that already exists (idempotent, no duplicate, no error), and the partial
--     unique index refuses a second concurrent insert outright — the race
--     window is closed in the database, not in the client;
--   * five a day (Asia/Damascus) is the cap;
--   * a suspended member cannot file at all;
--   * the app admin sees it in the one queue read (`admin_report_list`, with no
--     group) and settles it with the one resolve call; a group admin sees
--     nothing of it — not with a group named, not with null — and cannot
--     resolve it;
--   * no client role reads the table directly;
--   * settling leaves its trail in `app_admin_actions`.
--
-- Run against the isolated harness; it cleans up after itself.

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
  uo uuid := gen_random_uuid();   -- owner of g1 (a group admin, not app admin)
  ub uuid := gen_random_uuid();   -- the reported member, in no shared group
  uc uuid := gen_random_uuid();   -- a plain reporter
  ud uuid := gen_random_uuid();   -- a third member, cap test
  us uuid := gen_random_uuid();   -- the suspended reporter
  ue uuid := gen_random_uuid();   -- extra target for the cap rows
  uf uuid := gen_random_uuid();   -- extra target for the cap rows
  g1 uuid;
  r1 jsonb;
  r2 jsonb;
  row_out public.reports;
  n int;
  got text;
  cnt int;
  seen int;
  trail int;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-global-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير التطبيق'),(uo,'مالك مجموعة'),(ub,'المُبلَّغ عنه'),
               (uc,'مُبلِّغ'),(ud,'مُبلِّغ٢'),(us,'موقوف'),(ue,'هدف٣'),
               (uf,'هدف٤')) as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('مجموعة', 10, 'private')).id;

  -- =======================================================================
  -- 1. Filing: the category and the reason are the reporter's own
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text, true);

  r1 := public.report_user_global(
    ub, 'كلام مسيء في التعليقات', 'تفاصيل كافية', 'harassment');

  insert into public.zz_global_check (name, ok, detail)
  values ('an app-wide report lands with the chosen category',
    (select category from public.global_reports where id = (r1->>'id')::uuid)
      = 'harassment',
    coalesce(r1->>'category', 'null'));

  insert into public.zz_global_check (name, ok, detail)
  values ('it carries the reporter''s own reason, verbatim',
    (select reason from public.global_reports where id = (r1->>'id')::uuid)
      = 'كلام مسيء في التعليقات',
    coalesce(r1->>'id', 'null'));

  insert into public.zz_global_check (name, ok, detail)
  values ('the table has no group column at all',
    not exists (
      select 1 from information_schema.columns
      where table_schema = 'public'
        and table_name = 'global_reports'
        and column_name = 'group_id'
    ),
    'no group_id');

  insert into public.zz_global_check (name, ok, detail)
  values ('it opens in the open state',
    (select status from public.global_reports where id = (r1->>'id')::uuid)
      = 'open',
    coalesce(r1->>'status', 'null'));

  -- =======================================================================
  -- 2. The refusals keep their own names
  -- =======================================================================
  begin
    perform public.report_user_global(uc, 'سبب مقبول');
    insert into public.zz_global_check (name, ok, detail)
    values ('reporting yourself is refused', false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('reporting yourself is refused', got = 'cannot_report_self', got);
  end;

  begin
    perform public.report_user_global(gen_random_uuid(), 'سبب مقبول');
    insert into public.zz_global_check (name, ok, detail)
    values ('a target that does not exist is refused', false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('a target that does not exist is refused',
      got = 'target_not_found', got);
  end;

  begin
    perform public.report_user_global(ub, 'سبب مقبول', null, 'nonsense');
    insert into public.zz_global_check (name, ok, detail)
    values ('a category outside the five is refused', false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('a category outside the five is refused',
      got = 'invalid_category', got);
  end;

  begin
    perform public.report_user_global(ue, 'x');
    insert into public.zz_global_check (name, ok, detail)
    values ('a one-letter reason is refused', false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('a one-letter reason is refused', got = 'invalid_reason', got);
  end;

  -- =======================================================================
  -- 3. One open report per (reporter, target) — idempotent, and a real index
  -- =======================================================================
  r2 := public.report_user_global(
    ub, 'سبب ثانٍ', null, 'spam');

  insert into public.zz_global_check (name, ok, detail)
  values ('a second submission answers the row that already exists',
    (r2->>'id')::uuid = (r1->>'id')::uuid,
    coalesce(r2->>'id', 'null'));

  select count(*) into cnt
  from public.global_reports
  where reporter_id = uc and reported_id = ub;
  insert into public.zz_global_check (name, ok, detail)
  values ('and it wrote nothing new', cnt = 1, cnt::text);

  insert into public.zz_global_check (name, ok, detail)
  values ('the first row kept its own category',
    (select category from public.global_reports where id = (r1->>'id')::uuid)
      = 'harassment',
    'unchanged');

  -- The race: two requests that both reach the database. The index is what
  -- refuses the second, so prove the index itself refuses it.
  begin
    insert into public.global_reports (reporter_id, reported_id, category, reason)
    values (uc, ub, 'spam', 'سبب ثالث');
    insert into public.zz_global_check (name, ok, detail)
    values ('a concurrent second insert is refused by the index',
      false, 'the row landed');
  exception when unique_violation then
    insert into public.zz_global_check (name, ok, detail)
    values ('a concurrent second insert is refused by the index',
      true, 'unique_violation');
  end;

  -- =======================================================================
  -- 4. The daily cap
  -- =======================================================================
  -- Five rows for another reporter, so the cap is reached without spending
  -- this suite's other checks.
  insert into public.global_reports (reporter_id, reported_id, category, reason)
  values (ud, ub, 'spam', 'سبب أول'),
         (ud, uc, 'spam', 'سبب ثانٍ'),
         (ud, ue, 'spam', 'سبب ثالث'),
         (ud, uf, 'spam', 'سبب رابع'),
         (ud, uo, 'spam', 'سبب خامس');

  perform set_config('request.jwt.claims',
    json_build_object('sub', ud, 'role', 'authenticated')::text, true);
  begin
    perform public.report_user_global(ua, 'سبب سادس');
    insert into public.zz_global_check (name, ok, detail)
    values ('the sixth report of the day is refused', false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('the sixth report of the day is refused',
      got = 'report_limit', got);
  end;

  -- =======================================================================
  -- 5. A suspended member cannot file
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.admin_penalty_apply(
    'app', null, us, 'suspend', 'إيقاف', '{}'::jsonb, null, null, '7d');

  perform set_config('request.jwt.claims',
    json_build_object('sub', us, 'role', 'authenticated')::text, true);
  begin
    perform public.report_user_global(ub, 'محاولة أثناء الإيقاف');
    insert into public.zz_global_check (name, ok, detail)
    values ('a suspended member cannot file', false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('a suspended member cannot file',
      got = 'account_suspended', got);
  end;
  select count(*) into cnt
  from public.global_reports where reporter_id = us;
  insert into public.zz_global_check (name, ok, detail)
  values ('and nothing was written for them', cnt = 0, cnt::text);

  -- =======================================================================
  -- 6. Who may read it: the app admin, and nobody else
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select count(*) into seen
  from public.admin_report_list(null, 'open')
  where id = (r1->>'id')::uuid and group_id is null;
  insert into public.zz_global_check (name, ok, detail)
  values ('the app admin reads it in the one queue, with no group',
    seen = 1, seen::text);

  -- A group admin has no report queue at all — neither their own group nor
  -- everything. Reports belong to the application administration only.
  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  begin
    perform * from public.admin_report_list(g1, null);
    insert into public.zz_global_check (name, ok, detail)
    values ('a group admin''s own-group queue is refused',
      false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('a group admin''s own-group queue is refused',
      got = 'forbidden', got);
  end;

  begin
    perform public.admin_report_list(null, null);
    insert into public.zz_global_check (name, ok, detail)
    values ('a group admin asking for everything is refused',
      false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('a group admin asking for everything is refused',
      got = 'forbidden', got);
  end;

  begin
    perform public.admin_report_resolve((r1->>'id')::uuid, 'dismissed', 'لا');
    insert into public.zz_global_check (name, ok, detail)
    values ('a group admin cannot settle an app-wide report',
      false, 'no error');
  exception when others then
    get stacked diagnostics got = message_text;
    insert into public.zz_global_check (name, ok, detail)
    values ('a group admin cannot settle an app-wide report',
      got = 'forbidden', got);
  end;

  insert into public.zz_global_check (name, ok, detail)
  values ('no client role may read the table directly',
    not has_table_privilege('authenticated', 'public.global_reports', 'SELECT')
      and not has_table_privilege('anon', 'public.global_reports', 'SELECT'),
    'revoked');

  -- =======================================================================
  -- 7. Settling it, and the trail it leaves
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  row_out := public.admin_report_resolve(
    (r1->>'id')::uuid, 'reviewed', 'نُظر فيه');

  insert into public.zz_global_check (name, ok, detail)
  values ('the app admin settles it with the one call',
    row_out.status = 'reviewed' and row_out.resolution = 'نُظر فيه',
    coalesce(row_out.status, 'null'));

  insert into public.zz_global_check (name, ok, detail)
  values ('the answer carries no group',
    row_out.group_id is null, 'null');

  insert into public.zz_global_check (name, ok, detail)
  values ('the answer names who reviewed it',
    row_out.reviewed_by = ua and row_out.reviewed_at is not null, 'set');

  select count(*) into trail
  from public.app_admin_actions
  where action = 'global_report_resolved'
    and target = ub
    and details->>'report_id' = r1->>'id';
  insert into public.zz_global_check (name, ok, detail)
  values ('the decision is on the app-admin trail', trail = 1, trail::text);

  -- Settled, so it is no longer in the open queue — and a fresh report by the
  -- same member against the same target is possible again (the index only
  -- guards the open one).
  select count(*) into seen
  from public.admin_report_list(null, 'open')
  where id = (r1->>'id')::uuid;
  insert into public.zz_global_check (name, ok, detail)
  values ('a settled report leaves the open queue', seen = 0, seen::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text, true);
  r2 := public.report_user_global(ub, 'حالة جديدة', null, 'spam');
  insert into public.zz_global_check (name, ok, detail)
  values ('and the member may file again once it is settled',
    (r2->>'id')::uuid <> (r1->>'id')::uuid,
    coalesce(r2->>'status', 'null'));

  -- =======================================================================
  -- Clean up
  -- =======================================================================
  delete from public.notifications_log
   where user_id in (ua, uo, ub, uc, ud, us, ue, uf)
      or type = 'report_received';
  delete from public.global_reports
   where reporter_id in (ua, uo, ub, uc, ud, us, ue, uf)
      or reported_id in (ua, uo, ub, uc, ud, us, ue, uf);
  delete from public.penalties
   where target_id in (ua, uo, ub, uc, ud, us, ue, uf);
  delete from public.app_admin_actions
   where admin_id in (ua, uo, ub, uc, ud, us, ue, uf)
      or target in (ua, uo, ub, uc, ud, us, ue, uf);
  delete from public.groups where id = g1;
  delete from auth.users
   where id in (ua, uo, ub, uc, ud, us, ue, uf);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_global_check order by n;

drop table public.zz_global_check;
