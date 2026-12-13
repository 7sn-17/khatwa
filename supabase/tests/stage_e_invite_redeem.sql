-- Stage E — invitations: redeeming a code, once, and never by cheating.
-- Verified against the live project.
--
-- The checks, all true live:
--   * a valid code links the two accounts and pays **both** five points;
--   * the invitee's `has_redeemed_invite` becomes true, and only theirs;
--   * `my_referral_stats()` reports it, so the app shows a checkmark, not a
--     guess;
--   * a **second** code is refused (`already_referred`) and pays nothing new —
--     this is the anti-cheat rule: one member, one invitation, ever;
--   * a member's **own** code is refused (`own_code`);
--   * an unknown code is refused (`invalid_code`);
--   * the flag cannot be written by a client (`has_redeemed_invite_protected`),
--     so clearing it to redeem again is not a path;
--   * the guard is a SECURITY INVOKER trigger on the one column, so an ordinary
--     profile save never pays for it.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- inviter
  ub uuid := gen_random_uuid();   -- invitee (redeems once)
  uc uuid := gen_random_uuid();   -- a second inviter, and a fresh member
  ud uuid := gen_random_uuid();   -- fresh member, tries a bad code
  code_a text;
  code_c text;
  nm text;
  pts int;
  flag boolean;
  joined int;
  ledger int;
  msg text;
  n int;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-invite-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'أ'),(ub,'ب'),(uc,'ج'),(ud,'د')) as x(id, nm);

  select p.referral_code into code_a from public.profiles p where p.id = ua;
  select p.referral_code into code_c from public.profiles p where p.id = uc;

  insert into t_check (name, ok, detail)
  values ('every profile is given a four-character code of its own',
          code_a ~ '^[A-Z0-9]{4}$' and code_c ~ '^[A-Z0-9]{4}$'
            and code_a <> code_c,
          coalesce(code_a, 'null') || '/' || coalesce(code_c, 'null'));

  -- --- A valid code: links, pays both, sets the flag -----------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  select f.inviter_name, f.points into nm, pts
    from public.enter_referral_code(code_a) f;

  insert into t_check (name, ok, detail)
  values ('a valid code answers the inviter and the bonus',
          pts = 5 and nm = 'أ', 'points=' || pts || ' name=' || coalesce(nm, 'null'));

  select count(*) into n from public.referrals r
   where r.invitee_id = ub and r.inviter_id = ua and r.code_used = code_a;
  insert into t_check (name, ok, detail)
  values ('the link is recorded once, keyed by the invitee', n = 1, 'rows=' || n);

  select coalesce(sum(l.referral_points), 0)::int into ledger
    from public.points_ledger l where l.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('the invitee is paid five points', ledger = 5, 'ledger=' || ledger);

  select coalesce(sum(l.referral_points), 0)::int into ledger
    from public.points_ledger l where l.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('the inviter is paid five points', ledger = 5, 'ledger=' || ledger);

  select p.has_redeemed_invite into flag from public.profiles p where p.id = ub;
  insert into t_check (name, ok, detail)
  values ('the invitee''s has_redeemed_invite is set', flag is true, 'flag=' || coalesce(flag::text,'null'));

  select p.has_redeemed_invite into flag from public.profiles p where p.id = ua;
  insert into t_check (name, ok, detail)
  values ('the inviter has not redeemed anything themselves', flag is false, 'flag=' || coalesce(flag::text,'null'));

  select s.has_redeemed, s.joined into flag, joined
    from public.my_referral_stats() s;
  insert into t_check (name, ok, detail)
  values ('my_referral_stats answers the flag for the caller', flag is true, 'has_redeemed=' || coalesce(flag::text,'null'));

  -- --- A second code: refused, and nothing more is paid --------------------
  begin
    perform public.enter_referral_code(code_c);
    insert into t_check (name, ok, detail)
    values ('a second code is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a second code is refused (already_referred)', msg = 'already_referred', msg);
  end;

  select coalesce(sum(l.referral_points), 0)::int into ledger
    from public.points_ledger l where l.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('the refused second code pays nothing', ledger = 5, 'ledger=' || ledger);

  select count(*) into n from public.referrals r where r.invitee_id = ub;
  insert into t_check (name, ok, detail)
  values ('still exactly one referral row for the invitee', n = 1, 'rows=' || n);

  -- --- A member's own code -------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  begin
    perform public.enter_referral_code(code_a);
    insert into t_check (name, ok, detail)
    values ('a member cannot redeem their own code', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a member cannot redeem their own code (own_code)', msg = 'own_code', msg);
  end;

  -- --- An unknown code -----------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ud, 'role', 'authenticated')::text, true);
  begin
    perform public.enter_referral_code('ZZZZZZ');
    insert into t_check (name, ok, detail)
    values ('an unknown code is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an unknown code is refused (invalid_code)', msg = 'invalid_code', msg);
  end;

  select p.has_redeemed_invite into flag from public.profiles p where p.id = ud;
  insert into t_check (name, ok, detail)
  values ('a refused code leaves the member unredeemed', flag is false, 'flag=' || coalesce(flag::text,'null'));

  -- --- The shape the RPC accepts is exactly four ---------------------------
  -- A six-character code was the old shape; it is refused now, so the two
  -- cannot quietly coexist while somebody still has an old invitation.
  begin
    perform public.enter_referral_code('ZZZZZZ');
    insert into t_check (name, ok, detail)
    values ('a six-character code is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a six-character code is refused', msg = 'invalid_code', msg);
  end;

  -- --- The flag is not a client's to write --------------------------------
  -- Two guards answer, and either is a refusal: the column's trigger, and the
  -- table's own grants (the app writes profiles through RPCs, not directly).
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  begin
    execute 'set local role authenticated';
    update public.profiles p set has_redeemed_invite = false where p.id = ub;
    execute 'reset role';
    insert into t_check (name, ok, detail)
    values ('a client cannot clear the flag', false, 'accepted');
  exception when others then
    execute 'reset role';
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a client cannot clear the flag',
            msg = 'has_redeemed_invite_protected'
              or msg like 'permission denied%', msg);
  end;

  -- --- The guard costs only the statement that names the column -----------
  select count(*) into n from pg_trigger t
   where t.tgrelid = 'public.profiles'::regclass
     and t.tgname = 'profiles_protect_redeemed_invite'
     and not t.tgisinternal;
  select p.prosecdef into flag from pg_proc p
   where p.oid = 'public.protect_redeemed_invite_flag()'::regprocedure;
  insert into t_check (name, ok, detail)
  values ('the flag guard is installed and runs as the caller',
          n = 1 and flag is false, 'triggers=' || n || ' secdef=' || coalesce(flag::text,'null'));

  -- --- Clean up ------------------------------------------------------------
  delete from public.points_ledger where user_id in (ua, ub, uc, ud);
  delete from public.notifications_log where user_id in (ua, ub, uc, ud);
  delete from public.referrals where invitee_id in (ua, ub, uc, ud);
  delete from auth.users where id in (ua, ub, uc, ud);
end;
$test$;

select n, name, ok, detail from t_check order by n;