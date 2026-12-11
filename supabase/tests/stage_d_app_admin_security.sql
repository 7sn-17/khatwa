-- Live verification: the app-admin hardening, and the two new admin messages.
-- Expect: 0 failing.
create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  pa uuid := gen_random_uuid();   -- the app admin (not a member of any group)
  ga uuid := gen_random_uuid();   -- group g's admin
  ga2 uuid := gen_random_uuid();  -- group g's second admin
  gb uuid := gen_random_uuid();   -- the other group's admin
  m1 uuid := gen_random_uuid();   -- a member of g
  m2 uuid := gen_random_uuid();   -- a member of g2
  bn uuid := gen_random_uuid();   -- a banned member of g
  out1 uuid := gen_random_uuid(); -- in no group at all
  g uuid := gen_random_uuid();
  g2 uuid := gen_random_uuid();
  req uuid;
  req2 uuid;
  admins int;
  n int;
  i int;
  k int;
  u uuid;
  msg text;
  ok boolean;
  warn_id uuid;
  aud uuid;
begin
  -- ---- fixtures ------------------------------------------------------------
  foreach u in array array[pa, ga, ga2, gb, m1, m2, bn, out1] loop
    insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
      email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
      created_at, updated_at)
    values (u, '00000000-0000-0000-0000-000000000000', 'authenticated',
      'authenticated', 'sb-sec-' || u || '@khatwa.test', 'x', now(), now(),
      jsonb_build_object('provider', 'google'),
      jsonb_build_object('full_name', 'عضو'), now(), now());
    insert into public.profiles (id, display_name) values (u, 'عضو')
      on conflict (id) do update set display_name = excluded.display_name;
  end loop;
  -- Runs as the platform role, which is exactly what the trigger allows.
  update public.profiles set is_app_admin = true where id = pa;
  update public.profiles set display_name = 'حسن المحمد' where id = pa;

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id, max_members)
  values
    (g, 'مجموعة الأمان', 'private', 'code', '770011', 5, ga, 10),
    (g2, 'مجموعة أخرى', 'private', 'code', '770022', 5, gb, 10);

  insert into public.group_members (group_id, user_id, role) values
    (g, ga, 'admin'), (g, ga2, 'admin'), (g, m1, 'member'),
    (g2, gb, 'admin'), (g2, m2, 'member');
  insert into public.group_members (group_id, user_id, role, is_banned)
  values (g, bn, 'member', true);

  -- One hour older than the request the audit section creates, so "the group's
  -- latest request" is unambiguous inside this single transaction.
  insert into public.member_limit_requests
    (group_id, requested_by, current_limit, requested_limit, reason, created_at)
  values (g, ga, 10, 15, 'العائلة كبيرة ونريد إضافة الأقارب',
          now() - interval '1 hour')
  returning id into req;

  -- =========================================================================
  -- A. profiles.is_app_admin — protected on every client path
  -- =========================================================================

  -- The column grant is the first lock: a client cannot name the column at all.
  select count(*) into n
  from information_schema.column_privileges
  where table_schema = 'public' and table_name = 'profiles'
    and column_name = 'is_app_admin'
    and privilege_type in ('UPDATE', 'INSERT')
    and grantee in ('anon', 'authenticated');
  insert into t_check (name, ok, detail) values
    ('no client role holds UPDATE/INSERT on is_app_admin', n = 0,
     'grants=' || n);

  -- The trigger is the second lock: even WITH the grant, a non-privileged role
  -- cannot flip it. The grant is added only for this check, then removed.
  select count(*) into n from pg_trigger t join pg_class c on c.oid = t.tgrelid
   where c.relname = 'profiles' and t.tgname = 'profiles_protect_app_admin'
     and not t.tgisinternal;
  insert into t_check (name, ok, detail) values
    ('the flag trigger exists on profiles', n = 1, 'triggers=' || n);

  grant update (is_app_admin) on public.profiles to authenticated;
  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    update public.profiles set is_app_admin = true where id = m1;
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  revoke update (is_app_admin) on public.profiles from authenticated;
  insert into t_check (name, ok, detail) values
    ('a client bumping its own flag is refused by the trigger',
     msg = 'is_app_admin_protected', 'raised=' || msg);

  -- A normal profile save must still work (the trigger fires only on the flag).
  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    update public.profiles set display_name = 'اسم جديد' where id = m1;
    msg := 'OK';
  exception when others then msg := 'ERROR: ' || sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an ordinary profile save is unaffected', msg = 'OK', msg);

  -- =========================================================================
  -- B. every app-admin RPC refuses a non-admin with `forbidden`
  -- =========================================================================

  select count(*) into n
  from pg_proc p join pg_namespace nn on nn.oid = p.pronamespace
  where nn.nspname = 'public'
    and p.proname in ('admin_member_limit_requests', 'admin_ban_user',
      'admin_unban_user', 'admin_ban_ip', 'admin_unban_ip',
      'review_member_limit_request')
    and pg_get_functiondef(p.oid) like '%raise exception ''forbidden''%';
  insert into t_check (name, ok, detail) values
    ('all six app-admin RPCs carry the forbidden guard', n = 6, 'guarded=' || n);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.admin_member_limit_requests('pending');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('admin_member_limit_requests → forbidden', msg = 'forbidden',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.review_member_limit_request(req, 'approved', 15, null);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('review_member_limit_request → forbidden', msg = 'forbidden',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_ban_user(m2, 'سوء استخدام');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('admin_ban_user → forbidden', msg = 'forbidden', 'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_unban_user(m2);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('admin_unban_user → forbidden', msg = 'forbidden', 'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_ban_ip('10.9.9.9', 'سبب');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('admin_ban_ip → forbidden', msg = 'forbidden', 'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_unban_ip('10.9.9.9');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('admin_unban_ip → forbidden', msg = 'forbidden', 'raised=' || msg);

  -- `my_app_admin` is the one that answers instead of raising.
  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.my_app_admin() into ok;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('my_app_admin answers false for a non-admin (never raises)', ok is false,
     'value=' || ok);

  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.my_app_admin() into ok;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('my_app_admin answers true for the app admin', ok is true, 'value=' || ok);

  -- =========================================================================
  -- C. member_limit_requests — no client role reads the table directly
  -- =========================================================================
  foreach u in array array[ga, gb, m1, pa] loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', u, 'role', 'authenticated')::text, true);
    execute 'set local role authenticated';
    begin
      select count(*) into i from public.member_limit_requests;
    exception when others then i := -1; msg := sqlerrm;
    end;
    execute 'reset role';
    insert into t_check (name, ok, detail) values
      ('direct table read returns nothing for ' || left(u::text, 8),
       i = 0 or i = -1, 'rows=' || i || ' ' || coalesce(msg, ''));
    msg := null;
  end loop;

  -- The requesting admin sees their own; a different admin sees nothing.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select count(*) into i from public.my_member_limit_request(g);
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the group admin reads back their own request', i = 1, 'rows=' || i);

  -- The second admin of the SAME group reads the group's request too.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ga2, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select count(*) into i from public.my_member_limit_request(g);
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the group''s other admin sees the group request', i = 1, 'rows=' || i);

  -- Another group's admin is refused outright, and so is a plain member.
  perform set_config('request.jwt.claims',
    json_build_object('sub', gb, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.my_member_limit_request(g);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('another group''s admin is refused the read', msg = 'forbidden',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.my_member_limit_request(g);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a plain member is refused the read', msg = 'forbidden',
     'raised=' || msg);

  -- The overview carries the request for the admin, and nothing for a member.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ga2, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select o.limit_request_status into msg from public.group_admin_overview(g) o;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the admin overview carries the request', msg = 'pending',
     'status=' || coalesce(msg, '(null)'));

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select coalesce(o.limit_request_status, '(null)') into msg
    from public.group_admin_overview(g) o;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a member overview carries no request', msg = '(null)',
     'status=' || msg);

  -- The app admin sees the queue through the verified RPC.
  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select count(*) into i from public.admin_member_limit_requests('pending');
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the app admin reads the queue through the RPC', i = 1, 'rows=' || i);

  -- =========================================================================
  -- D. the panel's rules are the server's rules
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.review_member_limit_request(req, 'rejected');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a reasonless rejection is refused', msg = 'reason_required',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.review_member_limit_request(req, 'approved', 999, null);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an out-of-range final limit is refused', msg = 'invalid_limit',
     'raised=' || msg);

  -- =========================================================================
  -- E. the audit trail — one row per decision, and append-only
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.review_member_limit_request(req, 'approved', 15, null);
  execute 'reset role';

  insert into public.member_limit_requests
    (group_id, requested_by, current_limit, requested_limit, reason)
  values (g, ga, 15, 20, 'نريد مساحة أكبر للأقارب القادمين')
  returning id into req2;

  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.review_member_limit_request(req2, 'rejected', null,
    'الحد الأقصى في الوقت الحالي لا يسمح');
  execute 'reset role';

  select count(*) into n from public.app_admin_actions where admin_id = pa;
  select count(*) into i from public.app_admin_actions
    where admin_id = pa and action = 'limit_approved' and target = req;
  select count(*) into k from public.app_admin_actions
    where admin_id = pa and action = 'limit_rejected' and target = req2;
  insert into t_check (name, ok, detail) values
    ('one approve + one reject leaves exactly two audit rows',
     n = 2 and i = 1 and k = 1,
     'total=' || n || ' approved=' || i || ' rejected=' || k);

  -- The trail is invisible and untouchable to every client role, by grant.
  select count(*) into n
  from information_schema.role_table_grants
  where table_schema = 'public' and table_name = 'app_admin_actions'
    and grantee in ('anon', 'authenticated');
  insert into t_check (name, ok, detail) values
    ('no client role holds any grant on the audit trail', n = 0,
     'grants=' || n);

  -- The same read, scoped: the group's history without the open card.
  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select count(*) into i from public.admin_member_limit_requests(null, g, req);
  select count(*) into k from public.admin_member_limit_requests(null, g, null);
  select count(*) into n from public.admin_member_limit_requests('pending');
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the group history is scoped, and excludes the open card',
     i = 1 and k = 2 and n = 0,
     'excluded=' || i || ' all=' || k || ' pending=' || n);

  -- The screen's one read carries the decision too, not just the RPC.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select o.limit_message into msg from public.group_admin_overview(g) o;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the group admin overview carries the refusal reason',
     msg = 'الحد الأقصى في الوقت الحالي لا يسمح', 'message=' || coalesce(msg, '(null)'));

  -- Append-only: even with the strongest client grant, the row survives a
  -- delete and an update. Two independent locks stop it — the table grants RLS
  -- with no policy hides the row (0 rows matched), and the trigger refuses the
  -- write outright if the row is ever reached.
  select a.id into aud from public.app_admin_actions a
   where a.admin_id = pa and a.action = 'limit_approved';
  grant all on public.app_admin_actions to authenticated;
  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    delete from public.app_admin_actions where id = aud;
    msg := 'delete: no error';
  exception when others then msg := 'delete: ' || sqlerrm; end;
  begin
    update public.app_admin_actions set action = 'limit_rejected' where id = aud;
    msg := msg || ' | update: no error';
  exception when others then msg := msg || ' | update: ' || sqlerrm; end;
  execute 'reset role';
  revoke all on public.app_admin_actions from authenticated;
  select count(*) into n from public.app_admin_actions
   where id = aud and action = 'limit_approved';
  insert into t_check (name, ok, detail) values
    ('the audit trail survives a client delete and update', n = 1, msg);

  -- =========================================================================
  -- F. warnings
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.warn_member(g, m1, 'بدون صلاحية');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a plain member cannot warn anybody', msg = 'forbidden',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', gb, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.warn_member(g, m1, 'تحذير من مجموعة أخرى');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('another group''s admin cannot warn into this group',
     msg = 'forbidden', 'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.warn_member(g, ga, 'تحذير للنفس');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an admin cannot warn themselves', msg = 'cannot_warn_self',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.warn_member(g, ga2, 'تحذير للمشرف');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the owner cannot be warned', msg = 'cannot_warn_owner',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.warn_member(g, out1, 'تحذير لغريب');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a non-member cannot be warned', msg = 'warning_target_missing',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.warn_member(g, bn, 'تحذير لمحظور');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a banned member is not a current member any more',
     msg = 'warning_target_missing', 'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.warn_member(g, m1, '   ');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an empty warning is refused', msg = 'body_required', 'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select public.warn_member(g, m1, E'  توقّف عن\nإزعاج الأعضاء   في المجموعة  ')
    into warn_id;
  execute 'reset role';

  select count(*) into n from public.notifications_log
   where group_id = g and type = 'member_warning';
  select count(*) into i from public.notifications_log
   where group_id = g and type = 'member_warning' and user_id = m1
     and data->>'message' = 'توقّف عن إزعاج الأعضاء في المجموعة';
  select count(*) into k from public.notifications_log
   where group_id = g and type = 'member_warning' and user_id <> m1;
  insert into t_check (name, ok, detail) values
    ('a warning notifies exactly the warned member, body verbatim',
     n = 1 and i = 1 and k = 0,
     'total=' || n || ' to-target=' || i || ' to-others=' || k);

  select count(*) into n from public.warnings
   where id = warn_id and group_id = g and member_id = m1 and warned_by = ga
     and body = 'توقّف عن إزعاج الأعضاء في المجموعة';
  insert into t_check (name, ok, detail) values
    ('the warning is stored with its author and its sanitised text',
     n = 1, 'rows=' || n);

  -- A member may be warned more than once (by the same admin here).
  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.warn_member(g, m1, 'تحذير ثانٍ');
  execute 'reset role';
  select count(*) into n from public.warnings
   where group_id = g and member_id = m1;
  insert into t_check (name, ok, detail) values
    ('a second warning is allowed', n = 2, 'warnings=' || n);

  -- =========================================================================
  -- G. announcements
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.send_group_announcement(g, 'إعلان من عضو');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('a member cannot send an announcement', msg = 'forbidden',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.send_group_announcement(g, '');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an empty announcement is refused', msg = 'body_required',
     'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.send_group_announcement(g, E'  إعلان\nأول   للمجموعة  ');
  execute 'reset role';

  select count(*) into n from public.notifications_log
   where group_id = g and type = 'group_announcement';
  select count(*) into i from public.notifications_log
   where group_id = g and type = 'group_announcement'
     and user_id in (ga, ga2, m1)
     and data->>'message' = 'إعلان أول للمجموعة';
  select count(*) into k from public.notifications_log
   where group_id = g and type = 'group_announcement' and user_id = bn;
  insert into t_check (name, ok, detail) values
    ('an announcement reaches every current member, verbatim',
     n = 3 and i = 3, 'total=' || n || ' matched=' || i),
    ('a banned member is not notified', k = 0, 'banned rows=' || k);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  perform public.send_group_announcement(g, 'إعلان ثانٍ للمجموعة');
  execute 'reset role';
  select count(*) into n from public.announcements where group_id = g;
  insert into t_check (name, ok, detail) values
    ('the second announcement of the day is recorded', n = 2, 'rows=' || n);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform public.send_group_announcement(g, 'إعلان ثالث للمجموعة');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the third announcement of the day is refused',
     msg = 'announcement_limit', 'raised=' || msg);

  select count(*) into n from public.notifications_log
   where group_id = g and type = 'group_announcement';
  insert into t_check (name, ok, detail) values
    ('the refused announcement queued nothing',
     n = 6, 'rows=' || n || ' (2 announcements x 3 members)');

  -- =========================================================================
  -- H. a report stays inside its group
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform * from public.group_reports(g, 'open');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('an app admin outside the group cannot read its reports',
     msg = 'not_admin', 'raised=' || msg);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ga, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select count(*) into i from public.group_reports(g, null);
  execute 'reset role';
  insert into t_check (name, ok, detail) values
    ('the group''s own admin still reads them', i = 0, 'rows=' || i);

  -- ---- cleanup -------------------------------------------------------------
  -- Every decision this test made targets one of its own requests (they all
  -- live in `g`/`g2`), so scoping by those groups cleans the append-only trail
  -- without touching a real decision. `admin_id = pa` is kept as a belt.
  delete from public.app_admin_actions
   where admin_id = pa
      or target in (
        select r.id from public.member_limit_requests r
        where r.group_id in (g, g2)
      );
  delete from public.notifications_log where group_id in (g, g2);
  delete from public.warnings where group_id = g;
  delete from public.announcements where group_id = g;
  delete from public.member_limit_requests where group_id = g;
  delete from public.group_members where group_id in (g, g2);
  delete from public.groups where id in (g, g2);
  delete from public.profiles where id = any (array[pa, ga, ga2, gb, m1, m2, bn, out1]);
  delete from auth.users where id = any (array[pa, ga, ga2, gb, m1, m2, bn, out1]);
end;
$test$;

select n, name, ok, detail from t_check order by n;
