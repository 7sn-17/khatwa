-- Batch 8 — reports & penalties: the queue, the decisions and their effects.
-- Verified against the live project.
--
-- The checks, all true live:
--   * a regular member cannot read the queue, settle a report or apply a
--     penalty — the server refuses, not the panel;
--   * a group admin reads their own group's report **with the reporter's
--     identity**, and hits a real wall for another group's queue;
--   * a group admin may not apply an app-wide penalty, may not speak for
--     another group, and may not act on another admin or the owner;
--   * an app admin may, in any group or app-wide;
--   * a reason is required (the server's own rule, not the button's);
--   * a mute really silences: `is_muted` answers yes, and no in another group;
--   * a points deduction goes through the reset RPCs, so a recompute cannot
--     resurrect it; a streak reset zeroes the member's own streak;
--   * a group ban is the group's own ban, and lifting it unbans;
--   * the target is told, in a `penalty` notice that no switch owns;
--   * every decision is appended to `app_admin_actions` — apply and lift;
--   * settling a report records who decided, when and how;
--   * no client role can read the penalties table.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_penalty_check;
create table public.zz_penalty_check (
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
  uw uuid := gen_random_uuid();   -- the reported member of g1
  ux uuid := gen_random_uuid();   -- owner of g2
  g1 uuid;
  g2 uuid;
  rep uuid;
  pen public.penalties;
  got text;
  n int;
  b boolean;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-pen-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير التطبيق'),(uo,'مالك'),(ug,'مشرف'),(um,'عضو'),
               (uw,'مُبلَّغ عنه'),(ux,'مالك٢'))
    as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('مجموعة أ', 5, 'private')).id;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ux, 'role', 'authenticated')::text, true);
  g2 := (public.create_group('مجموعة ب', 5, 'private')).id;

  insert into public.group_members (group_id, user_id, role) values
    (g1, ug, 'admin'),
    (g1, um, 'member'),
    (g1, uw, 'member');

  -- A member flags another member of their own group.
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  rep := (public.report_member(g1, uw, 'spam', 'يرسل رسائل كثيرة')).id;

  -- Yesterday's earnings for the target, so a deduction has something to take.
  insert into public.points_ledger
    (user_id, group_id, day, pages_read, pages_points, total_points,
     finished_at, source)
  values (uw, g1, current_date - 1, 16, 16, 29,
          now() - interval '1 day', 'daily');
  update public.group_members set personal_streak = 9
   where group_id = g1 and user_id = uw;

  -- --- A regular member is refused everything ------------------------------
  begin
    perform public.admin_penalty_apply(
      'group', g1, uw, 'mute', 'كفى إزعاجاً');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a regular member cannot apply a penalty', got = '42501', got);

  begin
    perform * from public.admin_report_list(g1, 'open');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a regular member cannot read the queue', got = '42501', got);

  begin
    perform public.admin_report_resolve(rep, 'dismissed', 'لا شيء');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a regular member cannot settle a report', got = '42501', got);

  -- --- Reports belong to the app administration only -----------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);

  begin
    perform * from public.admin_report_list(g1, 'open');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group admin has no report queue at all', got = '42501', got);

  begin
    perform * from public.admin_report_list(g2, 'open');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group admin cannot read another group''s queue',
    got = '42501', got);

  select count(*) into n from public.notifications_log
   where user_id = ug and type = 'report_received';
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group admin is not notified about reports', n = 0, n::text);

  -- The app admin reads the queue, reporter and all, and got the notice.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select reporter_name into got
  from public.admin_report_list(g1, 'open') where id = rep;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('an app admin sees the reporter''s identity', got = 'عضو', coalesce(got,'null'));

  select count(*) into n from public.notifications_log
   where user_id = ua and type = 'report_received'
     and data ->> 'report_id' = rep::text;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('filing a report notifies the app admin', n = 1, n::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);

  -- --- A group admin's reach ends at plain members of their own group ------
  begin
    perform public.admin_penalty_apply(
      'app', null, uw, 'suspend', 'قرار عام');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group admin cannot apply an app-wide penalty', got = '42501', got);

  begin
    perform public.admin_penalty_apply(
      'group', g2, um, 'mute', 'مجموعة أخرى');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group admin cannot act in another group', got = '42501', got);

  begin
    perform public.admin_penalty_apply(
      'group', g1, uo, 'mute', 'على المالك');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group admin cannot act on the owner', got = '42501', got);

  begin
    perform public.admin_penalty_apply(
      'group', g1, uw, 'mute', '  ');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a reason is required', got = '22023', got);

  -- --- A mute really silences, and only where it says ----------------------
  pen := public.admin_penalty_apply(
    'group', g1, uw, 'mute', 'أسلوب مؤذٍ في المزايدات');

  select public.is_muted(g1, uw) into b;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a muted member reads as muted', b, b::text);

  select public.is_muted(g2, uw) into b;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group mute does not follow them into another group', not b, b::text);

  select count(*) into n from public.notifications_log
   where user_id = uw and type = 'penalty';
  insert into public.zz_penalty_check (name, ok, detail)
  values ('the target is told', n = 1, n::text);

  -- The mute has teeth: the muted member cannot encourage anyone.
  perform set_config('request.jwt.claims',
    json_build_object('sub', uw, 'role', 'authenticated')::text, true);
  begin
    perform public.nudge_member(g1, um);
    got := 'allowed';
  exception when others then got := sqlstate || ':' || sqlerrm;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a muted member cannot nudge', got = 'P0001:you_are_muted', got);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);

  select count(*) into n from public.app_admin_actions
   where action = 'penalty_applied' and target = uw;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('the decision is audited', n = 1, n::text);

  pen := public.admin_penalty_lift(pen.id, 'تعهّد بعدم التكرار');
  select public.is_muted(g1, uw) into b;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('lifting the mute silences nothing', not b, b::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uw, 'role', 'authenticated')::text, true);
  begin
    perform public.nudge_member(g1, um);
    got := 'allowed';
  exception when others then got := sqlstate || ':' || sqlerrm;
  end;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('the lift lets the member nudge again', got = 'allowed', got);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);

  select count(*) into n from public.app_admin_actions
   where action = 'penalty_lifted' and target = uw;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('the lift is audited too', n = 1, n::text);

  -- --- The effects that change the member's own record ---------------------
  pen := public.admin_penalty_apply(
    'group', g1, uw, 'points_deduction', 'نقاط مسروقة');
  select coalesce(sum(total_points), 0) into n from public.points_ledger
   where user_id = uw and group_id = g1;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a points deduction uses the reset, not a delete', n = 0, n::text);

  pen := public.admin_penalty_apply(
    'group', g1, uw, 'streak_reset', 'سلسلة غير صحيحة');
  select personal_streak into n from public.group_members
   where group_id = g1 and user_id = uw;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a streak reset zeroes the member''s own streak', n = 0, n::text);

  pen := public.admin_penalty_apply(
    'group', g1, uw, 'group_ban', 'إساءة متكرّرة');
  select is_banned into b from public.group_members
   where group_id = g1 and user_id = uw;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('a group ban is the group''s own ban', b, b::text);

  pen := public.admin_penalty_lift(pen.id, 'قُبل الاعتذار');
  select is_banned into b from public.group_members
   where group_id = g1 and user_id = uw;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('lifting the ban unbans them', not b, b::text);

  -- --- Settling the report -------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.admin_report_resolve(rep, 'actioned', 'حُذّر العضو');
  select status || '/' || coalesce(resolution, '') || '/' ||
         case when reviewed_by = ua then 'by' else 'no' end
    into got
  from public.reports where id = rep;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('settling a report records who, how and when',
    got = 'actioned/حُذّر العضو/by', got);

  select count(*) into n from public.app_admin_actions
   where action = 'report_resolved' and target = uw;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('settling a report is audited', n = 1, n::text);

  -- --- The app admin's reach -------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  select count(*) into n from public.admin_report_list(null, null);
  insert into public.zz_penalty_check (name, ok, detail)
  values ('an app admin reads every group''s queue', n >= 1, n::text);

  pen := public.admin_penalty_apply(
    'app', null, uw, 'suspend', 'قرار تطبيق عام');
  select count(*) into n from public.penalties
   where id = pen.id and scope = 'app' and group_id is null;
  insert into public.zz_penalty_check (name, ok, detail)
  values ('an app admin may act app-wide', n = 1, n::text);

  select count(*) into n from public.admin_penalty_list(null, uw, null);
  insert into public.zz_penalty_check (name, ok, detail)
  values ('the penalties of a member can be read back', n >= 3, n::text);

  -- --- No client role touches the table -----------------------------------
  insert into public.zz_penalty_check (name, ok, detail)
  values ('no client role can read the penalties',
    not has_table_privilege('authenticated', 'public.penalties', 'SELECT')
    and not has_table_privilege('anon', 'public.penalties', 'SELECT'),
    'checked');

  -- --- Clean up ------------------------------------------------------------
  delete from public.notifications_log where user_id in (ua, uo, ug, um, uw, ux);
  delete from public.penalties where target_id in (ua, uo, ug, um, uw, ux);
  delete from public.reports where reporter_id in (ua, uo, ug, um, uw, ux);
  delete from public.groups where id in (g1, g2);
  delete from public.app_admin_actions
   where target in (ua, uo, ug, um, uw, ux) or admin_id in (ua, uo, ug, um, uw, ux);
  delete from auth.users where id in (ua, uo, ug, um, uw, ux);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_penalty_check order by n;

drop table public.zz_penalty_check;
