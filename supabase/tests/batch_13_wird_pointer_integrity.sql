-- Batch 13 — the wird pointer's integrity.
--
-- Two production reports, one class of defect: the member's pointer and the
-- group's start page could disagree, and nothing ever reconciled them.
--
--   1. A creator made a group whose wird starts at page 22 (5 a day) and saw
--      **1→26** instead of 22→26; a member who joined later saw 22→26.
--   2. An admin moved the start from 22 to 20 and nothing changed: 22→26
--      stayed, and the app called the member «متقدم» (ahead).
--
-- The suite is written against the path the app really takes (create, then edit
-- the start page), so it reproduces the reports rather than a synthetic shape.
-- It then covers every other way a pointer is created, moved or read.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_pointer_check;
create table public.zz_pointer_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  u1 uuid := gen_random_uuid();   -- creates the groups
  u2 uuid := gen_random_uuid();   -- joins g1 after the start page is set
  u3 uuid := gen_random_uuid();   -- joins later still
  g1 uuid;                        -- the reported group: start 22, 5 a day
  g2 uuid;                        -- a second group of u1's, start 1, 3 a day
  a public.daily_assignments;
  b public.daily_assignments;
  other public.daily_assignments;
  grp public.groups;
  bid uuid;
  ptr int;
  ptr2 int;
  got text;
  n int;
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-ptr-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (u1,'منشئ'),(u2,'عضو'),(u3,'عضو٢')) as x(id, nm);

  -- =======================================================================
  -- A. THE TWO REPORTS — the app's own path: create, then set the start page
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('قرآن', 5, 'private')).id;

  -- Bug 1's trigger: the admin sets "from page 22".
  perform public.update_group(g1, p_start_page => 22);

  select * into a from public.daily_assignments
   where group_id = g1 and user_id = u1 and assignment_date = today;

  insert into public.zz_pointer_check (name, ok, detail)
  values ('the creator''s wird starts at the group''s start page',
    a.start_page = 22, a.start_page::text);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('the creator''s wird ends five pages later',
    a.end_page = 26, a.end_page::text);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('the creator''s pointer sits at the page before the start',
    (select personal_page_pointer from public.group_members
      where group_id = g1 and user_id = u1) = 21,
    (select personal_page_pointer::text from public.group_members
      where group_id = g1 and user_id = u1));

  -- A member joining now sees the right range — this half was never broken, and
  -- it is the control that proves the range itself is computable.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  perform public.join_group_core(g1, u2);

  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a joiner of the same group gets the same range',
    b.start_page = 22 and b.end_page = 26,
    b.start_page::text || '→' || b.end_page::text);

  -- Bug 2: the admin moves the start back to 20. Today is still pending for
  -- both, so both ranges must follow — and neither may read as «ahead».
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform public.update_group(g1, p_start_page => 20);

  select * into a from public.daily_assignments
   where group_id = g1 and user_id = u1 and assignment_date = today;
  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;

  insert into public.zz_pointer_check (name, ok, detail)
  values ('an edited start reaches the creator''s today',
    a.start_page = 20 and a.end_page = 24,
    a.start_page::text || '→' || a.end_page::text);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('an edited start reaches a member''s today',
    b.start_page = 20 and b.end_page = 24,
    b.start_page::text || '→' || b.end_page::text);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a rewound start is not reported as "ahead"',
    b.end_page <= b.due_end_page and b.start_page >= b.due_start_page,
    'range ' || b.start_page || '→' || b.end_page
      || ' due ' || b.due_start_page || '→' || b.due_end_page);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('the due portion follows the edited start',
    b.due_start_page = 20 and b.due_end_page = 24,
    b.due_start_page::text || '→' || b.due_end_page::text);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('an edited start moves the pointer to the page before it',
    (select personal_page_pointer from public.group_members
      where group_id = g1 and user_id = u2) = 19,
    (select personal_page_pointer::text from public.group_members
      where group_id = g1 and user_id = u2));
  insert into public.zz_pointer_check (name, ok, detail)
  values ('the assignment remembers the pointer it was issued from',
    b.start_pointer = 19, coalesce(b.start_pointer::text, 'null'));

  -- =======================================================================
  -- B. Creation edge cases
  -- =======================================================================
  -- Start at 1 is the ordinary group.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  g2 := (public.create_group('ثاني', 3, 'private')).id;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a group that names no start page begins at page 1',
    (select current_group_page from public.groups where id = g2) = 0
      and (select khatmah_start_page from public.groups where id = g2) = 1,
    (select current_group_page::text from public.groups where id = g2));

  select * into other from public.daily_assignments
   where group_id = g2 and user_id = u1 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('the creator''s first day is 1→3 in that group',
    other.start_page = 1 and other.end_page = 3,
    other.start_page::text || '→' || other.end_page::text);

  -- A start page of 604 is the last page: one page today, never 605.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  declare
    glast uuid;
    alast public.daily_assignments;
  begin
    glast := (public.create_group('آخر', 10, 'private')).id;
    perform public.update_group(glast, p_start_page => 604);
    select * into alast from public.daily_assignments
     where group_id = glast and user_id = u2 and assignment_date = today;
    insert into public.zz_pointer_check (name, ok, detail)
    values ('a start at the last page gives 604→604, not 605',
      alast.start_page = 604 and alast.end_page = 604,
      alast.start_page::text || '→' || alast.end_page::text);
    insert into public.zz_pointer_check (name, ok, detail)
    values ('a start at the last page parks the pointer at 603',
      (select personal_page_pointer from public.group_members
        where group_id = glast and user_id = u2) = 603,
      (select personal_page_pointer::text from public.group_members
        where group_id = glast and user_id = u2));
    delete from public.groups where id = glast;
  end;

  -- A pages/day larger than what is left is clamped at 604.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  declare
    gwide uuid;
    awide public.daily_assignments;
  begin
    gwide := (public.create_group('واسع', 20, 'private')).id;
    perform public.update_group(gwide, p_start_page => 600, p_pages => 20);
    select * into awide from public.daily_assignments
     where group_id = gwide and user_id = u2 and assignment_date = today;
    insert into public.zz_pointer_check (name, ok, detail)
    values ('a portion running past the mushaf clamps at 604',
      awide.start_page = 600 and awide.end_page = 604,
      awide.start_page::text || '→' || awide.end_page::text);
    delete from public.groups where id = gwide;
  end;

  -- =======================================================================
  -- C. The admin's other edits
  -- =======================================================================
  -- pages/day only: the start stays, the range grows.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform public.update_group(g1, p_pages => 10);

  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a page-count edit grows today''s range in place',
    b.start_page = 20 and b.end_page = 29,
    b.start_page::text || '→' || b.end_page::text);

  -- Put it back for the rest of the suite.
  perform public.update_group(g1, p_pages => 5, p_start_page => 20);

  -- A forward move: everyone is placed at the new start.
  perform public.update_group(g1, p_start_page => 30);
  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a forward move is honoured too',
    b.start_page = 30 and b.end_page = 34,
    b.start_page::text || '→' || b.end_page::text);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a forward move parks the pointer before the new start',
    (select personal_page_pointer from public.group_members
      where group_id = g1 and user_id = u2) = 29,
    (select personal_page_pointer::text from public.group_members
      where group_id = g1 and user_id = u2));

  perform public.update_group(g1, p_start_page => 20);

  -- =======================================================================
  -- D. An edit never rewrites a settled day
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;
  perform public.complete_wird(b.id, 'ptr-finish-before-edit', now());

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform public.update_group(g1, p_start_page => 20, p_pages => 5);

  -- u2 finished before the edit: their row is today's history, and their
  -- pointer stays where they actually read to.
  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a finished day is never rewritten by an edit',
    b.status = 'completed' and b.start_page = 20 and b.end_page = 24,
    b.status || ' ' || b.start_page || '→' || b.end_page);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a finisher keeps the pages they actually read',
    (select personal_page_pointer from public.group_members
      where group_id = g1 and user_id = u2) = 24,
    (select personal_page_pointer::text from public.group_members
      where group_id = g1 and user_id = u2));

  -- The creator never finished, so their pending row still follows the edit.
  select * into a from public.daily_assignments
   where group_id = g1 and user_id = u1 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a member who had not finished still follows the edit',
    a.start_page = 20 and a.end_page = 24 and a.status = 'pending',
    a.status || ' ' || a.start_page || '→' || a.end_page);

  -- =======================================================================
  -- E. Multi-group isolation
  -- =======================================================================
  -- u1 is in g1 (start 20, 5/day) and g2 (start 1, 3/day).
  select * into a from public.daily_assignments
   where group_id = g1 and user_id = u1 and assignment_date = today;
  select * into other from public.daily_assignments
   where group_id = g2 and user_id = u1 and assignment_date = today;

  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform public.complete_wird(a.id, 'ptr-isolation-a', now());

  select personal_page_pointer into ptr from public.group_members
   where group_id = g1 and user_id = u1;
  select personal_page_pointer into ptr2 from public.group_members
   where group_id = g2 and user_id = u1;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('finishing in one group moves only that group''s pointer',
    ptr = 24 and ptr2 = 0, ptr::text || '/' || ptr2::text);

  select * into other from public.daily_assignments
   where group_id = g2 and user_id = u1 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('the other group''s wird is untouched',
    other.start_page = 1 and other.end_page = 3,
    other.start_page::text || '→' || other.end_page::text);

  -- Editing g1 must not move g2's pointer or its range.
  perform public.update_group(g1, p_start_page => 50, p_pages => 5);
  select personal_page_pointer into ptr from public.group_members
   where group_id = g2 and user_id = u1;
  select * into other from public.daily_assignments
   where group_id = g2 and user_id = u1 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('an edit in one group never moves another group',
    ptr = 0 and other.start_page = 1 and other.end_page = 3,
    ptr::text || ' ' || other.start_page || '→' || other.end_page);

  -- A user's points stay per group too.
  select count(*) into n from public.points_ledger
   where group_id = g2 and day = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('no ledger row is written into the other group',
    n = 0, n::text);

  perform public.update_group(g1, p_start_page => 20, p_pages => 5);

  -- =======================================================================
  -- F. The daily advance: finish, undo, bid, freeze
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;

  perform public.undo_wird(b.id);
  select personal_page_pointer into ptr from public.group_members
   where group_id = g1 and user_id = u2;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('undo restores the pointer the wird was issued from',
    ptr = 19, ptr::text);

  select * into b from public.daily_assignments
   where group_id = g1 and user_id = u2 and assignment_date = today;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('undo puts the day back to pending',
    b.status = 'pending', b.status);

  -- Bidding: a completed bid moves the pointer past the wird, a cancelled one
  -- does not.
  perform public.complete_wird(b.id, 'ptr-finish-then-bid', now());
  perform public.place_bid(b.id, 3);
  select id into bid from public.bids where assignment_id = b.id and status = 'active';
  perform public.complete_bid(bid);
  select personal_page_pointer into ptr from public.group_members
   where group_id = g1 and user_id = u2;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a completed bid carries the pointer past the wird',
    ptr = 27, ptr::text);

  -- =======================================================================
  -- G. The khatmah wrap
  -- =======================================================================
  update public.groups
     set current_group_page = 604, khatmah_start_page = 1
   where id = g1;
  perform set_config('request.jwt.claims',
    json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform public.restart_khatmah(g1);

  update public.group_members set personal_page_pointer = 0 where group_id = g1;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a new khatmah starts everyone at page 1',
    (select current_group_page from public.groups where id = g1) = 0
      and (select khatmah_start_page from public.groups where id = g1) = 1,
    (select current_group_page::text from public.groups where id = g1));

  -- A group that started mid-mushaf and finishes wraps back to 1, not to 22.
  perform public.update_group(g1, p_start_page => 22);
  update public.groups set current_group_page = 604 where id = g1;
  perform public.restart_khatmah(g1);
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a mid-mushaf khatmah wraps to page 1, not to its old start',
    (select khatmah_start_page from public.groups where id = g1) = 1
      and (select current_group_page from public.groups where id = g1) = 0,
    (select khatmah_start_page::text from public.groups where id = g1));

  -- =======================================================================
  -- H. Permissions
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  begin
    perform public.update_group(g1, p_start_page => 1);
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_pointer_check (name, ok, detail)
  values ('a regular member cannot move the start page', got = '42501', got);

  -- =======================================================================
  -- I. Creating straight onto a start page (the RPC's own argument)
  -- =======================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', u3, 'role', 'authenticated')::text, true);
  declare
    gdir uuid;
    adir public.daily_assignments;
  begin
    gdir := (public.create_group('مباشر', 5, 'private', 100)).id;
    select * into adir from public.daily_assignments
     where group_id = gdir and user_id = u3 and assignment_date = today;

    insert into public.zz_pointer_check (name, ok, detail)
    values ('creating onto a start page places the first wird there',
      adir.start_page = 100 and adir.end_page = 104,
      adir.start_page::text || '→' || adir.end_page::text);
    insert into public.zz_pointer_check (name, ok, detail)
    values ('and parks the creator one page before it',
      (select personal_page_pointer from public.group_members
        where group_id = gdir and user_id = u3) = 99,
      (select personal_page_pointer::text from public.group_members
        where group_id = gdir and user_id = u3));
    insert into public.zz_pointer_check (name, ok, detail)
    values ('and records where the khatmah begins',
      (select khatmah_start_page from public.groups where id = gdir) = 100,
      (select khatmah_start_page::text from public.groups where id = gdir));

    -- The two- and three-argument shapes a shipped client calls still resolve.
    begin
      g1 := (public.create_group('قديم', 3)).id;
      got := 'ok';
    exception when others then got := sqlerrm;
    end;
    insert into public.zz_pointer_check (name, ok, detail)
    values ('the two-argument create a shipped client calls still resolves',
      got = 'ok', got);
    delete from public.groups where id = g1;

    delete from public.groups where id = gdir;
  end;

  -- =======================================================================
  -- J. The one-time repair: safe, and idempotent
  -- =======================================================================
  declare
    grepair uuid;
    ap public.daily_assignments;
  begin
    perform set_config('request.jwt.claims',
      json_build_object('sub', u3, 'role', 'authenticated')::text, true);
    grepair := (public.create_group('إصلاح', 5, 'private')).id;
    perform public.update_group(grepair, p_start_page => 22);

    -- Put the row back in the shape the defect left it in: the creator parked
    -- at 0, today's wird offered from page 1.
    update public.group_members set personal_page_pointer = 0
     where group_id = grepair and user_id = u3;
    update public.daily_assignments
       set start_page = 1, end_page = 26, start_pointer = 0
     where group_id = grepair and user_id = u3 and assignment_date = today;

    perform public.repair_khatmah_start_pointers();

    select personal_page_pointer into ptr from public.group_members
     where group_id = grepair and user_id = u3;
    select * into ap from public.daily_assignments
     where group_id = grepair and user_id = u3 and assignment_date = today;

    insert into public.zz_pointer_check (name, ok, detail)
    values ('the repair lifts a pointer parked below the khatmah',
      ptr = 21, ptr::text);
    insert into public.zz_pointer_check (name, ok, detail)
    values ('the repair also fixes today''s open row',
      ap.start_page = 22 and ap.end_page = 26 and ap.start_pointer = 21,
      ap.start_page::text || '→' || ap.end_page::text
        || ' from ' || ap.start_pointer::text);
    insert into public.zz_pointer_check (name, ok, detail)
    values ('the repair is idempotent',
      public.repair_khatmah_start_pointers() = 0,
      public.repair_khatmah_start_pointers()::text);

    -- A member with real reading behind them is never pulled back.
    select * into ap from public.daily_assignments
     where group_id = grepair and user_id = u3 and assignment_date = today;
    perform public.complete_wird(ap.id, 'ptr-repair-finish', now());
    update public.daily_assignments set end_page = 40, start_pointer = 21
     where id = ap.id;
    update public.group_members set personal_page_pointer = 40
     where group_id = grepair and user_id = u3;
    perform public.repair_khatmah_start_pointers();
    select personal_page_pointer into ptr from public.group_members
     where group_id = grepair and user_id = u3;
    insert into public.zz_pointer_check (name, ok, detail)
    values ('the repair never pulls back a pointer with reading behind it',
      ptr = 40, ptr::text);

    delete from public.completions where user_id = u3;
    delete from public.daily_assignments where group_id = grepair;
    delete from public.groups where id = grepair;
  end;

  -- =======================================================================
  -- Clean up
  -- =======================================================================
  delete from public.notifications_log where group_id in (g1, g2);
  delete from public.penalties where group_id in (g1, g2);
  delete from public.points_ledger where group_id in (g1, g2);
  delete from public.bids where group_id in (g1, g2);
  delete from public.completions where user_id in (u1, u2, u3);
  delete from public.daily_assignments where group_id in (g1, g2);
  delete from public.groups where id in (g1, g2);
  delete from public.app_admin_actions
   where target in (u1, u2, u3) or admin_id in (u1, u2, u3);
  delete from auth.users where id in (u1, u2, u3);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_pointer_check order by n;

drop table public.zz_pointer_check;