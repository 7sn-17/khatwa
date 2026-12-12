-- Batch 6 — the wird settings the admin edits are the ones the group reads.
--
-- Two holes, both reported from the device:
--
--   1. **"Start page" wrote nothing.** `update_group` had no parameter for it,
--      so the stepper moved, the screen saved "successfully", and the group's
--      pointer never changed — a control that is visual only.
--   2. **`pages_per_day` was stored, but today's assignment was not.** The
--      group row changed and Today kept showing the range the 06:00 pass had
--      already written, until the next day.
--
-- The fix keeps ONE writer for the group row and makes it finish its job:
--
--   * `update_group` gains `p_start_page` (1..604) — the page today's wird
--     starts from. It is stored as the group's pointer (`p_start_page - 1`),
--     which is what the 06:00 pass and the winner settlement already use;
--   * after a change to the pages or the start page it recomputes **today's
--     pending** rows in the same call (`refresh_today_assignments`), so Today
--     shows the new range at once. A completed, missed or frozen row is
--     history and is never rewritten;
--   * `group_wird_effect` answers the one question the screen must not guess:
--     did today still have a pending row (so the change is live today) or was
--     the day already settled (so it applies from tomorrow)?
--   * `finalize_group_day` now advances the pointer to the day's own
--     `due_end_page` instead of "pointer + pages_per_day". The two agree while
--     the settings were unchanged all day; they differ exactly when an admin
--     raises the pages after the day settled — and there the old arithmetic
--     skipped every page in between.
--
-- Nothing here writes history: pending rows only, and the trail of a finished
-- day is untouched.

