-- Stage B.2 — bidding, the write flow the client cannot be trusted with.
--
-- `place_bid` / `complete_bid` / `cancel_bid` already existed, the tables are
-- private (RLS on, no grant to `anon`/`authenticated`) and `recompute_day_points`
-- counts a bid only when `status = 'completed'`. One thing was missing for that
-- rule to actually hold, and one small read the sheet needs:
--
-- 1. **Nothing completed the bid.** `complete_wird` never touched `bids`, and
--    neither does the `on_completion_inserted` trigger — so "a bid counts only if
--    you finish" rested on a *second* client call (`complete_bid`) landing after
--    the first. That is worse than a lost bid: a bid carries `completed_at`, and
--    `recompute_day_points` folds it into `finished_at`, which decides the speed
--    points (1st 40 / 2nd 30 / 3rd 20). A second round trip therefore made the
--    speed rank depend on the network. Finishing the wird now completes the
--    member's own active bid in the *same* transaction.
--
-- 2. **The undo path already handles bids — checked, not assumed.**
--    `undo_wird` deletes the completion, and the `on_completion_deleted` trigger
--    (which predates this work) already returns a completed bid to `active`
--    with `completed_at = null`, pulls the member's `personal_page_pointer` back
--    to `start_page - 1`, and recomputes both streaks and day points. Adding a
--    second release inside `undo_wird` would duplicate that logic and could only
--    fight it, so `undo_wird` is deliberately left alone.
--
-- 3. **`group_bids(group)`** — today's bids for the group, members only. The
--    leaderboard answers with `bid_pages` for *completed* bids over a period, so
--    it cannot show the «مزايد ولم يُنهِ» state, and it carries no bid id for a
--    member to change or cancel their own. One tiny read (today only, one row per
--    bidder) answers the bidders row, every badge, and the member's own bid.

-- ---------------------------------------------------------------------------
-- 1. `complete_wird` completes the bidder's own active bid, atomically.
-- ---------------------------------------------------------------------------
create or replace function public.complete_wird(
  p_assignment uuid,
  p_idempotency_key text,
  p_client_time timestamptz default null
)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $function$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
  effective timestamptz;
  inserted integer;
  bid_id uuid;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_idempotency_key is null
     or char_length(p_idempotency_key) not between 8 and 128 then
    raise exception 'invalid_key' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;

  -- Replay (double press, or an offline finish that already synced): success.
  if a.status = 'completed' then
    return a;
  end if;

  effective := coalesce(least(p_client_time, now()), now());
  if (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server,
    completed_at_client
  )
  values (a.id, me, p_idempotency_key, now(), p_client_time)
  on conflict (assignment_id) do nothing;
  get diagnostics inserted = row_count;

  select * into a from public.daily_assignments where id = a.id;

  -- A bid counts only if the wird is finished, so finishing it *is* completing
  -- the bid — here, in one transaction, so `completed_at` (and therefore the
  -- speed rank) can never depend on a second call arriving.
  select b.id into bid_id
  from public.bids b
  where b.assignment_id = a.id and b.user_id = me and b.status = 'active';
  if bid_id is not null then
    perform public.complete_bid(bid_id);
    select * into a from public.daily_assignments where id = a.id;
  end if;

  -- If the day had already been finalized, recompute it (and the next day, whose
  -- outcome depends on it) so streaks match the real finish time.
  if exists (
    select 1 from public.group_day_results r
    where r.group_id = a.group_id and r.day = a.assignment_date
  ) then
    perform public.finalize_group_day(a.group_id, a.assignment_date, false);
    if exists (
      select 1 from public.group_day_results r
      where r.group_id = a.group_id and r.day = a.assignment_date + 1
    ) then
      perform public.finalize_group_day(a.group_id, a.assignment_date + 1, false);
    end if;
    perform public.recompute_streaks(a.group_id);
  end if;

  -- One asynchronous flush per real completion. Pruning first drops this
  -- member's now-pointless reminders (PRD §12.5); a replay never pokes.
  if inserted > 0 then
    perform public.prune_notifications();
    perform public.poke_notifier();
  end if;

  return a;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 2. Today's bids for a group: one tiny read (members only).
-- ---------------------------------------------------------------------------
-- Returned columns are deliberately prefixed where they would otherwise collide
-- with the table's own names (`id`, `status`, `completed_at`).
create or replace function public.group_bids(p_group uuid)
returns table (
  bid_id uuid,
  bidder_id uuid,
  display_name text,
  avatar_url text,
  extra_pages integer,
  bid_status text,
  finished_at timestamptz,
  bid_start_page integer,
  bid_end_page integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid()
      and not gm.is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  select
    b.id,
    b.user_id,
    p.display_name,
    p.avatar_url,
    b.extra_pages,
    b.status,
    b.completed_at,
    b.bid_start_page,
    b.bid_end_page,
    b.user_id = auth.uid()
  from public.bids b
  join public.profiles p on p.id = b.user_id
  where b.group_id = p_group
    and b.day = (now() at time zone 'Asia/Damascus')::date
    and b.status in ('active', 'completed')
  order by (b.status = 'completed') desc, b.extra_pages desc, b.id;
end;
$function$;

revoke all on function public.group_bids(uuid) from public, anon;
grant execute on function public.group_bids(uuid) to authenticated;

-- The read filters on (group_id, day); the write path looks up by assignment.
create index if not exists bids_group_day_idx
  on public.bids (group_id, day);
