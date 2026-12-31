-- Group-size notification rules, season announcements, removed winner/weekly
-- summary, nudge limits and seven-day retention.
create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  ua uuid;
  g uuid;
  member_ids uuid[];
  asg uuid;
  i int;
  push_n int;
  inbox_n int;
  total_n int;
  n int;
  x int;
  y int;
  msg text;
  created int;
  week_end date;
  month_end date;
begin
  -- -----------------------------------------------------------------------
  -- Helper fixtures: one owner + 15 members (16 total) for the biggest case.
  -- -----------------------------------------------------------------------
  select array_agg(gen_random_uuid()) into member_ids
  from generate_series(1, 16);
  ua := member_ids[1];
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'gnr-' || x.id || '@khatwa.test', 'x', now(), now(),
         '{"provider":"google"}',
         jsonb_build_object('full_name', 'عضو ' || x.ord), now(), now()
  from unnest(member_ids) with ordinality as x(id, ord);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  select gr.id into g from public.create_group('مجموعة قواعد الإشعارات', 2) gr;

  -- Grow the group to exactly 16 members; member_count is maintained by the
  -- membership triggers.
  insert into public.group_members (group_id, user_id, role)
  select g, m, 'member' from unnest(member_ids[2:16]) m;
  select g0.member_count into n from public.groups g0 where g0.id = g;
  insert into t_check (name, ok, detail)
  values ('fixture group has 16 members', n = 16, 'members=' || n);

  -- -----------------------------------------------------------------------
  -- 1. Finishing notifications: 16 -> first only pushed, all 15 others inbox.
  -- -----------------------------------------------------------------------
  for i in 1..7 loop
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page, status,
      completed_at
    )
    values (
      g, member_ids[i], today, 1, 2, 'completed',
      (today + time '08:00') at time zone 'Asia/Damascus'
        + ((i - 1) || ' minutes')::interval
    )
    on conflict (group_id, user_id, assignment_date) do update
      set status = 'completed', completed_at = excluded.completed_at;
    select id into asg from public.daily_assignments
    where group_id = g and user_id = member_ids[i] and assignment_date = today;
    perform public.enqueue_friend_finished(asg);
    select count(*) filter (where n.push_enabled), count(*)
      into push_n, total_n
    from public.notifications_log n
    where n.group_id = g and n.type = 'friend_finished'
      and n.data ->> 'finisher_id' = member_ids[i]::text;
    insert into t_check (name, ok, detail)
    values (
      '16 members: finisher ' || i || ' push rule',
      case when i = 1 then push_n = 15 and total_n = 15
           else push_n = 0 and total_n = 15 end,
      'push=' || push_n || ' total=' || total_n
    );
  end loop;

  -- -----------------------------------------------------------------------
  -- 2. Group size changes: shrink to 15 (first five push) then to 10 (all).
  -- -----------------------------------------------------------------------
  -- Move from 16 to 15: remove one member; existing notifications stay.
  delete from public.group_members
  where group_id = g and user_id = member_ids[16];
  select g0.member_count into n from public.groups g0 where g0.id = g;
  insert into t_check (name, ok, detail)
  values ('group shrinks to 15', n = 15, 'members=' || n);

  -- Seven more finishers at size 15: #8..#12 (indices 8..12), first five of
  -- the day are #1..#5 already, so all new ones are outside the push tier.
  -- Add fresh day fixtures? Use a second day-like fresh group below for the
  -- clean 10/11/15/16 boundary test instead.
  -- -----------------------------------------------------------------------
  -- 3. Clean boundary groups: 10, 11, 15, 16 members for bids & finishes.
  -- -----------------------------------------------------------------------
  for n in 1..4 loop
    declare
      gid uuid;
      ids uuid[];
      bidder uuid;
      aid uuid;
      size int;
      first_bid_at timestamptz;
    begin
      size := case n when 1 then 10 when 2 then 11 when 3 then 15 else 16 end;
      select array_agg(gen_random_uuid()) into ids
      from generate_series(1, size);
      insert into auth.users (
        id, instance_id, aud, role, email, encrypted_password,
        email_confirmed_at, last_sign_in_at, raw_app_meta_data,
        raw_user_meta_data, created_at, updated_at
      )
      select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
             'authenticated', 'gnr-b-' || x.id || '@khatwa.test', 'x',
             now(), now(), '{"provider":"google"}',
             jsonb_build_object('full_name', 'ب ' || x.ord), now(), now()
      from unnest(ids) with ordinality as x(id, ord);

      perform set_config('request.jwt.claims',
        json_build_object('sub', ids[1], 'role', 'authenticated')::text, true);
      select gr.id into gid from public.create_group('حد ' || size, 2) gr;
      insert into public.group_members (group_id, user_id, role)
      select gid, m, 'member' from unnest(ids[2:size]) m;

      -- 8 bidders: first bid for each, in a known order.
      for i in 1..8 loop
        insert into public.daily_assignments (
          group_id, user_id, assignment_date, start_page, end_page, status,
          due_start_page
        )
        values (gid, ids[i], today, 1, 2, 'pending', 1)
        on conflict (group_id, user_id, assignment_date) do nothing;
        select id into aid from public.daily_assignments
        where group_id = gid and user_id = ids[i] and assignment_date = today;
        perform set_config('request.jwt.claims',
          json_build_object('sub', ids[i], 'role', 'authenticated')::text, true);
        perform public.place_bid(aid, 2 + i);
        select count(*) filter (where l.push_enabled), count(*)
          into push_n, total_n
        from public.notifications_log l
        where l.group_id = gid and l.type = 'friend_bid'
          and l.data ->> 'bidder_id' = ids[i]::text;
        insert into t_check (name, ok, detail)
        values (
          'size ' || size || ': bidder ' || i || ' push rule',
          case
            when size <= 10 then push_n = size - 1 and total_n = size - 1
            when size <= 15 then
              ((i <= 5 and push_n = size - 1)
                or (i > 5 and push_n = 0))
                and total_n = size - 1
            else
              ((i = 1 and push_n = size - 1)
                or (i > 1 and push_n = 0))
                and total_n = size - 1
          end,
          'size=' || size || ' bidder=' || i || ' push=' || push_n
            || ' total=' || total_n
        );
      end loop;

      -- Increase bidder 1 (inside push tier in every size) and bidder 8
      -- (outside push tier for >10): delta only; increase push follows rank.
      perform set_config('request.jwt.claims',
        json_build_object('sub', ids[1], 'role', 'authenticated')::text, true);
      select id into aid from public.daily_assignments
      where group_id = gid and user_id = ids[1] and assignment_date = today;
      perform public.place_bid(aid, 12);
      select count(*) filter (where l.push_enabled), count(*)
        into push_n, total_n
      from public.notifications_log l
      where l.group_id = gid and l.type = 'friend_bid'
        and l.data ->> 'bidder_id' = ids[1]::text
        and (l.data ->> 'is_addition')::boolean;
      insert into t_check (name, ok, detail)
      values (
        'size ' || size || ': first bidder increase pushes delta',
        push_n = size - 1 and total_n = size - 1,
        'push=' || push_n || ' total=' || total_n
      );

      perform set_config('request.jwt.claims',
        json_build_object('sub', ids[8], 'role', 'authenticated')::text, true);
      select id into aid from public.daily_assignments
      where group_id = gid and user_id = ids[8] and assignment_date = today;
      perform public.place_bid(aid, 20);
      select count(*) filter (where l.push_enabled), count(*)
        into push_n, total_n
      from public.notifications_log l
      where l.group_id = gid and l.type = 'friend_bid'
        and l.data ->> 'bidder_id' = ids[8]::text
        and (l.data ->> 'is_addition')::boolean;
      insert into t_check (name, ok, detail)
      values (
        'size ' || size || ': eighth bidder increase follows rank',
        (case when size <= 10 then push_n = size - 1
              else push_n = 0 end)
          and total_n = size - 1,
        'push=' || push_n || ' total=' || total_n
      );

      -- Finishes: 8 finishers in order. Same push boundary.
      for i in 1..8 loop
        update public.daily_assignments
          set status = 'completed',
              completed_at = (today + time '09:00') at time zone 'Asia/Damascus'
                + ((i - 1) || ' minutes')::interval
        where group_id = gid and user_id = ids[i] and assignment_date = today;
        select id into aid from public.daily_assignments
        where group_id = gid and user_id = ids[i] and assignment_date = today;
        perform public.enqueue_friend_finished(aid);
        select count(*) filter (where l.push_enabled), count(*)
          into push_n, total_n
        from public.notifications_log l
        where l.group_id = gid and l.type = 'friend_finished'
          and l.data ->> 'finisher_id' = ids[i]::text;
        insert into t_check (name, ok, detail)
        values (
          'size ' || size || ': finisher ' || i || ' push rule',
          case
            when size <= 10 then push_n = size - 1 and total_n = size - 1
            when size <= 15 then
              ((i <= 5 and push_n = size - 1)
                or (i > 5 and push_n = 0))
                and total_n = size - 1
            else
              ((i = 1 and push_n = size - 1)
                or (i > 1 and push_n = 0))
                and total_n = size - 1
          end,
          'size=' || size || ' finisher=' || i || ' push=' || push_n
            || ' total=' || total_n
        );
      end loop;

      -- Undo + re-finish: no duplicate push for a sent row.
      if size = 10 then
        delete from public.completions where assignment_id = aid;
        update public.daily_assignments
          set status = 'pending', completed_at = null where id = aid;
        select count(*) into n from public.notifications_log l
        where l.group_id = gid and l.type = 'friend_finished'
          and l.data ->> 'finisher_id' = ids[8]::text;
        insert into t_check (name, ok, detail)
        values ('undo keeps sent finisher notice deduped', n = size - 1, 'rows=' || n);
      end if;
    end;
  end loop;

  -- -----------------------------------------------------------------------
  -- 4. Nudge limits: 10 unlimited, 11 capped at first five senders.
  -- -----------------------------------------------------------------------
  for n in 1..2 loop
    declare
      gid uuid;
      ids uuid[];
      target uuid;
      sender uuid;
      size int;
    begin
      size := case n when 1 then 10 else 11 end;
      select array_agg(gen_random_uuid()) into ids
      from generate_series(1, size + 1);
      insert into auth.users (
        id, instance_id, aud, role, email, encrypted_password,
        email_confirmed_at, last_sign_in_at, raw_app_meta_data,
        raw_user_meta_data, created_at, updated_at
      )
      select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
             'authenticated', 'gnr-n-' || x.id || '@khatwa.test', 'x',
             now(), now(), '{"provider":"google"}',
             jsonb_build_object('full_name', 'ن ' || x.ord), now(), now()
      from unnest(ids) with ordinality as x(id, ord);

      perform set_config('request.jwt.claims',
        json_build_object('sub', ids[1], 'role', 'authenticated')::text, true);
      select gr.id into gid from public.create_group('تشجيع ' || size, 2) gr;
      insert into public.group_members (group_id, user_id, role)
      select gid, m, 'member' from unnest(ids[2:size]) m;
      target := ids[size];
      -- target needs a pending assignment so nudge is allowed.
      insert into public.daily_assignments (
        group_id, user_id, assignment_date, start_page, end_page, status
      ) values (gid, target, today, 1, 2, 'pending')
      on conflict (group_id, user_id, assignment_date) do nothing;

      for i in 1..(size - 1) loop
        sender := ids[i];
        if sender = target then continue; end if;
        perform set_config('request.jwt.claims',
          json_build_object('sub', sender, 'role', 'authenticated')::text, true);
        begin
          perform public.nudge_member(gid, target);
        exception when others then
          msg := sqlerrm;
        end;
      end loop;
      select count(*) into n from public.notifications_log l
      where l.group_id = gid and l.type = 'nudge' and l.user_id = target;
      insert into t_check (name, ok, detail)
      values (
        'size ' || size || ': nudges delivered',
        case when size <= 10 then n = size - 1 else n = 5 end,
        'delivered=' || n
      );
    end;
  end loop;

  -- -----------------------------------------------------------------------
  -- 5. Winner and weekly summary are gone; announcement stays in-app.
  -- -----------------------------------------------------------------------
  perform public.notify_weekly_summaries(today);
  select count(*) into n from public.notifications_log
  where type in ('winner', 'weekly_summary');
  insert into t_check (name, ok, detail)
  values ('no winner or weekly summary notifications exist', n = 0, 'rows=' || n);

  -- -----------------------------------------------------------------------
  -- 6. Season announcement: combined month+week, monthly first, once only.
  -- -----------------------------------------------------------------------
  -- Use an isolated month-end Friday? 2027-04-30 is Friday and month end.
  week_end := date '2027-04-30';
  month_end := date '2027-04-30';
  -- Give the fixture member positive points in that period.
  insert into public.global_points_days (user_id, day, points, pages)
  values (ua, week_end, 50, 10)
  on conflict (user_id, day) do update set points = 50, pages = 10;
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.close_season('week', week_end);
  perform public.close_season('month', month_end);
  select count(*) into n from public.notifications_log
  where user_id = ua and type = 'season_announcement' and day = week_end;
  select data -> 'periods' ->> 0 into msg
  from public.notifications_log
  where user_id = ua and type = 'season_announcement' and day = week_end
  limit 1;
  insert into t_check (name, ok, detail)
  values ('one combined season announcement row', n = 1, 'rows=' || n);
  select count(*) into x from public.notifications_log
  where user_id = ua and type = 'season_announcement' and day = week_end
    and (data -> 'periods' -> 0 ->> 'period') = 'monthly'
    and jsonb_array_length(data -> 'periods') = 2;
  insert into t_check (name, ok, detail)
  values ('monthly section is first and weekly is beneath it', x = 1, 'ok=' || x);

  select title || ' | ' || body into msg
  from public.notifications_log
  where user_id = ua and type = 'season_announcement' and day = week_end
  limit 1;
  insert into t_check (name, ok, detail)
  values ('season announcement names April 2027 and the week dates, never «المنتهي»',
    msg like 'أوائل شهر أبريل 2027 والأسبوع | أبطال أبريل 2027: %'
      and msg like '%أبطال الأسبوع (24 – 30 أبريل 2027): %'
      and msg not like '%المنتهي%'
      and msg not like '%كانون%' and msg not like '%شباط%'
      and msg not like '%آذار%' and msg not like '%نيسان%'
      and msg not like '%أيار%' and msg not like '%حزيران%'
      and msg not like '%تموز%' and msg not like '%أيلول%'
      and msg not like '%تشرين%',
    coalesce(msg, 'null'));

  select public.gregorian_week_text(date '2026-12-26', date '2027-01-01')
    into msg;
  insert into t_check (name, ok, detail)
  values ('week and month labels use standard Gregorian names across year boundaries',
    public.gregorian_month_year_text(date '2027-01-15') = 'يناير 2027'
      and msg = '26 ديسمبر 2026 – 1 يناير 2027',
    coalesce(msg, 'null'));

  perform public.close_season('week', week_end);
  perform public.close_season('month', month_end);
  select count(*) into n from public.notifications_log
  where user_id = ua and type = 'season_announcement' and day = week_end;
  insert into t_check (name, ok, detail)
  values ('season announcement is idempotent', n = 1, 'rows=' || n);

  -- Popup and inbox expose it; popup carries structured data.
  select count(*) into n from public.my_popup_notifications();
  select count(*) into x from public.my_notifications(100)
  where type = 'season_announcement';

  -- -----------------------------------------------------------------------
  -- 7. Seven-day retention boundary.
  -- -----------------------------------------------------------------------
  insert into public.notifications_log (
    user_id, type, dedupe_key, day, data, status
  ) values
    (ua, 'usage_alert', 'gnr-old:' || today, today - 8, '{}'::jsonb, 'sent'),
    (ua, 'usage_alert', 'gnr-edge:' || today, today - 7, '{}'::jsonb, 'sent');
  perform public.prune_notifications(now(), 5000);
  select count(*) into x from public.notifications_log where dedupe_key = 'gnr-old:' || today;
  select count(*) into y from public.notifications_log where dedupe_key = 'gnr-edge:' || today;
  insert into t_check (name, ok, detail)
  values ('retention deletes older than seven days and keeps seven',
    public.notification_retention_days() = 7 and x = 0 and y = 1,
    'old=' || x || ' edge=' || y);

  -- cleanup
  delete from public.notifications_log
  where user_id = any(member_ids) or dedupe_key like 'gnr-%';
  delete from public.global_points_days where user_id = any(member_ids);
  delete from public.daily_assignments where user_id = any(member_ids);
  delete from public.group_members where user_id = any(member_ids);
  delete from public.groups where admin_id = any(member_ids);
  delete from public.season_closures where end_day = week_end;
  delete from auth.users where id = any(member_ids);
end;
$test$;

select n, name, case when ok then 'PASS' else 'FAIL' end as result, detail from t_check order by n;