-- ===========================================================================
-- 1. The day's advance lands on the day's own due end
-- ===========================================================================
create or replace function public.finalize_group_day(
  p_group uuid,
  p_day date,
  p_advance_pointer boolean default true
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  existed boolean;
  created_day date;
  participants integer;
  missers uuid[];
  missed_count integer;
  frozen_count integer;
  succeeded boolean := false;
  froze boolean := false;
  broken boolean := false;
  prev_same boolean := false;
  winner uuid;
  winner_name text;
  winner_points integer;
  winner_pages integer;
  winner_at timestamptz;
begin
  select (g.created_at at time zone 'Asia/Damascus')::date into created_day
  from public.groups g where g.id = p_group;
  if created_day is null or created_day > p_day then
    return;  -- the group did not exist yet that day
  end if;

  select exists (
    select 1 from public.group_day_results r
    where r.group_id = p_group and r.day = p_day
  ) into existed;

  -- No grace period: a pending assignment from a finished day is a miss
  -- (PRD §7.3, §16.4).
  update public.daily_assignments a
    set status = 'missed'
    where a.group_id = p_group
      and a.assignment_date = p_day
      and a.status = 'pending'
      and exists (
        select 1 from public.group_members m
        where m.group_id = a.group_id and m.user_id = a.user_id
          and not m.is_banned
      );

  -- An unfinished bid simply goes away, with no punishment (§10.3).
  update public.bids
    set status = 'failed', updated_at = now()
    where group_id = p_group and day = p_day and status = 'active';

  -- Participants: members who were expected to read that day (people who left
  -- no longer count — PRD §6.6).
  select
    count(*),
    coalesce(
      array_agg(a.user_id) filter (where a.status = 'missed'),
      '{}'::uuid[]
    ),
    count(*) filter (where a.status = 'frozen')
  into participants, missers, frozen_count
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.group_id = p_group
    and a.assignment_date = p_day
    and not m.is_banned;

  missed_count := coalesce(array_length(missers, 1), 0);

  if participants > 0 then
    if missed_count = 0 then
      if frozen_count > 0 then
        -- Someone was protected by a freeze: the group streak neither grows
        -- nor breaks that day (§9.1, §8.2).
        froze := true;
      else
        succeeded := true;
      end if;
    elsif missed_count = 1 then
      if participants <= 1 then
        -- A lone member: the group streak is their personal streak (§16.10).
        broken := true;
      else
        -- Break only if the same person also missed the previous day (§8.2).
        select exists (
          select 1 from public.daily_assignments a2
          join public.group_members m2
            on m2.group_id = a2.group_id and m2.user_id = a2.user_id
          where a2.group_id = p_group
            and a2.assignment_date = p_day - 1
            and a2.user_id = missers[1]
            and a2.status = 'missed'
            and not m2.is_banned
        ) into prev_same;
        broken := prev_same;
        froze := not prev_same;
      end if;
    else
      broken := true;  -- two or more missed the same day (§8.2)
    end if;
  end if;

  insert into public.group_day_results (
    group_id, day, member_count, missed_count, succeeded, froze, broken,
    finalized_at
  )
  values (
    p_group, p_day, participants, missed_count, succeeded, froze, broken,
    now()
  )
  on conflict (group_id, day) do update
    set member_count = excluded.member_count,
        missed_count = excluded.missed_count,
        succeeded = excluded.succeeded,
        froze = excluded.froze,
        broken = excluded.broken,
        finalized_at = now();

  -- The group pointer is independent of what members read (§10.2, §15.1) and
  -- advances exactly once per finalized day.
  -- ...and only for a day that was actually distributed (PRD §16.16).
  if not existed and p_advance_pointer and participants > 0 then
    -- Land on the day's OWN due end, not "pointer + today's pages per day".
    -- They are the same while the settings were unchanged all day, and they
    -- differ exactly when they must: an admin who raised pages after the day
    -- was settled would otherwise skip the pages between the old portion's end
    -- and the new count (2026-12-12).
    update public.groups g
      set current_group_page = least(
        greatest(
          g.current_group_page,
          coalesce(
            (
              select max(a.due_end_page)
              from public.daily_assignments a
              where a.group_id = g.id and a.assignment_date = p_day
            ),
            g.current_group_page
          )
        ),
        604
      )
      where g.id = p_group and g.status = 'active';
  end if;

  -- Settle the day's points before announcing a winner.
  perform public.recompute_day_points(p_group, p_day);

  -- Re-finalizing (a late offline finish) may change the winner or the freeze
  -- outcome, so unsent announcements are rebuilt from the settled facts.
  delete from public.notifications_log
  where group_id = p_group
    and day = p_day
    and type in ('winner', 'group_frozen')
    and status = 'pending';

  select l.user_id, pr.display_name, l.total_points, l.pages_read, l.finished_at
  into winner, winner_name, winner_points, winner_pages, winner_at
  from public.points_ledger l
  join public.profiles pr on pr.id = l.user_id
  where l.group_id = p_group and l.day = p_day and l.source = 'daily'
  order by l.total_points desc, l.finished_at asc, l.user_id
  limit 1;

  if winner is not null then
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'winner',
      'winner:' || p_group || ':' || p_day || ':' || m.user_id,
      p_day,
      jsonb_build_object(
        'name', winner_name,
        'points', winner_points,
        'pages', winner_pages,
        'time', to_char(
          winner_at at time zone 'Asia/Damascus', 'HH24:MI'
        )
      )
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
      and public.notification_allowed(m.user_id, 'winner')
    on conflict (dedupe_key) do nothing;
  end if;

  if froze then
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'group_frozen',
      'group_frozen:' || p_group || ':' || p_day || ':' || m.user_id,
      p_day,
      '{}'::jsonb
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
      and public.notification_allowed(m.user_id, 'group_frozen')
    on conflict (dedupe_key) do nothing;
  end if;

  -- The night the schedule reaches page 604 the khatmah is closed (§7.1).
  perform public.settle_khatmah(p_group, p_day);
end;
$fn$;
-- ===========================================================================
-- 2. Today's assignment follows a settings change (pending rows only)
-- ===========================================================================
create or replace function public.refresh_today_assignments(p_group uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
  touched integer;
begin
  select * into grp
  from public.groups
  where id = p_group and status = 'active';

  -- Nothing to hand out: an unknown/ended group, or a closed khatmah (the
  -- 06:00 pass hands out nothing at 604 either).
  if grp.id is null or grp.current_group_page >= 604 then
    return 0;
  end if;

  -- The same range the 06:00 pass writes, recomputed from the group's new
  -- pointer and page count. Only a pending row: a settled day is history.
  update public.daily_assignments a
    set start_page = m.personal_page_pointer + 1,
        end_page = least(
          greatest(m.personal_page_pointer, grp.current_group_page)
            + grp.pages_per_day,
          604
        ),
        due_start_page = grp.current_group_page + 1,
        due_end_page = least(
          grp.current_group_page + grp.pages_per_day,
          604
        )
    from public.group_members m
   where a.group_id = grp.id
     and a.assignment_date = today
     and a.status = 'pending'
     and m.group_id = a.group_id
     and m.user_id = a.user_id
     and not m.is_banned
     -- A member who finished the mushaf has nothing left to assign.
     and m.personal_page_pointer < 604;

  get diagnostics touched = row_count;
  return touched;
end;
$fn$;

-- Internal: it writes other members' rows for any group, so no client role may
-- call it. `update_group` runs it under its own admin guard.
revoke all on function public.refresh_today_assignments(uuid)
  from public, anon, authenticated;

comment on function public.refresh_today_assignments(uuid) is
  $c$
Recomputes the CURRENT Damascus day's **pending** `daily_assignments` rows for
one group from its new `current_group_page` and `pages_per_day`: the same
range the 06:00 distribution writes (backlog + the day's due portion). Completed,
missed and frozen rows are never touched — they are the day's history. Called by
`update_group`; it is not granted to any client role.
  $c$;

-- ===========================================================================
-- 3. update_group: the start page is a real write
-- ===========================================================================
drop function if exists public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text
);

create function public.update_group(
  p_group uuid,
  p_name text default null,
  p_pages integer default null,
  p_join_policy text default null,
  p_max_members integer default null,
  p_encourage boolean default null,
  p_bidding boolean default null,
  p_freeze boolean default null,
  p_ranking boolean default null,
  p_icon_name text default null,
  p_cover integer default null,
  p_picture_url text default null,
  p_start_page integer default null
)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  updated public.groups;
  clean_name text := nullif(btrim(coalesce(p_name, '')), '');
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  if p_name is not null
     and (clean_name is null or char_length(clean_name) not between 2 and 40) then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages is not null and p_pages not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;
  if p_start_page is not null and p_start_page not between 1 and 604 then
    raise exception 'invalid_start_page' using errcode = '22023';
  end if;
  if p_join_policy is not null
     and p_join_policy not in ('open', 'code', 'approval') then
    raise exception 'invalid_policy' using errcode = '22023';
  end if;
  -- Above 10 is the app admin's call, not the group admin's.
  if p_max_members is not null and p_max_members not between 2 and 10 then
    raise exception 'limit_requires_request' using errcode = 'P0001';
  end if;

  update public.groups g
    set name = coalesce(clean_name, g.name),
        pages_per_day = coalesce(p_pages, g.pages_per_day),
        -- `current_group_page` is the last page already handed out, so a
        -- "start from page N" is stored as N - 1. It is never 0 here because
        -- the parameter is validated above.
        current_group_page = case
          when p_start_page is null then g.current_group_page
          else p_start_page - 1
        end,
        join_policy = coalesce(p_join_policy, g.join_policy),
        type = case
                 when p_join_policy is null then g.type
                 when p_join_policy = 'open' then 'public'
                 else 'private'
               end,
        max_members = coalesce(p_max_members, g.max_members),
        encourage_on = coalesce(p_encourage, g.encourage_on),
        bidding_on = coalesce(p_bidding, g.bidding_on),
        freeze_on = coalesce(p_freeze, g.freeze_on),
        ranking_on = coalesce(p_ranking, g.ranking_on),
        icon_name = coalesce(p_icon_name, g.icon_name),
        cover = coalesce(p_cover, g.cover),
        picture_url = coalesce(p_picture_url, g.picture_url)
    where g.id = p_group and g.status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  -- The wird changed: today's unread range follows in the same transaction, so
  -- Today can never show the range the old settings produced. A change to the
  -- name, the look, the privacy or a switch costs nothing here.
  if p_pages is not null or p_start_page is not null then
    perform public.refresh_today_assignments(updated.id);
  end if;

  return updated;
end;
$fn$;

revoke all on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) from public, anon;

grant execute on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) to authenticated;

