-- Batch 8 — a reply to a suggestion reaches its author, once.
-- Verified against the live project.
--
-- The checks, all true live:
--   * the first reply queues exactly one notice for the author, as a push row
--     that carries the suggestion's id and an excerpt of the reply;
--   * the notice never names the admin — the message is «الإدارة» and nothing
--     else;
--   * an edit does NOT add a second row and never pushes again, but refreshes
--     the card while it is still unread;
--   * once the member has read it, a later edit leaves the card alone;
--   * an admin replying to their own suggestion notifies nobody;
--   * a suggestion with no author notifies nobody;
--   * no switch owns the kind, so it is always delivered.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_reply_check;
create table public.zz_reply_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the app admin
  ub uuid := gen_random_uuid();   -- the author
  sa uuid;                        -- ub's suggestion
  sb uuid;                        -- ua's own suggestion
  n int;
  r public.notifications_log;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-reply-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير التطبيق'),(ub,'صاحب الاقتراح')) as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  perform public.create_suggestion('اقتراح للاختبار', 'تفصيل قصير', 'new_feature');
  select id into sa from public.suggestions
   where author_id = ub order by created_at desc limit 1;

  -- --- The first reply ------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.admin_reply_suggestion(sa, 'شكراً لك، سنعمل عليه قريباً إن شاء الله.');

  select count(*) into n from public.notifications_log
   where user_id = ub and type = 'suggestion_admin_reply';
  insert into public.zz_reply_check (name, ok, detail)
  values ('the first reply notifies the author once', n = 1, n::text);

  select * into r from public.notifications_log
   where user_id = ub and type = 'suggestion_admin_reply';
  insert into public.zz_reply_check (name, ok, detail)
  values ('the first reply is a push row', r.push_enabled, r.push_enabled::text);
  insert into public.zz_reply_check (name, ok, detail)
  values ('the notice names its suggestion', r.data->>'suggestion_id' = sa::text,
          coalesce(r.data->>'suggestion_id', 'missing'));
  insert into public.zz_reply_check (name, ok, detail)
  values ('the notice carries the reply as an excerpt',
          r.data->>'excerpt' like 'شكراً لك%', coalesce(r.data->>'excerpt', 'missing'));
  insert into public.zz_reply_check (name, ok, detail)
  values ('the notice never names the admin',
          position('مدير التطبيق' in
            coalesce(r.title,'') || coalesce(r.body,'') || coalesce(r.data::text,'')) = 0,
          'checked');

  -- --- An edit --------------------------------------------------------------
  perform public.admin_reply_suggestion(sa, 'تحديث: بدأنا العمل عليه.');

  select count(*) into n from public.notifications_log
   where user_id = ub and type = 'suggestion_admin_reply';
  insert into public.zz_reply_check (name, ok, detail)
  values ('an edit adds no second row', n = 1, n::text);

  select * into r from public.notifications_log
   where user_id = ub and type = 'suggestion_admin_reply';
  insert into public.zz_reply_check (name, ok, detail)
  values ('an edit never pushes again', not r.push_enabled, r.push_enabled::text);
  insert into public.zz_reply_check (name, ok, detail)
  values ('an unread card is refreshed with the new words',
          r.data->>'excerpt' = 'تحديث: بدأنا العمل عليه.',
          coalesce(r.data->>'excerpt', 'missing'));

  -- --- A card the member has already read -----------------------------------
  update public.notifications_log
     set read_at = now(), title = 'قديم', body = 'قديم'
   where user_id = ub and type = 'suggestion_admin_reply';
  perform public.admin_reply_suggestion(sa, 'تحديث ثالث.');

  select * into r from public.notifications_log
   where user_id = ub and type = 'suggestion_admin_reply';
  insert into public.zz_reply_check (name, ok, detail)
  values ('a read card is left alone',
          r.data->>'excerpt' = 'تحديث: بدأنا العمل عليه.',
          coalesce(r.data->>'excerpt', 'missing'));

  -- --- Nobody to tell -------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.create_suggestion('اقتراح المدير', 'من الإدارة', 'other');
  select id into sb from public.suggestions
   where author_id = ua order by created_at desc limit 1;
  perform public.admin_reply_suggestion(sb, 'ملاحظة لنفسي.');

  select count(*) into n from public.notifications_log
   where user_id = ua and type = 'suggestion_admin_reply';
  insert into public.zz_reply_check (name, ok, detail)
  values ('an admin answering their own idea notifies nobody', n = 0, n::text);

  delete from public.notifications_log
   where user_id = ub and type = 'suggestion_admin_reply';
  update public.suggestions set author_id = null where id = sa;
  perform public.admin_reply_suggestion(sa, 'لا صاحب لهذا الاقتراح.');

  select count(*) into n from public.notifications_log
   where type = 'suggestion_admin_reply';
  insert into public.zz_reply_check (name, ok, detail)
  values ('a suggestion with no author notifies nobody', n = 0, n::text);

  insert into public.zz_reply_check (name, ok, detail)
  values ('no switch owns the kind, so it is always delivered',
          public.notification_pref_kind('suggestion_admin_reply') is null, 'checked');

  -- --- Clean up ------------------------------------------------------------
  delete from public.suggestions where id in (sa, sb);
  delete from public.notifications_log
   where user_id in (ua, ub) or data->>'suggestion_id' in (sa::text, sb::text);
  delete from public.app_admin_actions
   where target in (ua, ub, sa, sb) or admin_id in (ua, ub);
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_reply_check order by n;

drop table public.zz_reply_check;
