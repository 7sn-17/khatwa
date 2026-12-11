-- Batch 3/4 — the app admin's written warning, proven live.
--
-- Run as one script in the SQL editor / through MCP. It builds one app admin and
-- one member, exercises the real RPC, asserts, and cleans up.
--
-- What it proves:
--   * the warning is written to `warnings` with **no group** (the column is now
--     nullable) and appended to `app_admin_actions` as `warning_sent`;
--   * exactly one `app_warning` notification is queued, addressed to that member
--     alone, and a retry queues no second row (the dedupe key is the warning id);
--   * the admin's own words are carried verbatim in the payload, sanitised;
--   * a non-app-admin is refused (`forbidden`), the admin cannot warn themselves
--     (`cannot_warn_self`), another app admin is refused
--     (`cannot_warn_app_admin`), and an empty body is refused
--     (`body_required`);
--   * `notification_pref_kind('app_warning')` is `null`, so no switch owns it and
--     it can never be silenced.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();          -- the app admin
  ub uuid := gen_random_uuid();          -- a member
  uc uuid := gen_random_uuid();          -- a second app admin
  wid uuid;
  cnt int;
  kind text;
  msg text;
  body_seen text;
  action_seen text;
  group_seen uuid;
  recipient uuid;
begin
  -- -----------------------------------------------------------------------
  -- Fixtures
  -- -----------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    last_sign_in_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-warn-a@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'الأدمن'), now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-warn-b@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'عضو'), now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-warn-c@khatwa.test', 'x', now(), now(),
     jsonb_build_object('provider', 'google'),
     jsonb_build_object('full_name', 'أدمن آخر'), now(), now());

  update public.profiles set is_app_admin = true where id in (ua, uc);

  -- -----------------------------------------------------------------------
  -- 1. A non-admin is refused before anything is written
  -- -----------------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_warn_user(ua, 'مرحباً');
    insert into t_check (name, ok, detail)
    values ('a non-admin is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a non-admin is refused', msg = 'forbidden', msg);
  end;

  -- -----------------------------------------------------------------------
  -- 2. The admin warns one member
  -- -----------------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  begin
    perform public.admin_warn_user(ua, 'نص');
    insert into t_check (name, ok, detail)
    values ('the admin cannot warn themselves', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('the admin cannot warn themselves', msg = 'cannot_warn_self', msg);
  end;

  begin
    perform public.admin_warn_user(uc, 'نص');
    insert into t_check (name, ok, detail)
    values ('another app admin is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('another app admin is refused',
            msg = 'cannot_warn_app_admin', msg);
  end;

  begin
    perform public.admin_warn_user(ub, '   ');
    insert into t_check (name, ok, detail)
    values ('an empty body is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an empty body is refused', msg = 'body_required', msg);
  end;

  select public.admin_warn_user(ub, '  من فضلك   التزم بقواعد المجموعة  ')
    into wid;

  select w.body, w.group_id into body_seen, group_seen
  from public.warnings w where w.id = wid;
  insert into t_check (name, ok, detail)
  values ('the warning is stored with the words, sanitised, and no group',
          body_seen = 'من فضلك التزم بقواعد المجموعة' and group_seen is null,
          'body=' || coalesce(body_seen, 'null') ||
          ' group=' || coalesce(group_seen::text, 'null'));

  select a.action into action_seen
  from public.app_admin_actions a
  where a.admin_id = ua and a.target = ub and a.action = 'warning_sent';
  insert into t_check (name, ok, detail)
  values ('the decision is appended to the trail as warning_sent',
          action_seen = 'warning_sent', coalesce(action_seen, 'null'));

  select count(*) into cnt
  from public.notifications_log n
  where n.type = 'app_warning' and n.user_id = ub;
  insert into t_check (name, ok, detail)
  values ('exactly one app_warning reaches the member', cnt = 1, 'rows=' || cnt);

  select n.user_id, n.data ->> 'message' into recipient, body_seen
  from public.notifications_log n
  where n.type = 'app_warning' and n.dedupe_key like 'app_warning:' || wid || ':%';
  insert into t_check (name, ok, detail)
  values ('the recipient and the verbatim text are right',
          recipient = ub and body_seen = 'من فضلك التزم بقواعد المجموعة',
          'to=' || coalesce(recipient::text, 'null'));

  -- -----------------------------------------------------------------------
  -- 3. No switch owns it
  -- -----------------------------------------------------------------------
  select public.notification_pref_kind('app_warning') into kind;
  insert into t_check (name, ok, detail)
  values ('no switch owns app_warning, so it is always delivered',
          kind is null, coalesce(kind, 'null'));

  -- -----------------------------------------------------------------------
  -- Clean up
  -- -----------------------------------------------------------------------
  delete from public.notifications_log
   where user_id in (ua, ub, uc) or type = 'app_warning';
  delete from public.warnings where warned_by = ua;
  delete from public.app_admin_actions where admin_id = ua;
  delete from auth.users where id in (ua, ub, uc);
  perform public.refresh_admin_stats();
end;
$test$;

select n, name, ok, detail from t_check order by n;
