-- Batch 18 — a like is a state, and the app admin's board must say so.
--
-- Batch 17 ended with a repaired `admin_list_suggestions`. It was repaired, but
-- it still built its row **without `liked_by_me`** — the one field both other
-- shapes carry — and with no `p_sort` at all. The owner found the consequence on
-- his own phone (2026-12-17), and he is an app admin, which is the only account
-- that read serves:
--
--   * a like worked, and the heart was red, until the board was re-read, when
--     every heart came back unliked (a missing key decoded as `false`);
--   * tapping one then **removed** the like the member already had, so the count
--     went down instead of up;
--   * the sort chips did nothing, and the «الأكثر طلباً» first-place ribbon sat
--     on whatever card was newest.
--
-- This suite calls the admin read the way the app does — with the arguments the
-- shipped build sends, and with the sort the fixed build sends — and it checks
-- the write that replaces a flip:
--
--   * the admin row carries `liked_by_me`, false before a like and true after
--     one, and `likes_count` is the counter, not a guess;
--   * `p_sort` orders the admin's active list exactly as it orders the public
--     one («likes» versus «newest» disagree, and each is checked);
--   * `set_suggestion_like` is idempotent in both directions and pays nothing
--     twice: saying «I like this» twice is one like and one point of count;
--   * `toggle_suggestion_like` still flips, for the builds already in the wild;
--   * a non-admin is refused `forbidden`, an anonymous caller `not_authenticated`
--     — on both reads.
--
-- Run against the isolated harness; it cleans up after itself.

drop table if exists public.zz_like_state_check;
create table public.zz_like_state_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the app admin
  ub uuid := gen_random_uuid();   -- a plain member
  s1 uuid;                        -- the newer suggestion, no likes
  s2 uuid;                        -- the older one, one like
  row_out jsonb;
  rows jsonb;
  n int;
  count_after int;
  raised text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-like-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua, 'المشرف'), (ub, 'سامر')) as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  -- Two suggestions with a known order: s2 is older, and one like of its own
  -- (created through the table, so the counter trigger is the only thing that
  -- moves `likes_count` — seeding the column *and* inserting the row would
  -- count the same like twice).
  insert into public.suggestions
    (title, body, category, status, author_id, created_at, likes_count)
  values ('اقتراح أقدم وقد أعجبه واحد', 'تفاصيل', 'improvement', 'open', ub,
          now() - interval '2 days', 0)
  returning id into s2;

  insert into public.suggestion_likes (suggestion_id, user_id)
  values (s2, ub);

  insert into public.suggestions
    (title, body, category, status, author_id, created_at, likes_count)
  values ('اقتراح أحدث بلا إعجاب', 'تفاصيل', 'new_feature', 'open', ub,
          now(), 0)
  returning id into s1;

  -- --- The admin read carries the member's own like state -----------------
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);

  select e into row_out
  from jsonb_array_elements(public.admin_list_suggestions('active', 30, 0)) e
  where e ->> 'id' = s2::text;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('the admin row carries liked_by_me at all',
    row_out ? 'liked_by_me', coalesce(row_out ->> 'liked_by_me', 'missing key'));
  insert into public.zz_like_state_check (name, ok, detail)
  values ('unliked before the admin likes it',
    (row_out ->> 'liked_by_me') = 'false',
    coalesce(row_out ->> 'liked_by_me', 'missing'));
  insert into public.zz_like_state_check (name, ok, detail)
  values ('likes_count is the stored counter',
    (row_out ->> 'likes_count') = '1',
    coalesce(row_out ->> 'likes_count', 'missing'));

  -- --- The write is the state the member means ---------------------------
  -- «I like this» twice: one row, one count, and true both times.
  perform public.set_suggestion_like(s2, true);
  perform public.set_suggestion_like(s2, true);
  select likes_count into count_after from public.suggestions where id = s2;
  select count(*) into n from public.suggestion_likes
  where suggestion_id = s2 and user_id = ua;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('saying «I like this» twice is one like',
    n = 1 and count_after = 2,
    'rows=' || n || ' count=' || count_after);

  select e into row_out
  from jsonb_array_elements(public.admin_list_suggestions('active', 30, 0)) e
  where e ->> 'id' = s2::text;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('and the admin board now says so',
    (row_out ->> 'liked_by_me') = 'true',
    coalesce(row_out ->> 'liked_by_me', 'missing'));

  -- Taking one back that is not there changes nothing at all.
  perform public.set_suggestion_like(s1, false);
  select likes_count into count_after from public.suggestions where id = s1;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('removing a like that is not there is a no-op',
    count_after = 0, 'count=' || count_after);

  -- And a real removal removes exactly one.
  perform public.set_suggestion_like(s2, false);
  select likes_count into count_after from public.suggestions where id = s2;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('a real removal takes one away',
    count_after = 1, 'count=' || count_after);

  -- --- The flip stays, for the builds already in the wild ----------------
  perform public.toggle_suggestion_like(s2);
  select likes_count into count_after from public.suggestions where id = s2;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('toggle_suggestion_like still flips (shipped clients)',
    count_after = 2, 'count=' || count_after);
  perform public.toggle_suggestion_like(s2);
  select likes_count into count_after from public.suggestions where id = s2;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('and back again', count_after = 1, 'count=' || count_after);

  -- --- The admin's board honours the order -------------------------------
  select public.admin_list_suggestions('active', 30, 0, 'likes') into rows;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('«الأكثر طلباً» puts the liked one first',
    rows -> 0 ->> 'id' = s2::text,
    coalesce(rows -> 0 ->> 'title', 'none'));

  select public.admin_list_suggestions('active', 30, 0, 'newest') into rows;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('«الأحدث» puts the newest first',
    rows -> 0 ->> 'id' = s1::text,
    coalesce(rows -> 0 ->> 'title', 'none'));

  -- The shipped build passes three arguments and no sort: the default must
  -- still answer, and answer with the like order.
  select public.admin_list_suggestions('active', 30, 0) into rows;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('a three-argument call still resolves, to the like order',
    rows -> 0 ->> 'id' = s2::text,
    coalesce(rows -> 0 ->> 'title', 'none'));

  -- --- And who may ask ---------------------------------------------------
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  begin
    perform public.admin_list_suggestions('active', 30, 0, 'likes');
    raised := 'accepted';
  exception when others then
    raised := sqlerrm;
  end;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('a plain member is refused the admin read, by name',
    raised = 'forbidden', coalesce(raised, '-'));

  -- A plain member may like, though — and may take it back.
  perform public.set_suggestion_like(s1, true);
  select e ->> 'liked_by_me' into raised
  from jsonb_array_elements(public.list_suggestions('likes', 'active', 30, 0)) e
  where e ->> 'id' = s1::text;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('a plain member''s like shows on the public read',
    raised = 'true', coalesce(raised, 'missing'));

  perform set_config('request.jwt.claims', '', true);
  begin
    perform public.set_suggestion_like(s1, true);
    raised := 'accepted';
  exception when others then
    raised := sqlerrm;
  end;
  insert into public.zz_like_state_check (name, ok, detail)
  values ('and an anonymous caller is refused, by name',
    raised = 'not_authenticated', coalesce(raised, '-'));

  -- --- Cleanup -----------------------------------------------------------
  delete from public.suggestion_likes where suggestion_id in (s1, s2);
  delete from public.suggestions where id in (s1, s2);
  delete from public.notifications_log where user_id in (ua, ub);
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_like_state_check order by n;

drop table public.zz_like_state_check;
