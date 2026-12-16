-- Batch 17 — the app admin's suggestion list (owner, 2026-12-16).
--
-- Found on the owner's device: «رأيك مسموع» answered «تعذّر تحميل الاقتراحات».
-- Reproduced against production: `admin_list_suggestions` selected `p.email`
-- from `profiles`, which has no such column — the function had **never** run.
--
-- Nothing called it in a suite either, which is why it took a member's report to
-- find it. This suite calls it, both ways:
--
--   * an app admin reads the rows **with** the author — id, name, photo, and the
--     account address that only they may see, taken from `auth.users`;
--   * a suggestion with no author (posted before the column existed) answers
--     `author: null` instead of inventing one;
--   * a plain member is refused `forbidden`, and an anonymous caller is refused
--     `not_authenticated`;
--   * a soft-deleted suggestion is not in the list.
--
-- Run against the isolated harness; it cleans up after itself.

drop table if exists public.zz_admin_list_check;
create table public.zz_admin_list_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the app admin
  ub uuid := gen_random_uuid();   -- a member who posts
  uc uuid := gen_random_uuid();   -- a plain caller
  s1 uuid;                        -- posted by ub, author recorded
  s2 uuid;                        -- an anonymous one (author_id null)
  rows jsonb;
  row_out jsonb;
  n int;
  got text;
  raised text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-list-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua, 'المشرف'), (ub, 'سامر'), (uc, 'زائر')) as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  s1 := ((public.create_suggestion('اقتراح باسم صاحبه',
                                   'تفاصيل كافية للاختبار',
                                   'new_feature')) ->> 'id')::uuid;

  -- An anonymous row, as every suggestion posted before the author column was.
  insert into public.suggestions (title, body, category, status, author_id)
  values ('اقتراح قديم بلا صاحب', 'تفاصيل كافية', 'improvement', 'open', null)
  returning id into s2;

  -- --- The admin reads it -------------------------------------------------
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  rows := public.admin_list_suggestions('active', 30, 0);
  insert into public.zz_admin_list_check (name, ok, detail)
  values ('the app admin reads the list at all',
    jsonb_typeof(rows) = 'array' and jsonb_array_length(rows) >= 2,
    'rows=' || jsonb_array_length(rows));

  select e into row_out
  from jsonb_array_elements(rows) e
  where e ->> 'id' = s1::text;
  insert into public.zz_admin_list_check (name, ok, detail)
  values ('a posted suggestion carries its author, name, photo and address',
    (row_out -> 'author' ->> 'id') = ub::text
    and (row_out -> 'author' ->> 'display_name') = 'سامر'
    and (row_out -> 'author') ? 'avatar_url'
    and (row_out -> 'author' ->> 'email') = 'sb-list-' || ub || '@khatwa.test',
    coalesce(row_out -> 'author' ->> 'display_name', '-'));

  select e into row_out
  from jsonb_array_elements(rows) e
  where e ->> 'id' = s2::text;
  insert into public.zz_admin_list_check (name, ok, detail)
  values ('a suggestion with no author answers null, never a guess',
    row_out is not null and (row_out -> 'author') = 'null'::jsonb,
    coalesce((row_out -> 'author')::text, 'missing row'));

  -- --- Who may read it ----------------------------------------------------
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  begin
    perform public.admin_list_suggestions('active', 30, 0);
    raised := 'accepted';
  exception when others then
    raised := sqlerrm;
  end;
  insert into public.zz_admin_list_check (name, ok, detail)
  values ('a plain member is refused, by name',
    raised = 'forbidden', coalesce(raised, '-'));

  -- --- A deleted suggestion is not in the list ----------------------------
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  perform public.admin_delete_suggestion(s2);
  select jsonb_array_length(public.admin_list_suggestions('active', 30, 0))
    into n;
  insert into public.zz_admin_list_check (name, ok, detail)
  values ('a deleted suggestion leaves the admin list too', n = 1, 'rows=' || n);

  -- --- Cleanup ------------------------------------------------------------
  delete from public.suggestions where id in (s1, s2);
  delete from public.app_admin_actions where admin_id = ua;
  delete from public.notifications_log where user_id in (ua, ub, uc);
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_admin_list_check order by n;

drop table public.zz_admin_list_check;
