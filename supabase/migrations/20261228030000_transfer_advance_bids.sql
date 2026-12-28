-- Bidder-exception display: a joiner whose personal page is ahead of the new
-- group's current page sees those already-read pages as bidding (مزايدة) in the
-- group's bidders card — without creating points or touching the page-credit
-- cycle ledger. Kept in its own table so scoring, undo and bids are untouched.

create table if not exists public.transfer_advances (
  user_id uuid not null references public.profiles(id) on delete cascade,
  group_id uuid not null references public.groups(id) on delete cascade,
  day date not null,
  pages integer not null check (pages >= 1),
  start_page integer not null check (start_page between 1 and 604),
  end_page integer not null check (end_page between 1 and 604),
  created_at timestamp with time zone not null default now(),
  primary key (user_id, group_id, day)
);

revoke all on table public.transfer_advances from public, anon, authenticated;

create or replace function public.join_group_core(p_group uuid, p_user uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  member_count int;
  cur_group uuid;
  up public.user_progress;
  block jsonb;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
  joiner_name text;
  start_pg int;
  end_pg int;
  today_assignment uuid;
begin
  if p_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  perform public.ensure_profile(p_user);
  perform pg_advisory_xact_lock(
    hashtextextended('khatwa:user:' || p_user::text, 0)
  );

  select * into grp
  from public.groups g
  where g.id = p_group and g.status = 'active'
  for update;
  if grp.id is null then
    raise exception 'invalid_group' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user and m.is_banned
  ) then
    raise exception 'banned' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user and not m.is_banned
  ) then
    return grp;
  end if;

  select count(*) into member_count
  from public.group_members m
  where m.group_id = grp.id and not m.is_banned;
  if member_count >= grp.max_members then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  block := public.join_block_pages(grp.id, p_user);
  if (block ->> 'blocked')::boolean then
    raise exception 'ahead_of_group:%:%',
      block ->> 'user_page', block ->> 'group_page'
      using errcode = 'P0001';
  end if;

  up := public.ensure_user_progress(p_user);

  select m.group_id into cur_group
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user and not m.is_banned and g.status = 'active'
  limit 1;
  if cur_group is not null and cur_group <> grp.id then
    perform public.leave_group_internal(p_user, cur_group, null, true);
  end if;

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, p_user, 'member', up.page_pointer, up.personal_streak);

  insert into public.streaks (
    user_id, group_id, personal_streak, last_personal_completed_date
  )
  values (p_user, grp.id, up.personal_streak, up.last_completed_day)
  on conflict (user_id, group_id) do update
    set personal_streak = excluded.personal_streak,
        last_personal_completed_date = excluded.last_personal_completed_date;

  start_pg := greatest(up.page_pointer + 1, grp.khatmah_start_page);
  end_pg := least(
    greatest(up.page_pointer, grp.current_group_page) + grp.pages_per_day,
    604
  );
  if grp.current_group_page < 604 and up.page_pointer < 604
     and start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page,
      due_start_page, due_end_page
    )
    values (
      grp.id, p_user, syria_today, start_pg, end_pg,
      grp.current_group_page + 1,
      least(grp.current_group_page + grp.pages_per_day, 604)
    )
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  select a.id into today_assignment
  from public.daily_assignments a
  where a.group_id = grp.id and a.user_id = p_user
    and a.assignment_date = syria_today;

  -- Already-read pages ahead of the new group's current page count as bidding
  -- inside the new group, with no new points (they were credited before).
  if today_assignment is not null
     and up.page_pointer > grp.current_group_page then
    insert into public.transfer_advances (
      user_id, group_id, day, pages, start_page, end_page, created_at
    )
    values (
      p_user, grp.id, syria_today,
      up.page_pointer - grp.current_group_page,
      greatest(grp.current_group_page + 1, grp.khatmah_start_page),
      up.page_pointer,
      now()
    )
    on conflict (user_id, group_id, day) do update
      set pages = excluded.pages,
          start_page = excluded.start_page,
          end_page = excluded.end_page,
          created_at = now();
  end if;

  update public.join_requests
    set status = 'approved', decided_at = now()
    where group_id = grp.id and user_id = p_user and status = 'pending';

  select display_name into joiner_name from public.profiles where id = p_user;
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    m.user_id, grp.id, 'member_joined',
    'member_joined:' || grp.id || ':' || p_user || ':' || m.user_id,
    syria_today,
    jsonb_build_object('name', joiner_name, 'group', grp.name)
  from public.group_members m
  where m.group_id = grp.id and m.user_id <> p_user and not m.is_banned
  on conflict (dedupe_key) do nothing;

  return grp;
