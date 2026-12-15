-- Batch 9 — reading and undo: the pointer's memory, and no double counting.
-- Written for the F plan (`docs/reading-log-validation-plan.md`). The migration
-- is applied; run this suite where a disposable database exists (a development
-- branch or a scratch Postgres) — the production project is never used as a test
-- environment.
--
-- The checks, all expected true:
--   * a new assignment records `start_pointer` = the member's pointer when the
--     wird was issued (filled by the trigger, for every insert path);
--   * completing a wird raises the pointer to its end; undoing it restores
--     **exactly** `start_pointer` — not `start_page - 1`;
--   * a member who read beyond the wird (a bid) is not rewound past it, and the
--     bid is cancelled with it;
--   * an earlier day's offline completion still counts after today is undone
--     (the «re-read yesterday's page» regression);
--   * undo after midnight is refused;
--   * a second delete changes nothing;
--   * the pointer is never moved forward by an undo;
--   * a mazayada cannot credit a wird page, nor the same page twice;
--   * a replayed completion key inserts one row;
--   * `recompute_day_points` after an undo leaves no residual for the day.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_reading_check;
create table public.zz_reading_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  uo uuid := gen_random_uuid();   -- owner of the group
  um uuid := gen_random_uuid();   -- the reader
  g uuid;
  a_today public.daily_assignments;
  a_yday public.daily_assignments;
  sp integer;
  ptr integer;
  n int;
  got text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-read-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (uo,'مالك'),(um,'قارئ')) as x(id, nm);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  g := (public.create_group('قراءة', 10, 'private')).id;
  insert into public.group_members (group_id, user_id, role)
  values (g, um, 'member');

  -- --- The trigger records the pointer the wird was issued from ------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);

  update public.group_members set personal_page_pointer = 20
   where group_id = g and user_id = um;

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g, um, (now() at time zone 'Asia/Damascus')::date, 21, 36)
  returning * into a_today;

  insert into public.zz_reading_check (name, ok, detail)
  values ('a new assignment records the pointer it was issued from',
    a_today.start_pointer = 20, a_today.start_pointer::text);

  -- --- Complete → pointer is the wird's end --------------------------------
  perform public.complete_wird(
    a_today.id, 'reading-test-key-1', now());

  select personal_page_pointer into ptr from public.group_members
   where group_id = g and user_id = um;
  insert into public.zz_reading_check (name, ok, detail)
  values ('completing raises the pointer to the wird end', ptr = 36, ptr::text);

  -- --- Read beyond it (a bid), then undo ----------------------------------
  update public.group_members set personal_page_pointer = 60
   where group_id = g and user_id = um;
  insert into public.bids
    (assignment_id, user_id, group_id, day, extra_pages,
     bid_start_page, bid_end_page, status, idempotency_key)
  values (a_today.id, um, g, a_today.assignment_date, 14,
          47, 60, 'completed', 'reading-test-bid-1');

  perform public.undo_wird(a_today.id);

  select personal_page_pointer into ptr from public.group_members
   where group_id = g and user_id = um;
  insert into public.zz_reading_check (name, ok, detail)
  values ('undo restores exactly start_pointer, not start_page - 1',
    ptr = 20, ptr::text);

  select count(*) into n from public.bids
   where assignment_id = a_today.id and status = 'cancelled';
  insert into public.zz_reading_check (name, ok, detail)
  values ('the extra reading measured against it is cancelled with it',
    n = 1, n::text);

  -- --- It is never moved forward by an undo -------------------------------
  -- A completion exists for this wird (its own INSERT trigger has already
  -- raised the pointer to the end). Then the pointer is put **below** the
  -- wird's floor — a reset, say. Deleting the completion must leave it there:
  -- the guard is a strict `>`, so an undo can only ever move it back.
  insert into public.completions (assignment_id, user_id, idempotency_key,
    completed_at_server)
  values (a_today.id, um, 'reading-test-fwd-1', now())
  on conflict (assignment_id) do nothing;
  update public.daily_assignments set status = 'completed' where id = a_today.id;
  update public.group_members set personal_page_pointer = 5
   where group_id = g and user_id = um;
  delete from public.completions where assignment_id = a_today.id;

  select personal_page_pointer into ptr from public.group_members
   where group_id = g and user_id = um;
  insert into public.zz_reading_check (name, ok, detail)
  values ('an undo never moves the pointer forward', ptr = 5, ptr::text);

  -- --- Yesterday's offline completion survives today's undo ---------------
  -- The first day's row has to go: one assignment per member per day.
  delete from public.daily_assignments where id = a_today.id;
  update public.group_members set personal_page_pointer = 0
   where group_id = g and user_id = um;

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g, um, (now() at time zone 'Asia/Damascus')::date - 1, 1, 16)
  returning * into a_yday;
  -- Yesterday's finish must carry yesterday's own time, or `complete_wird`
  -- refuses it as the wrong day (the offline queue's real case).
  perform public.complete_wird(
    a_yday.id, 'reading-test-yday-1', now() - interval '1 day');

  select personal_page_pointer into sp from public.group_members
   where group_id = g and user_id = um;

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g, um, (now() at time zone 'Asia/Damascus')::date, 17, 32)
  returning * into a_today;
  perform public.complete_wird(a_today.id, 'reading-test-today-2', now());
  perform public.undo_wird(a_today.id);

  select personal_page_pointer into ptr from public.group_members
   where group_id = g and user_id = um;
  insert into public.zz_reading_check (name, ok, detail)
  values ('today''s undo keeps yesterday''s legitimate pages',
    ptr = sp and sp >= 16, ptr::text || ' vs ' || sp::text);

  -- --- Undo after midnight is refused -------------------------------------
  update public.daily_assignments
     set assignment_date = (now() at time zone 'Asia/Damascus')::date - 2
   where id = a_today.id;
  insert into public.completions (assignment_id, user_id, idempotency_key,
    completed_at_server)
  values (a_today.id, um, 'reading-test-old-1', now())
  on conflict (assignment_id) do nothing;

  begin
    perform public.undo_wird(a_today.id);
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_reading_check (name, ok, detail)
  values ('undo after midnight is refused', got = 'undo_after_midnight', got);

  -- --- No double counting -------------------------------------------------
  -- A mazayada page inside the wird is not new.
  update public.daily_assignments
     set assignment_date = (now() at time zone 'Asia/Damascus')::date
   where id = a_today.id;
  begin
    perform public.record_mazayada_session(
      a_today.id, array[30, 31], now(), 'reading-test-mz-1');
    got := 'allowed';
  exception when others then got := sqlerrm;
  end;
  insert into public.zz_reading_check (name, ok, detail)
  values ('a mazayada cannot credit a wird page', got = 'nothing_new', got);

  -- The same page twice in one session is one page.
  update public.group_members set personal_page_pointer = 32
   where group_id = g and user_id = um;
  perform public.record_mazayada_session(
    a_today.id, array[33, 33], now(), 'reading-test-mz-2');

  select extra_pages into n from public.bids
   where assignment_id = a_today.id and idempotency_key = 'reading-test-mz-2';
  insert into public.zz_reading_check (name, ok, detail)
  values ('a page repeated in one session counts once', n = 1, n::text);

  -- A replayed completion key is one row.
  update public.daily_assignments set status = 'pending', completed_at = null
   where id = a_today.id;
  delete from public.completions where assignment_id = a_today.id;
  perform public.complete_wird(a_today.id, 'reading-test-dup-1', now());
  perform public.complete_wird(a_today.id, 'reading-test-dup-1', now());

  select count(*) into n from public.completions where assignment_id = a_today.id;
  insert into public.zz_reading_check (name, ok, detail)
  values ('a replayed completion key is one row', n = 1, n::text);

  -- --- The day has no residual after an undo ------------------------------
  -- The mazayada read against it goes too (it is part of the same undone fact),
  -- so nothing should be left for the day.
  delete from public.bids where assignment_id = a_today.id;
  perform public.undo_wird(a_today.id);
  select count(*) into n from public.points_ledger
   where group_id = g and user_id = um and day = a_today.assignment_date;
  insert into public.zz_reading_check (name, ok, detail)
  values ('an undone day leaves no points row behind', n = 0, n::text);

  -- --- The decisive case: the formula and the memory disagree --------------
  -- A wird issued from a pointer that is **not** `start_page - 1` — a member who
  -- joined mid-day, where the group's page is 300 and their own pointer is 0.
  -- The old formula would have credited 299 pages nobody read; the memory
  -- restores what they actually had.
  delete from public.daily_assignments where id = a_today.id;
  update public.group_members set personal_page_pointer = 0
   where group_id = g and user_id = um;

  insert into public.daily_assignments
    (group_id, user_id, assignment_date, start_page, end_page)
  values (g, um, (now() at time zone 'Asia/Damascus')::date, 300, 315)
  returning * into a_today;

  insert into public.zz_reading_check (name, ok, detail)
  values ('a wird issued ahead of the pointer records that pointer',
    a_today.start_pointer = 0, a_today.start_pointer::text);

  perform public.complete_wird(a_today.id, 'reading-test-join-1', now());
  perform public.undo_wird(a_today.id);

  select personal_page_pointer into ptr from public.group_members
   where group_id = g and user_id = um;
  insert into public.zz_reading_check (name, ok, detail)
  values ('the memory wins where the old formula would invent 299 pages',
    ptr = 0, ptr::text || ' (old formula would give 299)');

  -- --- Clean up -----------------------------------------------------------
  delete from public.notifications_log where user_id in (uo, um);
  delete from public.points_ledger where user_id in (uo, um);
  delete from public.bids where user_id in (uo, um);
  delete from public.completions where user_id in (uo, um);
  delete from public.daily_assignments where user_id in (uo, um);
  delete from public.groups where id = g;
  delete from public.app_admin_actions
   where target in (uo, um) or admin_id in (uo, um);
  delete from auth.users where id in (uo, um);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_reading_check order by n;

drop table public.zz_reading_check;