-- Phase 1.5 verification — notifications, dispatcher, usage monitoring, access
-- (PRD §3.2.9, §12, §15.2–§15.4, §16.16).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_1_5_notifications.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. The script creates three throwaway users, exercises the
-- queue, works as those users (through `request.jwt.claims`, the same way
-- PostgREST does), records each check, and removes everything it made.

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
  uc uuid := gen_random_uuid();
  v_group uuid;
  v_code text;
  v_ga uuid;
  v_gb uuid;
  today date := (now() at time zone 'Asia/Damascus')::date;
  v_count integer;
  v_pending integer;
  v_pokes_before integer;
  v_pokes_after integer;
  v_token_a text := 'fid-p15-test-aaaa';
  v_token_b text := 'fid-p15-test-bbbb';
  v_start integer;
  v_end integer;
  v_friendly integer;
  v_replayed integer;
  v_paused boolean;
  v_flag_was boolean;
  v_note text;
  raised text;
  v_assignment public.daily_assignments;
  r record;
begin
  -- ============ fixtures =================================================
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p15-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد الفحص"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p15-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار الفحص"}', now(), now()),
    (uc, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p15-c@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"مشرف التطبيق"}', now(), now());

  select count(*) into v_count from public.profiles
  where id in (ua, ub, uc);
  insert into t_check (name, ok, detail)
  values ('fixtures: three users with Google profiles', v_count = 3,
          'profiles=' || v_count);

  -- The app admin receives usage alerts (PRD §3.2.9).
  update public.profiles set is_app_admin = true where id = uc;

  -- ============ group + today's wird =====================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select g.id into v_group from public.create_group('مجموعة الفحص', 2) g;

  -- Phase 5b makes approval the default for a private group; these
  -- fixtures cover the instant code path, so pin them to it.
  update public.groups set join_policy = 'code', type = 'private'
    where id = v_group;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  select invite_code into v_code from public.groups where id = v_group;
  perform public.join_group_by_code(v_code);

  select id into v_ga from public.daily_assignments
  where group_id = v_group and user_id = ua and assignment_date = today;
  select id into v_gb from public.daily_assignments
  where group_id = v_group and user_id = ub and assignment_date = today;
  insert into t_check (name, ok, detail)
  values ('fixtures: both members have today''s wird',
          v_ga is not null and v_gb is not null,
          'a=' || coalesce(v_ga::text, 'null') || ' b=' ||
          coalesce(v_gb::text, 'null'));

  -- ============ 1. device registration ===================================
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  perform public.register_device(v_token_a);
  select count(*) into v_count from public.device_tokens
  where user_id = ua and token = v_token_a;
  insert into t_check (name, ok, detail)
  values ('register_device stores the device for the caller', v_count = 1,
          'rows=' || v_count);

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  perform public.register_device(v_token_a);
  select count(*) into v_count from public.device_tokens
  where token = v_token_a;
  insert into t_check (name, ok, detail)
  values ('re-registering the same device moves it to the new user',
          v_count = 1 and exists (
            select 1 from public.device_tokens
            where token = v_token_a and user_id = ub
          ),
          'rows=' || v_count);

  begin
    perform public.register_device('short');
    raised := null;
  exception when others then
    raised := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('register_device rejects a bad token',
          coalesce(raised, '') like '%invalid_token%',
          coalesce(raised, '(no error)'));

  perform public.unregister_device(v_token_a);
  select count(*) into v_count from public.device_tokens
  where token = v_token_a;
  insert into t_check (name, ok, detail)
  values ('unregister_device removes it', v_count = 0, 'rows=' || v_count);

  -- ============ 2. the wird notification queue ===========================
  select public.enqueue_wird_notifications(today) into v_count;
  select count(*) into v_count from public.notifications_log
  where type = 'wird' and day = today and group_id = v_group;
  insert into t_check (name, ok, detail)
  values ('enqueue_wird_notifications queues one row per assignment',
          v_count = 2, 'queued for the group=' || v_count);

  select public.enqueue_wird_notifications(today) into v_count;
  insert into t_check (name, ok, detail)
  values ('re-running the wird enqueue adds nothing (dedupe_key)',
          v_count = 0, 'queued=' || v_count);

  select da.start_page, da.end_page into v_start, v_end
  from public.daily_assignments da where da.id = v_gb;
  select count(*) into v_count from public.notifications_log
  where user_id = ub and type = 'wird' and day = today
    and data ->> 'start_page' = v_start::text
    and data ->> 'end_page' = v_end::text
    and data ->> 'group_name' = 'مجموعة الفحص';
  insert into t_check (name, ok, detail)
  values ('the wird row carries the page range and group name',
          v_count = 1, 'matching rows=' || v_count);

  -- ============ 3. "a friend finished" ===================================
  select count(*) into v_pokes_before from public.usage_daily
  where day = today;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select * into v_assignment from public.complete_wird(v_ga, 'p15-key-aaaaaaaa');
  v_ga := v_assignment.id;

  select count(*) into v_count from public.notifications_log
  where group_id = v_group and type = 'friend_finished' and day = today;
  select count(*) into v_friendly from public.notifications_log
  where group_id = v_group and type = 'friend_finished'
    and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('completing queues "friend finished" for the other member',
          v_count = 1, 'rows=' || v_count);
  insert into t_check (name, ok, detail)
  values ('the finisher is never notified about themselves',
          v_friendly = 1 and not exists (
            select 1 from public.notifications_log
            where type = 'friend_finished' and user_id = ua
          ),
          'to the other member=' || v_friendly);
  insert into t_check (name, ok, detail)
  values ('the "friend finished" row names the finisher',
          exists (
            select 1 from public.notifications_log
            where type = 'friend_finished' and user_id = ub
              and data ->> 'name' = 'أحمد الفحص'
          ),
          'name carried in data');

  select * into v_assignment from public.complete_wird(v_ga, 'p15-key-bbbbbbbb');
  select count(*) into v_replayed from public.notifications_log
  where group_id = v_group and type = 'friend_finished';
  insert into t_check (name, ok, detail)
  values ('a replayed completion queues nothing new',
          v_replayed = v_count, 'rows=' || v_replayed);

  select notify_pokes into v_pokes_after from public.usage_daily
  where day = today;
  insert into t_check (name, ok, detail)
  values ('a completion flushed the queue (one async poke counted)',
          coalesce(v_pokes_after, 0) > coalesce(v_pokes_before, 0),
          'pokes ' || coalesce(v_pokes_before, 0) || ' -> ' ||
          coalesce(v_pokes_after, 0));

  -- ============ 4. prune =================================================
  -- Stage C moved reminders to the device, so the server no longer queues one.
  -- `prune_notifications` still governs any such row, so the probe is written
  -- directly: one for the member who already finished, one for the member who
  -- has not.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values
    (ua, v_group, 'afternoon', 'p15-prune-a:' || today, today, '{}'::jsonb),
    (ub, v_group, 'afternoon', 'p15-prune-b:' || today, today, '{}'::jsonb)
  on conflict (dedupe_key) do nothing;
  perform public.prune_notifications();

  select count(*) into v_count from public.notifications_log
  where user_id = ua and day = today and type in ('wird', 'afternoon')
    and status = 'skipped' and error = 'already_completed';
  insert into t_check (name, ok, detail)
  values ('a reminder for a member who already finished is skipped',
          v_count >= 1, 'skipped rows=' || v_count);

  perform public.enqueue_notification(
    ub, v_group, 'wird', 'stale-probe:' || today, '{}'::jsonb, today - 1
  );
  perform public.prune_notifications();
  select count(*) into v_count from public.notifications_log
  where dedupe_key = 'stale-probe:' || today and status = 'skipped'
    and error = 'stale_day';
  insert into t_check (name, ok, detail)
  values ('a row from an earlier day is dropped (nothing after midnight)',
          v_count = 1, 'skipped rows=' || v_count);

  select count(*) into v_pending from public.notifications_log
  where user_id = ub and type = 'afternoon' and day = today
    and status = 'pending';
  insert into t_check (name, ok, detail)
  values ('a still-valid reminder stays pending', v_pending = 1,
          'pending=' || v_pending);

  -- ============ 5. the dispatcher (with an injected clock) ================
  -- Simulate a day on which the 06:00 batch has not run yet. The marker makes
  -- this a pure test-state reset: no real notification row is ever deleted.
  delete from public.job_state where job = 'wird_notifications';
  -- Scoped to this suite's group: an unscoped delete here once re-sent the
  -- real users' reminders because the dispatcher re-queues whatever it finds
  -- missing.
  delete from public.notifications_log
  where type = 'wird' and day = today and group_id = v_group;

  select public.dispatch_notifications(
           (today + time '02:00') at time zone 'Asia/Damascus'
         ) into v_count;
  insert into t_check (name, ok, detail)
  values ('the dispatcher sends nothing at 02:00', v_count = 0,
          'queued=' || v_count);

  select public.dispatch_notifications(
           (today + time '06:05') at time zone 'Asia/Damascus'
         ) into v_count;
  -- Scope to this suite's group: the project it runs against may hold real
  -- groups, and their wird rows are none of this suite's business.
  select count(*) into v_count from public.notifications_log
  where type = 'wird' and day = today and group_id = v_group;
  insert into t_check (name, ok, detail)
  -- A member who already finished the day is skipped by the enqueue
  -- (batch_3_4), and this suite completes ua above — so "everyone" is the one
  -- member who still owes the wird.
  values ('the dispatcher queues the 06:00 wird for everyone still pending',
          v_count = 1, 'queued for the group=' || v_count);

  select public.dispatch_notifications(
           (today + time '07:20') at time zone 'Asia/Damascus'
         ) into v_count;
  insert into t_check (name, ok, detail)
  values ('a later run does not re-queue the wird', v_count = 0,
          'queued=' || v_count);

  -- A missed 06:00 run is still caught up later that day, marked late
  -- (PRD §16.16). Clearing the batch marker is what makes it "missed".
  -- Scoped to this suite's group: an unscoped delete here once re-sent the
  -- real users' reminders because the dispatcher re-queues whatever it finds
  -- missing.
  delete from public.notifications_log
  where type = 'wird' and day = today and group_id = v_group;
  delete from public.job_state where job = 'wird_notifications';
  perform public.dispatch_notifications(
    (today + time '09:30') at time zone 'Asia/Damascus'
  );
  select count(*) into v_count from public.notifications_log
  where type = 'wird' and day = today and (data ->> 'late')::boolean
    and group_id = v_group;
  insert into t_check (name, ok, detail)
  values ('a catch-up run marks the wird delayed for everyone still pending',
          v_count = 1, 'late rows=' || v_count);

  -- The 16:00 and 22:00 reminders are the device's own schedule now: the
  -- dispatcher queues nothing of the kind, at any hour (Stage C).
  perform public.dispatch_notifications(
    (today + time '16:05') at time zone 'Asia/Damascus'
  );
  -- This suite's own prune probes are also reminder rows, so they are
  -- excluded: what is being asked is whether the DISPATCHER queued one.
  select count(*) into v_count from public.notifications_log
  where type in ('afternoon', 'warning') and day = today
    and group_id = v_group
    and dedupe_key not like 'p15-prune-%';
  insert into t_check (name, ok, detail)
  values ('the dispatcher queues no reminders at all', v_count = 0,
          'reminder rows=' || v_count);

  -- ============ 6. usage monitoring (PRD §3.2.9) =========================
  perform public.record_daily_usage(today);
  select count(*) into v_count from public.usage_daily
  where day = today and db_bytes > 0 and mau >= 1;
  insert into t_check (name, ok, detail)
  values ('record_daily_usage measures the database and its users',
          v_count = 1, 'rows=' || v_count);

  -- Snapshot the real switch first, so the test can never leave it changed even
  -- if it fails midway (a stuck pause would silently stop real notifications).
  select enabled, note into v_flag_was, v_note
  from public.feature_flags where key = 'notifications_paused';

  begin
    update public.usage_limits set limit_value = 1 where metric = 'db_bytes';
    perform public.check_usage_thresholds(today);

    select count(*) into v_count from public.usage_alerts
    where day = today and metric = 'db_bytes' and threshold = 90;
    insert into t_check (name, ok, detail)
    values ('crossing 90% is recorded as an alert', v_count = 1,
            'alerts=' || v_count);

    select enabled into v_paused from public.feature_flags
    where key = 'notifications_paused';
    insert into t_check (name, ok, detail)
    values ('90% pauses the non-essential notifications', v_paused,
            'paused=' || v_paused);

    select count(*) into v_count from public.notifications_log
    where user_id = uc and type = 'usage_alert' and day = today;
    insert into t_check (name, ok, detail)
    values ('the usage alert is queued to the app admin', v_count = 1,
            'rows=' || v_count);

    perform public.dispatch_notifications(
      (today + time '16:30') at time zone 'Asia/Damascus'
    );
    select count(*) into v_count from public.notifications_log
    where day = today and status = 'skipped' and error = 'paused'
      and group_id = v_group;
    select count(*) into v_pending from public.notifications_log
    where day = today and status = 'pending' and type = 'wird'
      and group_id = v_group;
    insert into t_check (name, ok, detail)
    values ('while paused only the non-essential types are skipped',
            v_count >= 1 and v_pending >= 1,
            'paused-skipped=' || v_count || ' wird still pending=' || v_pending);
  exception when others then
    -- Restore the real configuration before re-raising.
    update public.usage_limits set limit_value = 524288000
    where metric = 'db_bytes';
    update public.feature_flags set enabled = v_flag_was, note = v_note
    where key = 'notifications_paused';
    delete from public.usage_alerts where day = today;
    -- Every recipient, not only the fixture users: the alert goes to *every*
    -- app admin, and a real admin's copy would be a real push (owner's report,
    -- 2026-12-13).
    delete from public.notifications_log
    where type = 'usage_alert' and dedupe_key like 'usage:%';
    raise;
  end;

  -- Put the limits and the switch back exactly as they were, and take back
  -- **every** alert row this exercise created — the alert is addressed to every
  -- app admin, so scoping the delete to the fixture users left a real admin's
  -- copy behind and pushed it to a real phone (owner's report, 2026-12-13). The
  -- suite is one transaction, so a row deleted here is never visible to the
  -- sender at all.
  update public.usage_limits set limit_value = 524288000
  where metric = 'db_bytes';
  update public.feature_flags set enabled = v_flag_was, note = v_note
  where key = 'notifications_paused';
  delete from public.notifications_log
  where type = 'usage_alert' and dedupe_key like 'usage:%';
  delete from public.usage_alerts where day = today;

  -- ============ 7. access ================================================
  insert into t_check (name, ok, detail)
  values ('device tokens are not client-readable',
          not has_table_privilege('authenticated', 'public.device_tokens',
                                  'SELECT'),
          'authenticated select=' ||
          has_table_privilege('authenticated', 'public.device_tokens',
                              'SELECT')::text);

  insert into t_check (name, ok, detail)
  values ('usage monitoring is not client-readable',
          not has_table_privilege('authenticated', 'public.usage_daily',
                                  'SELECT') and
          not has_table_privilege('authenticated', 'public.feature_flags',
                                  'SELECT'),
          'usage_daily/feature_flags hidden');

  insert into t_check (name, ok, detail)
  values ('a member may read their own notification log',
          has_table_privilege('authenticated', 'public.notifications_log',
                              'SELECT') and exists (
            select 1 from pg_policies
            where schemaname = 'public' and tablename = 'notifications_log'
          ),
          'select granted + policy present');

  insert into t_check (name, ok, detail)
  values ('the send/dispatch internals are not callable by a client',
          not has_function_privilege(
                'authenticated', 'public.dispatch_notifications(timestamptz)',
                'EXECUTE') and
          not has_function_privilege('authenticated', 'public.poke_notifier()',
                                     'EXECUTE') and
          not has_function_privilege('authenticated',
                                     'public.claim_notifier_slot(integer)',
                                     'EXECUTE'),
          'dispatch/poke/claim withheld');

  insert into t_check (name, ok, detail)
  values ('every internal RPC is hidden from anon and authenticated',
          not exists (
            select 1
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public'
              and has_function_privilege('anon', p.oid, 'EXECUTE')
              -- One function is deliberately readable without a session: the
              -- freeze price, a pure constant the client shows (20261212290000).
              and p.proname <> 'freeze_price'
          ) and not exists (
            select 1
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public'
              and has_function_privilege('authenticated', p.oid, 'EXECUTE')
              and p.proname not in (
                'my_today_assignment', 'complete_wird', 'undo_wird',
                'update_group_pages', 'create_group', 'join_group_by_code',
                'regenerate_invite_code', 'transfer_admin', 'leave_group',
                'end_group', 'delete_my_account', 'delete_group',
                'group_day_view',
                'register_device', 'unregister_device', 'is_group_member',
                'is_group_admin', 'shares_group_with', 'can_see_assignment',
                -- Phase 4
                'place_bid', 'complete_bid', 'cancel_bid', 'buy_freeze',
                'use_freeze', 'my_points_balance', 'my_freeze',
                'nudge_member', 'group_leaderboard',
                -- Phase 5
                'join_public_group', 'public_groups_list', 'set_join_policy',
                'report_member', 'group_reports', 'review_report',
                'kick_member', 'ban_member', 'unban_member',
                'admin_ban_user', 'admin_unban_user', 'admin_ban_ip',
                'admin_unban_ip', 'my_app_admin',
                'is_app_admin',
                -- Phase 5b (join approval)
                'group_join_requests', 'approve_join_request',
                'reject_join_request', 'cancel_join_request',
                'my_join_requests',
                -- Phase 6
                'restart_khatmah', 'group_khatmahs',
                -- Stage B/C/D (the live-data pass): the newer client API
                'my_groups_today', 'my_week_summary', 'my_totals',
                'group_bids', 'group_log', 'group_members_list',
                'group_admin_overview', 'set_group_settings', 'update_group',
                'mark_notifications_read', 'my_notifications',
                'my_unread_notifications', 'request_member_limit',
                'my_member_limit_request', 'admin_member_limit_requests',
                'review_member_limit_request', 'warn_member',
                'send_group_announcement', 'my_stats',
                -- Stage C
                'my_notification_prefs', 'set_notification_pref',
                -- Later stages, as they added their own client API. The list is
                -- the client's surface, not a hiding place: a function that is
                -- *not* here must not be executable by a client at all.
                'freeze_price',
                'get_global_leaderboard', 'my_global_rank',
                'user_completed_khatmahs', 'group_wird_effect',
                'my_popup_notifications', 'is_group_owner',
                'promote_admin', 'demote_admin', 'transfer_ownership',
                -- Stage D.2/D.4 (the app-admin dashboard) and the suggestions board
                'admin_stats_get', 'admin_groups_list', 'admin_group_members',
                'admin_users_list', 'admin_warn_user', 'admin_delete_group',
                'admin_set_group_limit', 'admin_ban_phone_ip',
                'admin_unban_phone_ip', 'admin_broadcast',
                'admin_delete_account', 'admin_delete_suggestion',
                'admin_restore_suggestion', 'admin_set_suggestion_status',
                'create_suggestion', 'list_suggestions',
                'get_suggestion_stats', 'toggle_suggestion_like',
                -- Mazayada sessions and the points breakdown
                'record_mazayada_session', 'complete_mazayada',
                -- The account's reading position (20261213010000)
                'my_reading_position', 'set_reading_position',
                -- Referrals (20261213012000)
                'my_referral_stats', 'enter_referral_code', 'referral_points'
              )
          ),
          'only the client API is exposed');

  insert into t_check (name, ok, detail)
  values ('the scheduled-job helpers are closed',
          not has_function_privilege('anon', 'public.run_midnight_job()',
                                     'EXECUTE') and
          not has_function_privilege('authenticated',
                                     'public.distribute_daily_wird()',
                                     'EXECUTE') and
          not has_function_privilege('authenticated',
                                     'public.finalize_group_day(uuid,date,boolean)',
                                     'EXECUTE') and
          not has_function_privilege('authenticated',
                                     'public.enqueue_notification(uuid,uuid,text,text,jsonb,date)',
                                     'EXECUTE'),
          'job internals withheld');

  insert into t_check (name, ok, detail)
  values ('the Edge Function can still claim its slot',
          has_function_privilege('service_role',
                                 'public.claim_notifier_slot(integer)',
                                 'EXECUTE'),
          'service_role granted');

  insert into t_check (name, ok, detail)
  values ('device registration is callable by a client',
          has_function_privilege('authenticated',
                                 'public.register_device(text,text)',
                                 'EXECUTE') and
          has_function_privilege('authenticated',
                                 'public.unregister_device(text)', 'EXECUTE'),
          'register/unregister granted');

  -- ============ cleanup ==================================================
  delete from public.notifications_log where user_id in (ua, ub, uc);
  delete from public.groups where id = v_group;
  delete from auth.users where id in (ua, ub, uc);
  delete from public.job_state
  where job in ('notifications', 'distribute', 'wird_notifications');
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (select 1 from public.profiles
                      where id in (ua, ub, uc)) and
          not exists (select 1 from public.groups where id = v_group),
          'users and group gone');
end;
$test$;

select n, name, ok, detail from t_check order by n;
