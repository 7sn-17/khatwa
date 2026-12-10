-- Stage D — support tickets: one-way replies, verified against the live project.
--
-- 12 checks, all true live:
--   * a group admin opens a real ticket attached to their group;
--   * a member cannot attach a group they do not run;
--   * the list shows a fresh ticket as waiting for support (no reply, no
--     unread, no preview);
--   * the app-admin queue refuses a normal admin and shows the ticket (with its
--     body) to the app admin;
--   * a reply is persisted and stamps the ticket's `last_reply_at`;
--   * the unread badge counts it, and the list shows it unread with a preview;
--   * the detail returns the ticket and its replies in one call;
--   * opening the ticket (`mark_support_read`) clears the badge for real;
--   * another member can neither read nor mark someone else's ticket;
--   * a signed-out caller cannot open one.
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
  ud uuid := gen_random_uuid();
  g uuid := gen_random_uuid();
  tid uuid; rid uuid; n int; msg text; body text; subj text;
  replied boolean; unread boolean; preview text; doc jsonb;
  lr timestamptz; marked int;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-sup-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'أ'),(ub,'ب'),(ud,'د')) as x(id, nm);
  insert into public.profiles (id, display_name)
  values (ua,'أ'),(ub,'ب'),(ud,'د')
  on conflict (id) do update set display_name = excluded.display_name;
  update public.profiles set is_app_admin = true where id = ud;

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values (g, 'SB support', 'private', 'code', '960001', 5, ua);
  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select t.id into tid
  from public.create_support_ticket(g, 'مشكلة في الورد', 'الورد لا يظهر اليوم.') t;
  select count(*) into n from public.support_tickets where id = tid
    and group_id = g and user_id = ua and status = 'open';
  insert into t_check (name, ok, detail)
  values ('a group admin opens a real ticket', n = 1, 'id=' || tid);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  begin
    perform public.create_support_ticket(g, 'محاولة', 'لست مشرفاً هنا');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('a member cannot attach a group they do not run', msg = 'not_admin',
          'raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select x.subject, x.has_reply, x.unread, x.last_reply_preview
    into subj, replied, unread, preview
  from public.my_support_tickets() x where x.id = tid;
  insert into t_check (name, ok, detail)
  values ('the list shows it as waiting for support',
          subj = 'مشكلة في الورد' and not replied and not unread
            and preview is null,
          'has_reply=' || replied || ' unread=' || unread);

  begin
    perform public.admin_support_tickets('open');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('the app-admin queue refuses a normal admin',
          msg = 'not_app_admin', 'raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ud,'role','authenticated')::text, true);
  select count(*), max(x.body) into n, body
  from public.admin_support_tickets('open') x
  where x.id = tid and x.requester_name = 'أ';
  insert into t_check (name, ok, detail)
  values ('the app admin sees the ticket with its body',
          n = 1 and body = 'الورد لا يظهر اليوم.', 'rows=' || n);

  select r.id into rid
  from public.admin_reply_support_ticket(tid, 'وصلنا طلبك، وسيُصلح مع تحديث اليوم.') r;
  select t.last_reply_at into lr from public.support_tickets t where t.id = tid;
  insert into t_check (name, ok, detail)
  values ('a support reply is persisted and stamps the ticket',
          rid is not null and lr is not null, 'reply=' || rid);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ua,'role','authenticated')::text, true);
  select public.my_unread_support_count() into n;
  insert into t_check (name, ok, detail)
  values ('the badge counts the unread reply', n = 1, 'unread=' || n);

  select x.unread, x.last_reply_preview into unread, preview
  from public.my_support_tickets() x where x.id = tid;
  insert into t_check (name, ok, detail)
  values ('the list shows the reply as unread with a preview',
          unread and preview = 'وصلنا طلبك، وسيُصلح مع تحديث اليوم.',
          'unread=' || unread);

  select public.support_ticket(tid) into doc;
  insert into t_check (name, ok, detail) values
    ('the detail returns the ticket and its replies in one call',
     doc -> 'ticket' ->> 'subject' = 'مشكلة في الورد'
       and jsonb_array_length(doc -> 'replies') = 1,
     'replies=' || coalesce(jsonb_array_length(doc -> 'replies')::text, '?'));

  select public.mark_support_read(tid) into marked;
  select public.my_unread_support_count() into n;
  insert into t_check (name, ok, detail)
  values ('opening it clears the badge for real',
          marked = 1 and n = 0, 'marked=' || marked || ' unread=' || n);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  begin
    perform public.support_ticket(tid);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  begin
    perform public.mark_support_read(tid);
    body := 'allowed';
  exception when others then body := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('another member can neither read nor mark it',
     msg = 'not_found' and body = 'not_found',
     'read=' || msg || ' mark=' || body);

  perform set_config('request.jwt.claims', '', true);
  begin
    perform public.create_support_ticket(null, 'بلا حساب', 'نص');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail)
  values ('a signed-out caller cannot open a ticket',
          msg = 'not_authenticated', 'raised=' || msg);

  delete from public.support_tickets where id = tid;
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, ud);
end;
$test$;

select n, name, ok, detail from t_check order by n;