end;
$fn$;

revoke all on function public.join_group_core(uuid, uuid)
  from public, anon, authenticated;

drop function if exists public.group_bids(uuid);

create function public.group_bids(p_group uuid)
returns table (
  bid_id uuid,
  bidder_id uuid,
  display_name text,
  avatar_url text,
  extra_pages integer,
  counted_pages integer,
  bid_status text,
  finished_at timestamptz,
  bid_start_page integer,
  bid_end_page integer,
  is_me boolean,
  is_transfer boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid()
      and not gm.is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  with today as (
    select (now() at time zone 'Asia/Damascus')::date as d
  ),
  bid_rows as (
    select
      (array_agg(b.id order by (b.status = 'active') desc, b.created_at desc))[1]
        as bid_id,
      b.user_id as bidder_id,
      p.display_name,
      p.avatar_url,
      sum(b.extra_pages)::integer as extra_pages,
      coalesce(sum(b.extra_pages) filter (where b.status = 'completed'), 0)::integer
        as counted_pages,
      case when bool_or(b.status = 'active') then 'active' else 'completed' end
        as bid_status,
      max(b.completed_at) as finished_at,
      min(b.bid_start_page)::integer as bid_start_page,
      max(b.bid_end_page)::integer as bid_end_page,
      b.user_id = auth.uid() as is_me,
      false as is_transfer
    from public.bids b
    join public.profiles p on p.id = b.user_id
    cross join today
    where b.group_id = p_group
      and b.day = today.d
      and b.status in ('active', 'completed')
      and not exists (
        select 1 from public.transfer_advances t
        where t.group_id = p_group and t.user_id = b.user_id
          and t.day = today.d
      )
    group by b.user_id, p.display_name, p.avatar_url
  ),
  transfer_rows as (
    select
      t.user_id as bid_id,
      t.user_id as bidder_id,
      p.display_name,
      p.avatar_url,
      t.pages as extra_pages,
      t.pages as counted_pages,
      'completed'::text as bid_status,
      t.created_at as finished_at,
      t.start_page as bid_start_page,
      t.end_page as bid_end_page,
      t.user_id = auth.uid() as is_me,
      true as is_transfer
    from public.transfer_advances t
    join public.profiles p on p.id = t.user_id
    cross join today
    where t.group_id = p_group
      and t.day = today.d
      and not exists (
        select 1 from public.bids b
        where b.group_id = p_group and b.user_id = t.user_id
          and b.day = today.d and b.status in ('active', 'completed')
      )
  ),
  all_rows as (
    select * from bid_rows
    union all
    select * from transfer_rows
  )
  select
    a.bid_id, a.bidder_id, a.display_name, a.avatar_url, a.extra_pages,
    a.counted_pages, a.bid_status, a.finished_at, a.bid_start_page,
    a.bid_end_page, a.is_me, a.is_transfer
  from all_rows a
  order by (a.bid_status = 'completed') desc, a.extra_pages desc, a.bidder_id;
end;
$fn$;

comment on function public.group_bids(uuid) is
  'Today''s mazayada, one row per bidder: every session summed, `counted_pages` for the part that scored, `bid_status` = active while any session is still open; transfer-advance rows show a joiner''s already-read pages ahead of the new group as completed bidding with is_transfer = true. Members only.';

revoke all on function public.group_bids(uuid) from public, anon;
grant execute on function public.group_bids(uuid) to authenticated;
