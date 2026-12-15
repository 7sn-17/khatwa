-- Batch 12 — the sanction ladder (owner's decisions, 2026-12-15).
--
-- Proves exactly what the decisions ask for, and nothing weaker:
--
--   * a preset becomes a server-computed window (`mute` 24h/7d, `group_ban`
--     7d/30d, `app_ban`/`suspend` 7d/30d) and a call that names no preset keeps
--     the old indefinite behaviour, so a shipped client still resolves;
--   * a client-supplied `p_ends_at` is **refused** by name, and a preset the
--     type does not own is refused too — an arbitrary window cannot be set;
--   * a suspended member is stopped **server-side** in every listed write
--     (finishing, bidding, encouraging, reporting, suggestions, redeeming,
--     creating/joining a group, a profile edit) with the one stable code
--     `account_suspended`, and **nothing is written** when it happens;
--   * reading is untouched: the wird view, the group day view and the boards
--     all still answer for that member;
--   * overlapping sanctions each keep their own row: a second mute does not
--     replace the first, a ban beside a mute is separate, and lifting one never
--     lifts another;
--   * an expired sanction stops restricting but is never erased (`active` stays
--     true, the server's `expired` verdict is what the app reads);
--   * the role boundaries are unchanged — a group admin still cannot suspend
--     anyone, cannot touch another group, and cannot act on an admin or the
--     owner; app-wide is the app admin's alone;
--   * every read that shows a sanction carries the server's own clock.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_ladder_check;
create table public.zz_ladder_check (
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
  ua2 uuid := gen_random_uuid();  -- a second admin of g1
  um uuid := gen_random_uuid();   -- plain member of g1 (an actor, never suspended)
  uw uuid := gen_random_uuid();   -- the member who will be suspended
  ux uuid := gen_random_uuid();   -- owner of g2
  uz uuid := gen_random_uuid();   -- the target of the app_ban preset check
  us uuid := gen_random_uuid();   -- suspended only, never muted (nudge check)
  g1 uuid;
  g2 uuid;
  a_uw public.daily_assignments;
  a_um public.daily_assignments;
  pen public.penalties;
  mute_a public.penalties;
  mute_b public.penalties;
  ban public.penalties;
  sus public.penalties;
  sugg uuid;
  code2 text;
  got text;
  msg text;
  n int;
  b boolean;
  muted boolean;
  ts timestamptz;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-ladder-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير التطبيق'),(uo,'مالك'),(ug,'مشرف'),(ua2,'مشرف٢'),
               (um,'عضو'),(uw,'الموقوف'),(ux,'مالك٢'),(uz,'مبعد'),(us,'موقوف فقط'))
    as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('قواعد', 10, 'private')).id;
  perform public.set_group_settings(g1, null, true, null, null);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ux, 'role', 'authenticated')::text, true);
  g2 := (public.create_group('ثانية', 5, 'private')).id;
  code2 := (select invite_code from public.groups where id = g2);

  insert into public.group_members (group_id, user_id, role) values
    (g1, ug, 'admin'),
    (g1, ua2, 'admin'),
    (g1, um, 'member'),
    (g1, us, 'member'),
    (g1, uw, 'member'),
    (g2, um, 'member');

  -- A wird each for the member who will be suspended and for the actor.
  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g1, uw, (now() at time zone 'Asia/Damascus')::date, 11, 20)
  returning * into a_uw;

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g1, um, (now() at time zone 'Asia/Damascus')::date, 21, 30)
  returning * into a_um;

  -- A suggestion to like (owned by the actor).
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  sugg := (public.create_suggestion('فكرة جديدة للتطبيق', 'تفاصيل كافية عن الفكرة', 'new_feature')
             ->> 'id')::uuid;

  update public.group_members set personal_streak = 7
   where group_id = g1 and user_id = uw;

  -- =======================================================================
  -- 1. A preset is a real, server-computed window
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);

  pen := public.admin_penalty_apply(
    'group', g1, uw, 'mute', 'كفى إزعاجاً', '{}'::jsonb, null, null, '24h');
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a mute preset of 24h lands about a day out',
    pen.ends_at > now() + interval '23 hours'
      and pen.ends_at < now() + interval '25 hours',
    coalesce(pen.ends_at::text, 'null'));

  mute_a := public.admin_penalty_apply(
    'group', g1, uw, 'mute', 'إزعاج ثانٍ', '{}'::jsonb, null, null, '7d');
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a mute preset of 7d lands about a week out',
    mute_a.ends_at > now() + interval '6 days 23 hours'
      and mute_a.ends_at < now() + interval '7 days 1 hour',
    coalesce(mute_a.ends_at::text, 'null'));

  -- An app admin names the app-scoped windows.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  ban := public.admin_penalty_apply(
    'app', null, uz, 'app_ban', 'قرار تطبيق عام', '{}'::jsonb, null, null, '30d');
  insert into public.zz_ladder_check (name, ok, detail)
  values ('an app_ban preset of 30d lands about a month out',
    ban.ends_at > now() + interval '29 days 23 hours'
      and ban.ends_at < now() + interval '30 days 1 hour',
    coalesce(ban.ends_at::text, 'null'));

  -- A call that names no preset keeps the old indefinite behaviour.
  pen := public.admin_penalty_apply('app', null, ux, 'warning', 'تنبيه فقط');
  insert into public.zz_ladder_check (name, ok, detail)
  values ('no preset named stays indefinite, as a shipped call would',
    pen.ends_at is null, coalesce(pen.ends_at::text, 'null'));

  -- =======================================================================
  -- 2. The window belongs to the server, never the caller
  -- =======================================================================
  begin
    perform public.admin_penalty_apply(
      'group', g1, uw, 'mute', 'نافذة يدوية', '{}'::jsonb,
      now() + interval '3 days');
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a client-supplied ends_at is refused by name',
    got = 'preset_required', got);

  begin
    perform public.admin_penalty_apply(
      'group', g1, uw, 'mute', 'مدة غير معروفة', '{}'::jsonb, null, null, '3d');
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('an unknown preset is refused', got = 'invalid_preset', got);

  begin
    perform public.admin_penalty_apply(
      'app', null, uw, 'warning', 'نافذة على تنبيه', '{}'::jsonb, null, null, '7d');
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a preset a type does not own is refused',
    got = 'invalid_preset', got);

  -- =======================================================================
  -- 3. A suspension stops every listed write, server-side
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  sus := public.admin_penalty_apply(
    'app', null, uw, 'suspend', 'إيقاف مؤقت عن التفاعل', '{}'::jsonb,
    null, null, '7d');

  select public.is_suspended(uw) into b;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the suspension really holds the member back', b, b::text);

  -- The actor is never suspended: the guard reads the caller, not the target.
  select public.is_suspended(um) into b;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('an unrelated member is untouched', not b, b::text);

  -- --- finishing the wird -------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', uw, 'role', 'authenticated')::text, true);

  select count(*) into n from public.points_ledger where user_id = uw;

  begin
    perform public.complete_wird(a_uw.id, 'ladder-block-wird', now());
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('finishing the wird is refused with the stable code',
    got = 'account_suspended', got);

  select count(*) into n from public.completions
   where assignment_id = a_uw.id;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('no completion row was written', n = 0, n::text);

  select count(*) into n from public.points_ledger where user_id = uw;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the refused finish moved no points', n = 0, n::text);

  select personal_streak into n from public.group_members
   where group_id = g1 and user_id = uw;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the refused finish left the streak alone', n = 7, n::text);

  -- --- bidding ------------------------------------------------------------
  begin
    perform public.place_bid(a_uw.id, 5);
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('placing a bid is refused', got = 'account_suspended', got);

  select count(*) into n from public.bids where user_id = uw;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('no bid row was written', n = 0, n::text);

  -- --- encouraging another member -----------------------------------------
  -- A separate member who is suspended and *not* muted: `nudge_member` refuses
  -- a muted sender one step earlier (an older rule that stays), so only a
  -- mute-free member can prove the suspension guard itself.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.admin_penalty_apply(
    'app', null, us, 'suspend', 'إيقاف بلا إسكات', '{}'::jsonb,
    null, null, '7d');
  perform set_config('request.jwt.claims',
    json_build_object('sub', us, 'role', 'authenticated')::text, true);

  begin
    perform public.nudge_member(g1, um);
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('nudging a member is refused', got = 'account_suspended', got);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uw, 'role', 'authenticated')::text, true);

  -- --- reporting a member -------------------------------------------------
  begin
    perform public.report_member(g1, um, 'سب', 'تفاصيل', 'other');
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('reporting a member is refused', got = 'account_suspended', got);

  select count(*) into n from public.reports where reporter_id = uw;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('no report row was written', n = 0, n::text);

  -- --- suggestions and their likes ---------------------------------------
  begin
    perform public.create_suggestion('اقتراح جديد للتطبيق', 'تفاصيل كافية عن الاقتراح', 'new_feature');
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('writing a suggestion is refused', got = 'account_suspended', got);

  begin
    perform public.toggle_suggestion_like(sugg);
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('liking a suggestion is refused', got = 'account_suspended', got);

  -- --- creating and joining a group --------------------------------------
  begin
    perform public.create_group('مجموعة جديدة', 5, 'private');
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('creating a group is refused', got = 'account_suspended', got);

  -- `join_group_by_code` carries a refusal two ways depending on the group's join
  -- policy — a jsonb `error`, or a raised code on the approval path — so both
  -- shapes are read here.
  got := null;
  begin
    got := public.join_group_by_code(code2) ->> 'error';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('joining a group by code is refused', got = 'account_suspended', got);

  select count(*) into n from public.group_members
   where group_id = g2 and user_id = uw;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the refused join left no membership row', n = 0, n::text);

  -- --- redeeming an invitation -------------------------------------------
  begin
    insert into public.referrals (invitee_id, inviter_id, code_used)
    values (uw, um, (select referral_code from public.profiles where id = um));
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('redeeming an invitation is refused',
    got = 'account_suspended', got);

  -- --- editing the profile -------------------------------------------------
  begin
    update public.profiles set display_name = 'اسم جديد' where id = uw;
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('editing the profile is refused', got = 'account_suspended', got);

  select display_name into got from public.profiles where id = uw;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the refused profile edit changed nothing',
    got = 'الموقوف', got);

  -- --- reading is untouched ----------------------------------------------
  select count(*) into n from public.my_today_assignment(g1);
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the suspended member still reads today''s wird', n >= 1, n::text);

  select count(*) into n from public.group_day_view(g1);
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the suspended member still reads the group day view',
    n >= 1, n::text);

  select count(*) into n from public.get_global_leaderboard();
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the boards still answer', n >= 0, n::text);

  select (public.my_sanction_state() ->> 'suspended')::boolean into b;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the member''s own state says suspended', b, b::text);

  select (public.my_sanction_state() ->> 'server_now')::timestamptz into ts;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the member''s own state carries the server clock',
    ts > now() - interval '1 minute' and ts < now() + interval '1 minute',
    coalesce(ts::text, 'null'));

  -- =======================================================================
  -- 4. Overlapping sanctions are separate rows
  -- =======================================================================
  select public.is_muted(g1, uw) into b;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a live mute restricts', b, b::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  mute_b := public.admin_penalty_apply(
    'group', g1, uw, 'mute', 'إسكات ثالث', '{}'::jsonb, null, null, '24h');

  select count(*) into n from public.penalties
   where target_id = uw and type = 'mute' and active;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a second mute is its own row, not a replacement', n = 3, n::text);

  perform public.admin_penalty_lift(mute_a.id, 'رفع أحدهما');

  select public.is_muted(g1, uw) into b;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('lifting one mute leaves the other in force', b, b::text);

  -- A group ban beside a mute: both hold, and one lift never lifts the other.
  pen := public.admin_penalty_apply(
    'group', g1, uw, 'group_ban', 'حظر مؤقت', '{}'::jsonb, null, null, '7d');
  select m.is_banned into b from public.group_members m
   where m.group_id = g1 and m.user_id = uw;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a group ban applies beside the mute', b, b::text);

  perform public.admin_penalty_lift(pen.id, 'رفع الحظر');
  select m.is_banned into b from public.group_members m
   where m.group_id = g1 and m.user_id = uw;
  select public.is_muted(g1, uw) into muted;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('lifting the ban lifted only the ban, not the mute',
    not b and muted, b::text || '/' || muted::text);

  -- =======================================================================
  -- 5. An expired sanction stops restricting, but is never erased
  -- =======================================================================
  update public.penalties
     set starts_at = now() - interval '2 days',
         ends_at   = now() - interval '1 day'
   where id = sus.id;

  select public.is_suspended(uw) into b;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('an expired suspension no longer restricts', not b, b::text);

  -- And the member can act again with no intervention.
  --
  -- (The mute is still in force, so this asserts the *suspend* ended, not that
  -- every sanction did. A fresh wird is issued first: the group ban above
  -- removed that day's pending assignment, exactly as the schema says it does.)
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  delete from public.daily_assignments
   where group_id = g1 and user_id = uw
     and assignment_date = (now() at time zone 'Asia/Damascus')::date;
  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g1, uw, (now() at time zone 'Asia/Damascus')::date, 41, 50)
  returning * into a_uw;
  perform set_config('request.jwt.claims',
    json_build_object('sub', uw, 'role', 'authenticated')::text, true);

  begin
    perform public.complete_wird(a_uw.id, 'ladder-after-expiry', now());
    got := 'completed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the member can finish the wird once the suspension lapses',
    got = 'completed', got);

  -- The record is intact: still there, still active, and the server says
  -- expired.
  select count(*) into n from public.penalties
   where id = sus.id and active and ends_at <= now();
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the expired suspension is still recorded and still active', n = 1, n::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uw, 'role', 'authenticated')::text, true);
  select (p ->> 'expired')::boolean, p ->> 'active'
    into b, got
  from jsonb_array_elements(
         public.member_profile_summary(g1, null) -> 'penalties') p
  where (p ->> 'id') = sus.id::text;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('its history row reads expired, not erased',
    b and got = 'true', coalesce(b::text,'-') || '/' || coalesce(got,'null'));

  -- =======================================================================
  -- 6. The role boundaries are exactly what they were
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);

  begin
    perform public.admin_penalty_apply(
      'app', null, um, 'suspend', 'محاولة مشرف', '{}'::jsonb, null, null, '7d');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a group admin cannot suspend anyone', got = '42501', got);

  begin
    perform public.admin_penalty_apply(
      'group', g1, uo, 'mute', 'محاولة على المالك', '{}'::jsonb, null, null, '24h');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a group admin cannot sanction the owner', got = '42501', got);

  begin
    perform public.admin_penalty_apply(
      'group', g1, ua2, 'mute', 'محاولة على مشرف', '{}'::jsonb, null, null, '24h');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a group admin cannot sanction another admin', got = '42501', got);

  begin
    perform public.admin_penalty_apply(
      'group', g2, um, 'mute', 'مجموعة أخرى', '{}'::jsonb, null, null, '24h');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a group admin cannot reach another group', got = '42501', got);

  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_penalty_apply(
      'group', g1, uw, 'mute', 'عضو عادي', '{}'::jsonb, null, null, '24h');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('a regular member cannot apply a penalty at all',
    got = '42501', got);

  -- The app admin may, app-wide, with a preset.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  begin
    pen := public.admin_penalty_apply(
      'app', null, ux, 'suspend', 'قرار تطبيق عام ثانٍ', '{}'::jsonb,
      null, null, '7d');
    got := 'applied';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the app admin suspends app-wide', got = 'applied', got);

  -- Every read that names a penalty carries the clock.
  select l.server_now into ts from public.admin_penalty_list(null, uw, null) l
   limit 1;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the penalties list carries the server clock',
    ts is not null and ts > now() - interval '1 minute',
    coalesce(ts::text, 'null'));

  select (public.member_profile_summary(null, uw) ->> 'server_now')::timestamptz
    into ts;
  insert into public.zz_ladder_check (name, ok, detail)
  values ('the member sheet carries the server clock',
    ts is not null and ts > now() - interval '1 minute',
    coalesce(ts::text, 'null'));

  -- =======================================================================
  -- Clean up
  -- =======================================================================
  delete from public.notifications_log
   where user_id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
  delete from public.penalties
   where target_id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
  delete from public.reports
   where reporter_id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
  delete from public.suggestions where id = sugg;
  delete from public.completions
   where assignment_id in (a_uw.id, a_um.id);
  delete from public.bids where user_id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
  delete from public.points_ledger where user_id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
  delete from public.referrals
   where invitee_id in (ua, uo, ug, ua2, um, uw, ux, uz, us)
      or inviter_id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
  delete from public.groups where id in (g1, g2);
  delete from public.app_admin_actions
   where target in (ua, uo, ug, ua2, um, uw, ux, uz, us)
      or admin_id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
  delete from auth.users where id in (ua, uo, ug, ua2, um, uw, ux, uz, us);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_ladder_check order by n;

drop table public.zz_ladder_check;
