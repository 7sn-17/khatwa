-- Batch 15 — the suggestions badge (owner, 2026-12-15).
--
-- «رأيك مسموع» has no way of telling anyone it is alive. This suite proves the
-- count that the megaphone's badge shows is honest and cheap:
--
--   * a suggestion someone else posts counts; **your own does not**;
--   * a state move counts (that is the whole point: «اقتراحك قيد التنفيذ»);
--   * the app admin's reply counts;
--   * a deleted suggestion stops counting;
--   * `mark_suggestions_seen()` settles all of it, and only what happened
--     **before** that moment counts again afterwards;
--   * a member who has never opened the board counts everything;
--   * no client role can move `profiles.suggestions_seen_at` itself — the
--     column is in no grant, and only the function writes it;
--   * an unauthenticated caller is refused, and a plain member cannot read the
--     app admin's author-carrying list.
--
-- Run against the isolated harness; it cleans up after itself.

drop table if exists public.zz_badge_check;
create table public.zz_badge_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the app admin (writes the reply)
  ub uuid := gen_random_uuid();   -- the member whose badge we read
  uc uuid := gen_random_uuid();   -- another member (posts the news)
  s1 uuid;                        -- posted by uc
  s2 uuid;                        -- posted by ub (never news to ub)
  n int;
  seen timestamptz;
  raised text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-badge-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua, 'المشرف'), (ub, 'بشار'), (uc, 'سامر')) as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  -- --- 1. A member who has never looked counts everything ------------------
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uc)::text, true);
  s1 := ((public.create_suggestion('فكرة جديدة للتطبيق',
                                   'تفاصيل كافية عن الفكرة',
                                   'new_feature')) ->> 'id')::uuid;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  s2 := ((public.create_suggestion('اقتراحي أنا', 'تفاصيل كافية',
                                   'improvement')) ->> 'id')::uuid;
  select public.suggestions_unseen_count() into n;
  insert into public.zz_badge_check (name, ok, detail)
  values ('never opened: the other member''s post is news, my own is not',
          n = 1, 'count=' || n);

  -- --- 2. Opening the board settles the badge ------------------------------
  perform public.mark_suggestions_seen();
  select public.suggestions_unseen_count() into n;
  insert into public.zz_badge_check (name, ok, detail)
  values ('after opening the board nothing is unseen', n = 0, 'count=' || n);

  -- --- 3. A state move is news --------------------------------------------
  -- The look is rewound by a minute first: a transaction shares one `now()`, so
  -- a change made in the same instant as the look is *not* news (that is the
  -- rule the count uses, and check 2 just proved it). The harness writes the
  -- column directly here for the same reason it can — it is the owner role.
  update public.profiles
     set suggestions_seen_at = now() - interval '1 minute'
   where id = ub;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  perform public.admin_set_suggestion_status(s1, 'in_progress');

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  select public.suggestions_unseen_count() into n;
  insert into public.zz_badge_check (name, ok, detail)
  values ('moving a suggestion to «قيد التنفيذ» raises the badge', n = 1,
          'count=' || n);

  -- --- 4. The reply is news too -------------------------------------------
  perform public.mark_suggestions_seen();
  update public.profiles
     set suggestions_seen_at = now() - interval '1 minute'
   where id = ub;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  perform public.admin_reply_suggestion(s1, 'شكراً — سننظر في الاقتراح قريباً.');

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  select public.suggestions_unseen_count() into n;
  insert into public.zz_badge_check (name, ok, detail)
  values ('the app admin''s reply raises the badge', n = 1, 'count=' || n);

  -- Moving it again counts once, not twice: it is the same row's greatest
  -- moment, never a queue of events.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  perform public.admin_set_suggestion_status(s1, 'done');
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  select public.suggestions_unseen_count() into n;
  insert into public.zz_badge_check (name, ok, detail)
  values ('a second move is still one suggestion, not two', n = 1,
          'count=' || n);

  -- --- 5. A deleted suggestion stops counting -----------------------------
  perform public.mark_suggestions_seen();
  update public.profiles
     set suggestions_seen_at = now() - interval '1 minute'
   where id = ub;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  perform public.admin_set_suggestion_status(s1, 'in_progress');
  perform public.admin_delete_suggestion(s1);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  select public.suggestions_unseen_count() into n;
  insert into public.zz_badge_check (name, ok, detail)
  values ('a deleted suggestion is not news', n = 0, 'count=' || n);

  -- --- 6. The column is the server's alone --------------------------------
  select p.suggestions_seen_at into seen
  from public.profiles p where p.id = ub;
  insert into public.zz_badge_check (name, ok, detail)
  values ('the seen moment is recorded for the member who looked',
          seen is not null, 'seen=' || coalesce(seen::text, '-'));

  -- Reading one's own timestamp is allowed (profiles carries a table-level
  -- SELECT grant, and RLS scopes the row to its owner) — **writing** it is not:
  -- no INSERT/UPDATE grant names the column, so only the security-definer
  -- function can move it. That is what this asserts.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  begin
    execute 'update public.profiles set suggestions_seen_at = now() '
            'where id = $1'
      using ub;
    raised := 'accepted';
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into public.zz_badge_check (name, ok, detail)
  values ('a client cannot write profiles.suggestions_seen_at',
          raised like '%permission denied%', coalesce(raised, '-'));

  -- --- 7. The count is for the member, and the list stays guarded ---------
  -- No claims at all: the caller is the `authenticated` role with nobody signed
  -- in, which is what the guard must refuse.
  perform set_config('request.jwt.claims', '', true);
  execute 'set local role authenticated';
  begin
    perform public.suggestions_unseen_count();
    raised := 'accepted';
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into public.zz_badge_check (name, ok, detail)
  values ('an unauthenticated caller is refused by name',
          raised = 'not_authenticated', coalesce(raised, '-'));

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  begin
    perform public.admin_list_suggestions('active', 30, 0);
    raised := 'accepted';
  exception when others then
    raised := sqlerrm;
  end;
  execute 'reset role';
  insert into public.zz_badge_check (name, ok, detail)
  values ('a plain member cannot read the author-carrying list',
          raised = 'forbidden', coalesce(raised, '-'));

  -- --- Cleanup ------------------------------------------------------------
  delete from public.suggestions where id in (s1, s2);
  delete from public.notifications_log
   where user_id in (ua, ub, uc) or data ->> 'suggestion' in (s1::text, s2::text);
  delete from public.app_admin_actions where admin_id = ua;
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_badge_check order by n;

drop table public.zz_badge_check;
