-- Stage C — notification preferences: the switch really silences the kind.
--
-- The screen is only honest if the server enforces what the switch says, so
-- this suite exercises the enforcement itself: the default is on, turning a
-- switch off stops the row from being written at all, administrative kinds are
-- never affected, and a member can neither read nor write anyone else's
-- switches.
--
-- Expect: `ok = true` on every row.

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
  v_group uuid;
  allowed integer;
  rows_n integer;
  off_kinds text;
  created integer;
  refused text;
  msg text;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sc-prefs-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد الفحص"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sc-prefs-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار الفحص"}', now(), now());

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select g.id into v_group from public.create_group('مجموعة الإشعارات', 2) g;

  -- ============ 1. the default is on =====================================
  select count(*) into allowed
  from unnest(array[
    'nudge', 'friend_bid', 'winner', 'friend_finished',
    'khatmah_approaching', 'khatmah_finished',
    'group_frozen', 'group_broken', 'streak_broken', 'freeze_available'
  ]) as t(kind)
  where public.notification_allowed(ua, t.kind);
  insert into t_check (name, ok, detail)
  values ('a member who never touched a switch gets everything',
          allowed = 10, 'allowed=' || allowed || '/10');

  select count(*) into rows_n from public.my_notification_prefs() p;
  select count(*) into allowed from public.my_notification_prefs() p
   where p.enabled;
  insert into t_check (name, ok, detail)
  values ('the screen reads five switches, all on by default',
          rows_n = 5 and allowed = 5,
          'rows=' || rows_n || ' on=' || allowed);

  -- ============ 2. the mapping is the one place kinds are owned ==========
  select count(*) into allowed
  from (values
    ('nudge', 'encouragement'),
    ('friend_bid', 'bidding'),
    ('winner', 'bidding'),
    ('friend_finished', 'friend_finished'),
    ('khatmah_approaching', 'khatmah'),
    ('khatmah_finished', 'khatmah'),
    ('group_frozen', 'streak'),
    ('group_broken', 'streak'),
    ('streak_broken', 'streak'),
    ('freeze_available', 'streak'),
    ('achievement', 'streak'),
    ('weekly_summary', 'streak')
  ) as m(type, kind)
  where public.notification_pref_kind(m.type) = m.kind;
  insert into t_check (name, ok, detail)
  values ('every switchable kind maps to its switch', allowed = 12,
          'mapped=' || allowed || '/12');

  select count(*) into allowed
  from (values
    ('wird'), ('afternoon'), ('warning'), ('usage_alert'),
    ('member_joined'), ('member_left'), ('member_kicked'), ('member_banned'),
    ('report_received'), ('join_requested'), ('join_approved'),
    ('join_rejected'), ('member_limit_approved'),
    ('member_limit_request_rejected'), ('member_warning'),
    ('group_announcement')
  ) as a(type)
  where public.notification_pref_kind(a.type) is null;
  insert into t_check (name, ok, detail)
  values ('administrative and core kinds have no switch', allowed = 16,
          'unswitchable=' || allowed || '/16');

  -- ============ 3. turning one off silences exactly that one =============
  perform public.set_notification_pref('encouragement', false);

  select string_agg(p.kind, ',' order by p.kind) into off_kinds
  from public.my_notification_prefs() p where not p.enabled;
  insert into t_check (name, ok, detail)
  values ('turning a switch off turns only that one off',
          off_kinds = 'encouragement', 'off=' || coalesce(off_kinds, '-'));

  select count(*) into allowed
  from unnest(array['friend_bid', 'winner', 'friend_finished',
                    'khatmah_finished', 'group_frozen', 'group_broken',
                    'streak_broken']) as t(kind)
  where public.notification_allowed(ua, t.kind);
  insert into t_check (name, ok, detail)
  values ('the other switches are untouched', allowed = 7,
          'still on=' || allowed || '/7');

  -- ============ 4. the muted kind is never written =======================
  created := public.enqueue_notification(
    ua, v_group, 'nudge', 'sc-prefs-muted', '{}'::jsonb,
    (now() at time zone 'Asia/Damascus')::date
  );
  select count(*) into rows_n from public.notifications_log
   where dedupe_key = 'sc-prefs-muted';
  insert into t_check (name, ok, detail)
  values ('a muted nudge writes nothing at all',
          created = 0 and rows_n = 0,
          'returned=' || created || ' rows=' || rows_n);

  -- ============ 5. administrative kinds are never silenced ==============
  created := public.enqueue_notification(
    ua, v_group, 'member_warning', 'sc-prefs-warning',
    jsonb_build_object('group', 'مجموعة الإشعارات', 'message', 'تنبيه'),
    (now() at time zone 'Asia/Damascus')::date
  );
  created := created + public.enqueue_notification(
    ua, v_group, 'group_announcement', 'sc-prefs-announce',
    jsonb_build_object('group', 'مجموعة الإشعارات', 'message', 'إعلان'),
    (now() at time zone 'Asia/Damascus')::date
  );
  created := created + public.enqueue_notification(
    ua, v_group, 'wird', 'sc-prefs-wird',
    '{}'::jsonb, (now() at time zone 'Asia/Damascus')::date
  );
  insert into t_check (name, ok, detail)
  values ('a warning, an announcement and the wird still arrive',
          created = 3, 'inserted=' || created || '/3');

  -- ============ 6. a switch can be turned back on ========================
  perform public.set_notification_pref('encouragement', true);
  created := public.enqueue_notification(
    ua, v_group, 'nudge', 'sc-prefs-unmuted', '{}'::jsonb,
    (now() at time zone 'Asia/Damascus')::date
  );
  insert into t_check (name, ok, detail)
  values ('turning it back on lets the kind through again',
          created = 1, 'inserted=' || created);

  -- ============ 7. the writes are guarded ===============================
  begin
    perform public.set_notification_pref('not_a_kind', true);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('an unknown switch is refused', msg = 'invalid_kind', msg);

  perform set_config('request.jwt.claims', '', true);
  begin
    perform public.set_notification_pref('streak', false);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('an unauthenticated caller cannot set a switch',
          msg = 'not_authenticated', msg);

  -- ============ 8. a member only ever sees their own =====================
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  perform public.set_notification_pref('streak', false);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  select count(*) into rows_n from public.notification_prefs p;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('the table itself shows a member only their own rows',
          rows_n = 1, 'visible=' || rows_n);

  select count(*) into allowed from public.my_notification_prefs() p
   where not p.enabled;
  insert into t_check (name, ok, detail)
  values ('the other member''s switch does not leak into mine',
          allowed = 0, 'mine off=' || allowed);

  -- ============ 9. nothing new is reachable anonymously =================
  select count(*) into rows_n
  from (values
    ('public.my_notification_prefs()'),
    ('public.set_notification_pref(text, boolean)'),
    ('public.notification_allowed(uuid, text)')
  ) as f(sig)
  where has_function_privilege('anon', f.sig, 'EXECUTE');
  insert into t_check (name, ok, detail)
  values ('anon cannot execute any of the new functions', rows_n = 0,
          'anon-executable=' || rows_n);

  -- ============ cleanup =================================================
  delete from public.group_members where group_id = v_group;
  delete from public.groups where id = v_group;
  delete from public.notification_prefs where user_id in (ua, ub);
  delete from public.notifications_log where user_id in (ua, ub);
  delete from auth.users where id in (ua, ub);
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (select 1 from public.profiles where id in (ua, ub))
          and not exists (
            select 1 from public.notifications_log where user_id in (ua, ub)
          ),
          'users and rows gone');
end;
$test$;

select n, name, ok, detail from t_check order by n;