comment on function public.update_group(uuid, text, integer, text, integer,
  boolean, boolean, boolean, boolean, text, integer, text, integer) is
  $c$
The group admin's one write for the group row. `p_start_page` is the page the
current wird starts from (stored as `current_group_page = p_start_page - 1`);
passing it, or `p_pages`, also recomputes today's pending assignments
(`refresh_today_assignments`) so the change is live the same minute. A day that
is already settled keeps its history and the change applies from tomorrow.
  $c$;

-- ===========================================================================
-- 4. Did today still accept the change? (the screen must not guess)
-- ===========================================================================
create or replace function public.group_wird_effect(p_group uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  grp public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
  pending integer := 0;
  rows_today integer := 0;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into grp from public.groups where id = p_group;
  if grp.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  select
    count(*) filter (where a.status = 'pending'),
    count(*)
  into pending, rows_today
  from public.daily_assignments a
  where a.group_id = p_group and a.assignment_date = today;

  return jsonb_build_object(
    'pages_per_day', grp.pages_per_day,
    'start_page', least(grp.current_group_page + 1, 604),
    'pending_today', pending,
    -- No row at all means today was never distributed, so the next pass (the
    -- next day) is the first to use the settings.
    'applied_today', pending > 0,
    'today_rows', rows_today
  );
end;
$fn$;

revoke all on function public.group_wird_effect(uuid) from public, anon;
grant execute on function public.group_wird_effect(uuid) to authenticated;

comment on function public.group_wird_effect(uuid) is
  $c$
The admin's answer to "did my wird change land today?": today's page count, the
page the next wird starts from, how many of today's rows are still pending, and
`applied_today` (a pending row exists, so `update_group` recomputed it). Guarded
by `is_group_admin`. Read-only, one aggregate over one group's day.
  $c$;
