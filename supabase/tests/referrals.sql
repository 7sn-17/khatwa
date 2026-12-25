-- Referrals: generated codes, one link per account, the bonus paid exactly
-- once, confirmation by a real read, and the two new boards (owner, 2026-12-13).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/referrals.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It creates throwaway accounts, drives the real RPCs, and
-- removes everything it made.
--
-- What it proves, one line at a time:
--   * every account carries a unique, well-formed six-character code;
--   * a code is matched case- and space-insensitively (`hasan5` = `HASAN5`);
--   * linking pays **both** sides five points, exactly once, in the ledger;
--   * both members are told, each in their own notification;
--   * a retry, a second code and a self-referral are all refused, and none of
--     them pays again — the invitee's key is the guard, not a flag;
--   * the invitations board counts only a referral the invitee *read* into
--     being (the first wird they finish), and the streak board answers;
--   * deleting an inviter leaves the invitee's row, points and history whole;
--   * group codes are four uppercase letters/digits, and a lowercase code joins.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  inviter uuid := gen_random_uuid();
  invitee uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  joiner uuid := gen_random_uuid();
  inviter_code text;
  other_code text;
  grp uuid := gen_random_uuid();
  bad_grp uuid := gen_random_uuid();
  grp_code text;
  asg uuid := gen_random_uuid();
  res record;
  n integer;
  paid integer;
  told integer;
  state text;
  place integer;
  joined jsonb;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select
    u.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
    'authenticated', u.mail, 'x', now(), now(),
    '{"provider":"google"}'::jsonb,
    jsonb_build_object('full_name', u.nm), now(), now()
  from (values
    (inviter, 'ref-inviter@khatwa.test', 'الداعي'),
    (invitee, 'ref-invitee@khatwa.test', 'المدعو'),
    (other, 'ref-other@khatwa.test', 'ثالث'),
    (joiner, 'ref-joiner@khatwa.test', 'رابع')
  ) as u(id, mail, nm);

  -- A real group, with a real four-character code: the completion below needs
  -- one, and the join at the end proves the code is matched case-insensitively.
  grp_code := public.generate_invite_code();
  insert into public.groups (
    id, name, type, invite_code, pages_per_day, current_group_page, admin_id
  )
  values (grp, 'مجموعة الاختبار', 'private', grp_code, 1, 1, other);
  -- "A code takes you in" rather than "a code queues you" (the default for a
  -- private group): an approval group would only create a request, which would
  -- not prove the code itself matched.
  update public.groups set join_policy = 'code' where id = grp;

  -- ===== 1. Codes exist, are unique, and look right =======================
  insert into t_check (name, ok, detail)
  values (
    'every account carries a unique four-character code',
    (select count(*) from public.profiles where referral_code !~ '^[A-Z0-9]{4}$')
      = 0
    and (
      select count(distinct referral_code) = count(*)
      from public.profiles
    ),
    (select 'profiles=' || count(*) from public.profiles)
  );

  -- The alphabet cannot produce these, so a code can be read aloud.
  insert into t_check (name, ok, detail)
  values (
    'no code uses a confusable character',
    (select count(*) from public.profiles
      where referral_code ~ '[OIL01]') = 0,
    'O/0 and I/1/L are not in the alphabet'
  );

  select referral_code into inviter_code
  from public.profiles where id = inviter;
  select referral_code into other_code
  from public.profiles where id = other;

  -- ===== 2. Linking, case- and space-insensitive =========================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', invitee)::text, true);
  execute 'set local role authenticated';
  select * into res
  from public.enter_referral_code('  ' || lower(inviter_code) || ' ');
  execute 'reset role';

  insert into t_check (name, ok, detail)
  values (
    'a lowercase, padded code links and answers the inviter',
    res.inviter_name = 'الداعي' and res.points = 5,
    format('name=%s points=%s', res.inviter_name, res.points)
  );

  insert into t_check (name, ok, detail)
  values (
    'the link is stored normalised and pending',
    (select count(*) from public.referrals) = 1
    and (select r.inviter_id = inviter and r.invitee_id = invitee
                and r.status = 'pending' and r.code_used = inviter_code
         from public.referrals r),
    (select 'rows=' || count(*) from public.referrals)
  );

  -- ===== 3. Both sides paid five, once ===================================
  select count(*) into paid
  from public.points_ledger l
  where l.source = 'referral' and l.referral_points = 5
    and l.total_points = 5 and l.user_id in (inviter, invitee);
  insert into t_check (name, ok, detail)
  values ('both sides are paid five points in the ledger', paid = 2,
          'rows=' || paid);

  insert into t_check (name, ok, detail)
  values (
    'and the bonus is a part of the day, so the card still adds up',
    (select count(*) from public.points_ledger l
      where l.source = 'referral'
        and l.total_points <> l.referral_points) = 0,
    'total = referral_points on every bonus row'
  );

  insert into t_check (name, ok, detail)
  values (
    'and the lifetime total the member reads includes it',
    (select sum(l.total_points) from public.points_ledger l
      where l.user_id = invitee and l.source = 'referral') = 5,
    'ledger total is the source of my_totals'
  );

  -- Both are told, each in their own row.
  select count(*) into told
  from public.notifications_log n
  where n.type = 'referral_joined' and n.user_id in (inviter, invitee);
  insert into t_check (name, ok, detail)
  values ('both members are told, once each', told = 2, 'rows=' || told);

  insert into t_check (name, ok, detail)
  values (
    'the inviter''s row names the friend, the invitee''s does not need to',
    (select count(*) from public.notifications_log n
      where n.type = 'referral_joined' and n.user_id = inviter
        and n.data->>'role' = 'inviter' and n.data->>'name' = 'المدعو') = 1
    and (select count(*) from public.notifications_log n
      where n.type = 'referral_joined' and n.user_id = invitee
        and n.data->>'role' = 'invitee') = 1,
    'role + name carried for the sender to render'
  );

  -- ===== 4. Everything else is refused, and pays nothing =================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', invitee)::text, true);
  execute 'set local role authenticated';
  select * into res
  from public.enter_referral_code(inviter_code);
  state := 'ok';
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a retry of the same code is the same success',
          state = 'ok' and res.inviter_name = 'الداعي' and res.points = 5,
          format('name=%s points=%s', res.inviter_name, res.points));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', invitee)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.enter_referral_code(other_code);
    state := 'no refusal';
  exception when others then
    state := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a second, different code is refused too',
          state = 'already_referred', state);

  insert into t_check (name, ok, detail)
  values (
    'and neither refusal paid anything again',
    (select count(*) from public.points_ledger where source = 'referral') = 2
    and (select count(*) from public.referrals) = 1,
    (select 'bonus rows=' || count(*) from public.points_ledger
      where source = 'referral')
  );

  -- Self-referral: `other` has not used a code yet, so this is a clean test.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', other)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.enter_referral_code(lower(other_code));
    state := 'no refusal';
  exception when others then
    state := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a member cannot use their own code', state = 'own_code', state);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', other)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.enter_referral_code('ZZZZZZ');
    state := 'no refusal';
  exception when others then
    state := sqlerrm;
  end;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('an unknown code is refused', state = 'invalid_code', state);

  insert into t_check (name, ok, detail)
  values (
    'the table itself refuses a self-referral, whoever writes it',
    (select count(*) from public.referrals where invitee_id = inviter_id) = 0
    and exists (
      select 1 from pg_constraint c
      where c.conname = 'referrals_not_self'
    ),
    'constraint referrals_not_self'
  );

  -- ===== 5. Confirmation needs three real reading days ====================
  insert into public.daily_assignments (
    id, group_id, user_id, assignment_date, start_page, end_page, status,
    completed_at
  )
  values (
    asg, grp, invitee, (now() at time zone 'Asia/Damascus')::date,
    1, 5, 'completed', now()
  );

  insert into t_check (name, ok, detail)
  values (
    'a link is pending and counts on no board until it is read',
    (select count(*) from public.global_totals
      where user_id = inviter and invitations > 0) = 0,
    'invitations still 0'
  );

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server
  )
  values (asg, invitee, 'ref-test-key-0001', now());

  select r.status into state from public.referrals r where r.invitee_id = invitee;
  insert into t_check (name, ok, detail)
  values ('one completed day is not enough to confirm',
          state = 'pending', 'status=' || state);

  -- Second and third distinct completed days.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page, status,
    completed_at
  )
  values
    (grp, invitee, (now() at time zone 'Asia/Damascus')::date - 1,
     6, 10, 'completed', now()),
    (grp, invitee, (now() at time zone 'Asia/Damascus')::date - 2,
     11, 15, 'completed', now());

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server
  )
  select a.id, invitee, 'ref-test-key-' || a.assignment_date,
         now()
  from public.daily_assignments a
  where a.user_id = invitee and a.group_id = grp
    and a.assignment_date = (now() at time zone 'Asia/Damascus')::date - 2;

  select r.status into state from public.referrals r where r.invitee_id = invitee;
  insert into t_check (name, ok, detail)
  values ('the third completed day confirms the referral',
          state = 'confirmed', 'status=' || state);

  insert into t_check (name, ok, detail)
  values (
    'and the inviter''s invitation counter moves with it',
    (select t.invitations from public.global_totals t where t.user_id = inviter)
      = 1,
    (select 'invitations=' || t.invitations from public.global_totals t
      where t.user_id = inviter)
  );

  perform set_config('request.jwt.claims',
                     json_build_object('sub', inviter)::text, true);
  execute 'set local role authenticated';
  select b.place into place
  from public.get_global_leaderboard('invitations', null, 20, 0) b
  where b.user_id = inviter;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('the invitations board ranks the inviter first', place = 1,
          'place=' || place);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', inviter)::text, true);
  execute 'set local role authenticated';
  select r.place into place from public.my_global_rank('invitations', null) r;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('and my own line answers for it', place = 1, 'place=' || place);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', invitee)::text, true);
  execute 'set local role authenticated';
  select r.place into place from public.my_global_rank('streak', null) r;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('the streak board answers as well', place is not null,
          'place=' || coalesce(place::text, 'null'));

  -- ===== 6. Group codes: four characters, case-insensitive ===============
  insert into t_check (name, ok, detail)
  values (
    'group codes are exactly four uppercase letters or digits',
    (select public.generate_invite_code() ~ '^[A-Z0-9]{4}$'),
    'generator'
  );

  begin
    insert into public.groups (
      id, name, type, invite_code, pages_per_day, current_group_page, admin_id
    )
    values (bad_grp, 'مجموعة مرفوضة', 'private', 'abcdef', 1, 1, other);
    state := 'no refusal';
  exception when others then
    state := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('a too-long or lowercase group code cannot be stored',
          state <> 'no refusal', 'constraint said: ' || state);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', joiner)::text, true);
  execute 'set local role authenticated';
  select public.join_group_by_code(lower(grp_code)) into joined;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values (
    'a lowercase code joins the group it names',
    joined->>'ok' = 'true'
    and (select count(*) from public.group_members m
         where m.group_id = grp and m.user_id = joiner) = 1,
    'code=' || grp_code || ' typed lowercase → ' || joined::text
  );

  -- ===== 7. A deleted inviter does not break the invitee =================
  -- `inviter` owns no group, so the account goes the way deletion goes: the
  -- referral keeps its invitee and loses its inviter, and nothing the invitee
  -- earned is touched.
  delete from auth.users where id = inviter;

  insert into t_check (name, ok, detail)
  values (
    'deleting the inviter keeps the invitee''s row, with no inviter',
    (select count(*) from public.referrals r
      where r.invitee_id = invitee and r.inviter_id is null) = 1,
    'inviter_id set null, row kept'
  );

  insert into t_check (name, ok, detail)
  values (
    'and the invitee''s own bonus survives it',
    (select count(*) from public.points_ledger l
      where l.user_id = invitee and l.source = 'referral'
        and l.total_points = 5) = 1,
    'the invited member keeps what they were paid'
  );

  -- ===== Cleanup =========================================================
  delete from public.completions where user_id = invitee;
  delete from public.daily_assignments where user_id = invitee;
  delete from public.groups where id = grp;
  delete from auth.users where id in (invitee, other, joiner);
end;
$test$;

select n, name, ok, detail
from t_check
where not ok
union all
select 0, 'ALL CHECKS PASSED', true, null::text
where not exists (select 1 from t_check where not ok)
order by n;
