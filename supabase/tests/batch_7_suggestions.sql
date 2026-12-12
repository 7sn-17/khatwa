-- Batch 7 — «رأيك مسموع», proven live.
--
-- Run as one script in the SQL editor / through MCP. It builds one app admin
-- and three members, then drives the real RPCs and asserts what the app reads.
--
-- One `do` block is one transaction, so `now()` is the same for every row it
-- creates; the ordering checks therefore set `created_at` by hand before they
-- read, or "newest first" would be a coin toss between equal timestamps.
--
-- What it proves:
--   * a suggestion is created with **no sender anywhere** — the table has no
--     author column and the read shape carries none;
--   * the text rules hold (a short title, a long one, a long body and an
--     invalid category are each refused), and so does the daily limit;
--   * a like moves the counter and `liked_by_me`, and the second tap removes it;
--   * the active list orders by likes (newest on a tie) or by newest, and
--     «تم تنفيذها» sits in its own scope;
--   * a non-admin is refused on all three admin calls (`forbidden`) and a
--     signed-out caller is refused (`not_authenticated`);
--   * completing sets `completed_at`, re-opening clears it, and the stats move;
--   * a delete takes the suggestion out of every read while the undo brings it
--     back with its state and its likes, and the trail records both.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  pa uuid := gen_random_uuid();   -- the app admin
  m1 uuid := gen_random_uuid();   -- a member
  m2 uuid := gen_random_uuid();   -- another member
  m3 uuid := gen_random_uuid();   -- a third (for the tie-break)
  s1 uuid;
  s2 uuid;
  s3 uuid;
  got jsonb;
  page jsonb;
  stats jsonb;
  ids uuid[];
  n integer;
  i integer;
  msg text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  key1 text;
