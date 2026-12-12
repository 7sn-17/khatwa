-- Batch 6 — the group's wird settings really change the wird, proven live.
--
-- Run as one script in the SQL editor / through MCP. It builds one owner and
-- one group, writes today's assignment the way the 06:00 pass would, then drives
-- the real `update_group` and asserts what the app will read.
--
-- What it proves:
--   * `pages_per_day` reaches today's **pending** row in the same call (the
--     exact reported bug: it saved and Today kept the old range);
--   * `p_start_page` is a real write: it moves `current_group_page` to
--     `start - 1`, and the recomputed row's due range begins at that page;
--   * a **settled** row is never rewritten — the day's history stays;
--   * `group_wird_effect` answers honestly: `applied_today` true while a row is
--     pending, false once the day is settled;
--   * `finalize_group_day` lands the pointer on the day's own `due_end_page`,
--     so raising the page count after a settled day cannot skip pages;
--   * a non-admin is refused (`not_admin`) and an out-of-range start page is
--     refused (`invalid_start_page`).

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  me uuid := gen_random_uuid();
  g uuid;
  n integer;
  msg text;
  row_state record;
  group_state record;
  effect jsonb;
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    last_sign_in_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  )
  values (
    me, '00000000-0000-0000-0000-000000000000', 'authenticated',
    'authenticated', 'sb-wird-' || me || '@khatwa.test', 'x', now(), now(),
    jsonb_build_object('provider', 'google'),
    jsonb_build_object('full_name', 'مالك الورد'), now(), now()
  )
  on conflict (id) do nothing;

  perform set_config('request.jwt.claims',
    json_build_object('sub', me, 'role', 'authenticated')::text, true);
  select (public.create_group('مجموعة الورد', 2, 'private')).id into g;

  -- The 06:00 pass, written by hand so the test never distributes for the real
  -- groups in the database: pointer 0, two pages → 1..2.
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page, status
  )
  values (g, me, today, 1, 2, 1, 2, 'pending')
  on conflict (group_id, user_id, assignment_date) do nothing;

  -- -----------------------------------------------------------------------
  -- 1. Pages per day reaches today's pending range, in the same call
  -- -----------------------------------------------------------------------
  perform public.update_group(g, p_pages := 4);

  select pages_per_day, current_group_page into group_state
  from public.groups where id = g;
  select start_page, end_page, due_start_page, due_end_page, status into row_state
  from public.daily_assignments
  where group_id = g and assignment_date = today and user_id = me;

  insert into t_check (name, ok, detail)
  values (
    'a new page count rewrites today''s pending range',
    group_state.pages_per_day = 4
      and row_state.start_page = 1
      and row_state.end_page = 4
      and row_state.due_end_page = 4
      and row_state.status = 'pending',
    'pages=' || group_state.pages_per_day ||
    ' range=' || row_state.start_page || '-' || row_state.end_page ||
    ' due=' || row_state.due_start_page || '-' || row_state.due_end_page
  );

  select public.group_wird_effect(g) into effect;
  insert into t_check (name, ok, detail)
  values (
    'the effect read says the change is live today',
    (effect ->> 'applied_today')::boolean
      and (effect ->> 'pending_today')::int = 1,
    effect::text
  );

  -- -----------------------------------------------------------------------
  -- 2. The start page is a real write
  -- -----------------------------------------------------------------------
  perform public.update_group(g, p_start_page := 10, p_pages := 3);

  select pages_per_day, current_group_page into group_state
  from public.groups where id = g;
  select start_page, end_page, due_start_page, due_end_page into row_state
  from public.daily_assignments
  where group_id = g and assignment_date = today and user_id = me;

  insert into t_check (name, ok, detail)
  values (
    'the start page moves the group pointer and today''s due range',
    group_state.current_group_page = 9
      and group_state.pages_per_day = 3
      and row_state.due_start_page = 10
      and row_state.due_end_page = 12,
    'pointer=' || group_state.current_group_page ||
    ' due=' || row_state.due_start_page || '-' || row_state.due_end_page
  );

  -- -----------------------------------------------------------------------
  -- 3. A settled day is history and is never rewritten
  -- -----------------------------------------------------------------------
  update public.daily_assignments
  set status = 'completed', completed_at = now()
  where group_id = g and assignment_date = today and user_id = me;

  perform public.update_group(g, p_pages := 1);

  select start_page, end_page, due_start_page, due_end_page, status into row_state
  from public.daily_assignments
  where group_id = g and assignment_date = today and user_id = me;

  insert into t_check (name, ok, detail)
  values (
    'a completed day keeps its range',
    -- Exactly what the last live recompute wrote in step 2: backlog 1..9 plus
    -- the due 10..12. Changing the count again cannot touch it.
    row_state.status = 'completed'
      and row_state.start_page = 1
      and row_state.end_page = 12
      and row_state.due_start_page = 10
      and row_state.due_end_page = 12,
    'status=' || row_state.status ||
    ' range=' || row_state.start_page || '-' || row_state.end_page
  );

  select public.group_wird_effect(g) into effect;
  insert into t_check (name, ok, detail)
  values (
    'the effect read says it applies from tomorrow',
    not (effect ->> 'applied_today')::boolean,
    effect::text
  );

  -- -----------------------------------------------------------------------
  -- 4. Finalizing lands on the day's own due end (no skipped pages)
  -- -----------------------------------------------------------------------
  perform public.finalize_group_day(g, today);

  select current_group_page, pages_per_day into group_state
  from public.groups where id = g;
  insert into t_check (name, ok, detail)
  values (
    'the pointer lands on the settled day''s due end, not on pointer+pages',
    group_state.current_group_page = 12,
    'pointer=' || group_state.current_group_page ||
    ' pages=' || group_state.pages_per_day
  );

  -- -----------------------------------------------------------------------
  -- 5. Refusals
  -- -----------------------------------------------------------------------
  begin
    perform public.update_group(g, p_start_page := 700);
    insert into t_check (name, ok, detail)
    values ('an impossible start page is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an impossible start page is refused',
            msg = 'invalid_start_page', msg);
  end;

  perform set_config('request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text,
    true);
  begin
    perform public.update_group(g, p_pages := 2);
    insert into t_check (name, ok, detail)
    values ('a non-admin is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a non-admin is refused', msg = 'not_admin', msg);
  end;

  -- The refusal test above left the claims pointing at a user that does not
  -- exist; the membership trigger records the actor, so restore the owner.
  perform set_config('request.jwt.claims',
    json_build_object('sub', me, 'role', 'authenticated')::text, true);

  -- -----------------------------------------------------------------------
  -- Clean up
  -- -----------------------------------------------------------------------
  delete from public.notifications_log where group_id = g;
  delete from public.group_day_results where group_id = g;
  delete from public.points_ledger where group_id = g;
  delete from public.daily_assignments where group_id = g;
  delete from public.group_members where group_id = g;
  delete from public.groups where id = g;
  delete from auth.users where id = me;
  perform public.refresh_admin_stats();
end;
$test$;

select n, name, ok, detail from t_check order by n;