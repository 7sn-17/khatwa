-- Stage C — the in-app notification inbox, verified against the live project.
--
-- 16 checks, all true live. The inbox is the member's own rows of
-- `notifications_log` that were **really sent** (the Edge Function renders the
-- Arabic title/body and writes them back on delivery), so:
--
--   * a pending row (never sent) and a skipped row (stale day, already
--     completed, paused) never appear as if they had arrived;
--   * what is listed carries the words the member was actually sent;
--   * the newest is first, and the list honours its limit;
--   * "how long ago", the Damascus day and the Damascus clock are all computed
--     by the server, so a phone with a wrong clock cannot mislabel them;
--   * the badge counts only unread rows, marking one reads only that one,
--     marking all reads the rest, and marking twice is harmless;
--   * another member's inbox is not mine, and a signed-out caller can neither
--     read nor mark;
--   * `authenticated` may call all three functions.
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
  ua uuid := gen_random_uuid();
  ub uuid := gen_random_uuid();
  a_id bigint; b_id bigint; c_id bigint; d_id bigint; e_id bigint; f_id bigint;
  n int; first_id bigint; mins int; off int; ck text; msg text; i int;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  values
    (ua,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
     'sb-notif-a@khatwa.test','x',now(),now(),
     jsonb_build_object('provider','google'),jsonb_build_object('full_name','أ'),
     now(),now()),
    (ub,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
     'sb-notif-b@khatwa.test','x',now(),now(),
     jsonb_build_object('provider','google'),jsonb_build_object('full_name','ب'),
     now(),now());

  -- a: two unread that were sent, one already read, one still pending, one
  -- skipped. b: one of their own.
  insert into public.notifications_log
    (user_id, type, dedupe_key, day, data, status, title, body, sent_at)
  values (ua,'friend_finished','sb-notif-a',current_date,'{}','sent',
          'أنهى أحمد ورده','أنهى ورد اليوم.', now() - interval '10 minutes')
  returning id into a_id;
  insert into public.notifications_log
    (user_id, type, dedupe_key, day, data, status, title, body, sent_at)
  values (ua,'wird','sb-notif-b',current_date - 1,'{}','sent',
          'وِرد أمس','صفحات أمس.',
          ((current_date - 1) + time '08:00') at time zone 'Asia/Damascus')
  returning id into b_id;
  insert into public.notifications_log
    (user_id, type, dedupe_key, day, data, status, title, body, sent_at, read_at)
  values (ua,'freeze_available','sb-notif-c',current_date - 2,'{}','sent',
          'صار عندك تجميد','رصيدك 80.',
          ((current_date - 2) + time '20:00') at time zone 'Asia/Damascus', now())
  returning id into c_id;
  insert into public.notifications_log
    (user_id, type, dedupe_key, day, data, status)
  values (ua,'afternoon','sb-notif-d',current_date,'{}','pending')
  returning id into d_id;
  insert into public.notifications_log
    (user_id, type, dedupe_key, day, data, status, title, sent_at)
  values (ua,'warning','sb-notif-e',current_date,'{}','skipped','لم تُرسل',
          now() - interval '5 minutes')
  returning id into e_id;
  insert into public.notifications_log
    (user_id, type, dedupe_key, day, data, status, title, sent_at)
  values (ub,'nudge','sb-notif-f',current_date,'{}','sent','شجّعك صديق',
          now() - interval '20 minutes')
  returning id into f_id;

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);

  select count(*) into n from public.my_notifications();
  insert into t_check (name, ok, detail) values
    ('the inbox lists only what was really sent', n = 3, 'rows=' || n);

  select count(*) into n from public.my_notifications() x
  where x.id in (d_id, e_id);
  insert into t_check (name, ok, detail) values
    ('a pending or skipped row is never shown as arrived', n = 0, 'rows=' || n);
  insert into t_check (name, ok, detail) values
    ('every listed row has a title the sender wrote',
     not exists (select 1 from public.my_notifications() x where x.title is null),
     'no null titles');

  select x.id into first_id from public.my_notifications() x limit 1;
  insert into t_check (name, ok, detail) values
    ('the newest notification comes first', first_id = a_id,
     'id=' || coalesce(first_id::text,'-'));

  select x.minutes_ago into mins from public.my_notifications() x
  where x.id = a_id;
  insert into t_check (name, ok, detail) values
    ('it says how long ago, from the server clock', mins between 9 and 11,
     'minutes_ago=' || mins);

  select x.day_offset, x.clock into off, ck
  from public.my_notifications() x where x.id = b_id;
  insert into t_check (name, ok, detail) values
    ('yesterday keeps its Damascus day and clock',
     off = 1 and ck = '08:00',
     'day_offset=' || off || ' clock=' || coalesce(ck,'-'));

  select x.day_offset, x.clock into off, ck
  from public.my_notifications() x where x.id = c_id;
  insert into t_check (name, ok, detail) values
    ('an older one keeps its own day and clock',
     off = 2 and ck = '20:00',
     'day_offset=' || off || ' clock=' || coalesce(ck,'-'));

  select public.my_unread_notifications() into n;
  insert into t_check (name, ok, detail) values
    ('the badge counts the unread ones', n = 2, 'unread=' || n);

  select count(*) into n from public.my_notifications(2);
  insert into t_check (name, ok, detail)
  values ('the list honours its limit', n = 2, 'rows=' || n);

  select public.mark_notifications_read(array[b_id]) into i;
  select public.my_unread_notifications() into n;
  insert into t_check (name, ok, detail) values
    ('marking one reads only that one', i = 1 and n = 1,
     'marked=' || i || ' unread=' || n);

  select public.mark_notifications_read() into i;
  select public.my_unread_notifications() into n;
  insert into t_check (name, ok, detail) values
    ('marking all reads the rest', i = 1 and n = 0,
     'marked=' || i || ' unread=' || n);

  select public.mark_notifications_read() into i;
  insert into t_check (name, ok, detail)
  values ('marking is idempotent', i = 0, 'marked=' || i);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  select count(*) into n from public.my_notifications();
  select x.id into first_id from public.my_notifications() x limit 1;
  insert into t_check (name, ok, detail) values
    ('another member''s inbox is only their own', n = 1 and first_id = f_id,
     'rows=' || n || ' id=' || coalesce(first_id::text,'-'));

  perform set_config('request.jwt.claims', '', true);
  begin
    perform public.mark_notifications_read();
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a signed-out caller cannot mark anything', msg = 'not_authenticated',
     'raised=' || msg);
  insert into t_check (name, ok, detail) values
    ('a signed-out caller sees no inbox',
     (select count(*) from public.my_notifications()) = 0, 'rows=0');

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  insert into t_check (name, ok, detail) values
    ('an app user may read and mark',
     has_function_privilege(
       'authenticated', 'public.my_notifications(integer)', 'execute')
     and has_function_privilege(
       'authenticated', 'public.my_unread_notifications()', 'execute')
     and has_function_privilege(
       'authenticated', 'public.mark_notifications_read(bigint[])', 'execute'),
     'all three granted');

  delete from public.notifications_log where dedupe_key like 'sb-notif-%';
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail from t_check order by n;