begin
  -- ---- fixtures ------------------------------------------------------------
  foreach i in array array[1, 2, 3, 4] loop
    declare
      u uuid := case i when 1 then pa when 2 then m1 when 3 then m2 else m3 end;
    begin
      insert into auth.users (
        id, instance_id, aud, role, email, encrypted_password,
        email_confirmed_at, last_sign_in_at, raw_app_meta_data,
        raw_user_meta_data, created_at, updated_at
      )
      values (
        u, '00000000-0000-0000-0000-000000000000', 'authenticated',
        'authenticated', 'sb-sug-' || u || '@khatwa.test', 'x', now(), now(),
        jsonb_build_object('provider', 'google'),
        jsonb_build_object('full_name', 'عضو'), now(), now()
      );
      insert into public.profiles (id, display_name) values (u, 'عضو')
        on conflict (id) do update set display_name = excluded.display_name;
    end;
  end loop;
  -- Runs as the platform role, which is exactly what the trigger allows.
  update public.profiles set is_app_admin = true where id = pa;

  key1 := md5(m1::text || today::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);

  -- =========================================================================
  -- A. Creating — and the sender that is never stored
  -- =========================================================================
  select public.create_suggestion(
    'تذكير قبل انتهاء اليوم', 'كيف ستعمل؟', 'new_feature'
  ) into got;
  s1 := (got ->> 'id')::uuid;

  insert into t_check (name, ok, detail) values
    ('a created suggestion comes back in the public shape only',
     coalesce(got ->> 'status' = 'open', false)
       and coalesce((got ->> 'likes_count')::int = 0, false)
       and coalesce((got ->> 'liked_by_me')::boolean = false, false)
       and got ->> 'category' = 'new_feature'
       and got ? 'title' and got ? 'body'
       and not (got ? 'author_id') and not (got ? 'created_at'),
     got::text);

  select count(*) into n
  from information_schema.columns
  where table_schema = 'public' and table_name = 'suggestions'
    and column_name in
      ('author_id', 'user_id', 'created_by', 'sender_id', 'is_anonymous');
  insert into t_check (name, ok, detail) values
    ('the suggestions table has no sender column at all', n = 0,
     'sender_columns=' || n);

  -- The trim is the server's, so a padded short title is still short.
  begin
    perform public.create_suggestion('   اقتراح   ', '', 'improvement');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a title under eight characters is refused', msg = 'title_too_short', msg);

  begin
    perform public.create_suggestion(repeat('ط', 61), '', 'improvement');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a title over sixty characters is refused', msg = 'title_too_long', msg);

  begin
    perform public.create_suggestion(
      'عنوان صالح تماماً', repeat('ع', 301), 'other'
    );
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a body over three hundred characters is refused',
     msg = 'body_too_long', msg);

  begin
    perform public.create_suggestion('عنوان صالح تماماً', '', 'nonsense');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('an unknown category is refused', msg = 'invalid_category', msg);

  -- Two more, so the three named suggestions are available to the reads below.
  select public.create_suggestion('اقتراح للتشجيع عليه', '', 'improvement')
  into got;
  s2 := (got ->> 'id')::uuid;

  select public.create_suggestion('اقتراح ثالث للترتيب', '', 'problem')
  into got;
  s3 := (got ->> 'id')::uuid;

  -- =========================================================================
  -- B. The daily limit
  -- =========================================================================
  -- Ten are allowed per member per Damascus day. m1 has three now, so seven
  -- more fit and the eleventh is refused. A rejected title never counts.
  for i in 1..7 loop
    select public.create_suggestion('اقتراح رقم ' || i || ' للاختبار', '', 'other')
    into got;
  end loop;

  begin
    perform public.create_suggestion('الاقتراح الحادي عشر', '', 'other');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('the eleventh suggestion of the day is refused',
     msg = 'rate_limited', msg);

  select count(*) into n
  from public.suggestion_sends where sender_key = key1;
  insert into t_check (name, ok, detail) values
    ('the counter is keyed by a daily hash, never by a member id',
     n = 10, 'sent_today=' || n);

  -- One transaction means one `now()`: the ordering checks need real
  -- timestamps, so the three named suggestions get distinct, known ones and
  -- the filler rows go far back.
  update public.suggestions
    set created_at = now() - interval '60 minutes' where id = s1;
  update public.suggestions
    set created_at = now() - interval '30 minutes' where id = s2;
  update public.suggestions
    set created_at = now() - interval '10 minutes' where id = s3;
  update public.suggestions
    set created_at = now() - interval '2 days'
    where id not in (s1, s2, s3);

  -- =========================================================================
  -- C. Likes
  -- =========================================================================
  -- m2 likes s1, then m1 likes s1 (s1 = 2); m1 likes s2 and takes it back.
  perform set_config('request.jwt.claims',
    json_build_object('sub', m2, 'role', 'authenticated')::text, true);
  select public.toggle_suggestion_like(s1) into got;

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  select public.toggle_suggestion_like(s1) into got;
  insert into t_check (name, ok, detail) values
    ('a second member''s like moves the server''s own counter',
     coalesce((got ->> 'likes_count')::int = 2, false)
       and coalesce((got ->> 'liked_by_me')::boolean, false),
     got::text);

  select public.toggle_suggestion_like(s2) into got;
  insert into t_check (name, ok, detail) values
    ('a like on a fresh suggestion counts one',
     coalesce((got ->> 'likes_count')::int = 1, false)
       and coalesce((got ->> 'liked_by_me')::boolean, false),
     got::text);

  select public.toggle_suggestion_like(s2) into got;
  insert into t_check (name, ok, detail) values
    ('the second tap removes the like',
     coalesce((got ->> 'likes_count')::int = 0, false)
       and coalesce((got ->> 'liked_by_me')::boolean, true) = false,
     got::text);

  page := public.list_suggestions('likes', 'active', 50, 0);
  insert into t_check (name, ok, detail) values
    ('every active suggestion is in the active page',
     jsonb_array_length(page) = 10, 'rows=' || jsonb_array_length(page));

  insert into t_check (name, ok, detail) values
    ('the most liked suggestion is first, with the server''s own count',
     coalesce((page -> 0 ->> 'id')::uuid = s1, false)
       and coalesce((page -> 0 ->> 'likes_count')::int = 2, false),
     coalesce(page -> 0 ->> 'id', 'none'));

  -- =========================================================================
  -- D. Ordering
  -- =========================================================================
  -- Final counts: s1 = 3 (m1, m2, m3); s2 = 1 (m3); s3 = 1 (m1). s2 and s3
  -- tie, and s3 is the newer of the two, so likes order is s1, s3, s2.
  perform set_config('request.jwt.claims',
    json_build_object('sub', m3, 'role', 'authenticated')::text, true);
  select public.toggle_suggestion_like(s1) into got;
  select public.toggle_suggestion_like(s2) into got;

  perform set_config('request.jwt.claims',
    json_build_object('sub', m1, 'role', 'authenticated')::text, true);
  select public.toggle_suggestion_like(s3) into got;

  page := public.list_suggestions('likes', 'active', 50, 0);
  select coalesce(array_agg((e ->> 'id')::uuid), '{}'::uuid[]) into ids
  from jsonb_array_elements(page) e;
  insert into t_check (name, ok, detail) values
    ('a tie in likes is broken by the newest suggestion',
     ids[1] = s1 and ids[2] = s3 and ids[3] = s2,
     coalesce(ids[2]::text, '?') || ' :: ' || coalesce(ids[3]::text, '?'));

  page := public.list_suggestions('newest', 'active', 50, 0);
  insert into t_check (name, ok, detail) values
    ('the newest sort is the most recent first',
     coalesce((page -> 0 ->> 'id')::uuid = s3, false),
     coalesce(page -> 0 ->> 'id', 'none'));

  -- =========================================================================
  -- E. Who may do what
  -- =========================================================================
  begin
    perform public.admin_set_suggestion_status(s1, 'in_progress');
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a member cannot change a state', msg = 'forbidden', msg);

  begin
    perform public.admin_delete_suggestion(s1);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a member cannot delete a suggestion', msg = 'forbidden', msg);

  begin
    perform public.admin_restore_suggestion(s1);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a member cannot restore a suggestion', msg = 'forbidden', msg);

  perform set_config('request.jwt.claims', '{}', true);
  begin
    perform public.list_suggestions('likes', 'active', 50, 0);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a signed-out caller is refused', msg = 'not_authenticated', msg);

  -- =========================================================================
  -- F. The admin's states, and the stats
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', pa, 'role', 'authenticated')::text, true);

  select public.admin_set_suggestion_status(s1, 'in_progress') into got;
  insert into t_check (name, ok, detail) values
    ('«قيد التنفيذ» keeps the card in the active list',
     coalesce(got ->> 'status' = 'in_progress', false), got ->> 'status');

  select public.get_suggestion_stats() into stats;
  insert into t_check (name, ok, detail) values
    ('the stats count an in-progress suggestion as active',
     coalesce((stats ->> 'in_progress')::int = 1, false)
       and coalesce((stats ->> 'active')::int = 10, false),
     stats::text);

  select public.admin_set_suggestion_status(s1, 'done') into got;
  page := public.list_suggestions('newest', 'active', 50, 0);
  select count(*) into n
  from jsonb_array_elements(page) e where (e ->> 'id')::uuid = s1;
  insert into t_check (name, ok, detail) values
    ('«تم تنفيذها» takes the card out of the active list',
     n = 0 and coalesce(got ->> 'status' = 'done', false),
     'found_in_active=' || n);

  page := public.list_suggestions('newest', 'done', 50, 0);
  insert into t_check (name, ok, detail) values
    ('the implemented scope holds it, and only it',
     jsonb_array_length(page) = 1
       and coalesce((page -> 0 ->> 'id')::uuid = s1, false),
     'rows=' || jsonb_array_length(page));

  select public.admin_set_suggestion_status(s1, 'open') into got;
  page := public.list_suggestions('newest', 'done', 50, 0);
  insert into t_check (name, ok, detail) values
    ('re-opening empties the implemented scope',
     jsonb_array_length(page) = 0
       and coalesce(got ->> 'status' = 'open', false),
     'done_rows=' || jsonb_array_length(page));

  -- =========================================================================
  -- G. Delete, undo, and the trail
  -- =========================================================================
  perform public.admin_delete_suggestion(s1);

  page := public.list_suggestions('likes', 'active', 50, 0);
  select count(*) into n
  from jsonb_array_elements(page) e where (e ->> 'id')::uuid = s1;
  insert into t_check (name, ok, detail) values
    ('a deleted suggestion vanishes from every read', n = 0, 'found=' || n);

  begin
    perform public.toggle_suggestion_like(s1);
    msg := 'ALLOWED';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a deleted suggestion cannot be liked', msg = 'suggestion_not_found', msg);

  select count(*) into n from public.app_admin_actions
  where action = 'suggestion_deleted' and target = s1;
  insert into t_check (name, ok, detail) values
    ('the deletion is in the insert-only trail', n = 1, 'rows=' || n);

  select public.admin_restore_suggestion(s1) into got;
  insert into t_check (name, ok, detail) values
    ('the undo brings it back with its likes and its state',
     coalesce((got ->> 'likes_count')::int = 3, false)
       and coalesce(got ->> 'status' = 'open', false)
       and not (got ? 'deleted_at'),
     got::text);

  select count(*) into n from public.app_admin_actions
  where action = 'suggestion_restored' and target = s1;
  insert into t_check (name, ok, detail) values
    ('the undo is in the trail too', n = 1, 'rows=' || n);

  -- =========================================================================
  -- Clean up
  -- =========================================================================
  delete from public.app_admin_actions
    where target in (select id from public.suggestions);
  delete from public.suggestion_likes;
  delete from public.suggestions;
  delete from public.suggestion_sends where sender_key = key1;
  delete from public.profiles where id in (pa, m1, m2, m3);
  delete from auth.users where id in (pa, m1, m2, m3);
  perform public.refresh_admin_stats();
end;
$test$;

select n, name, ok, detail from t_check order by n;
