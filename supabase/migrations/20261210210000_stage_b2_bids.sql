-- Stage B.2 — today's bids, the one read the sheet needs.
--
-- **What was already right, and deliberately left alone.**
--
-- Bidding is a two-step by design, and the schema says so:
--
--   * `complete_bid` is a separate RPC that refuses until the wird is finished
--     (`finish_wird_first`) and then advances the bidder's own
--     `personal_page_pointer` past the bid pages and recomputes the day;
--   * the design gives the done box its own «أنهيت المزايدة» button with its own
--     gold overlay, because the bid pages are pages the member still has to read;
--   * `bids.completed_at` is therefore a **later** moment than the assignment's,
--     which is exactly what `recompute_day_points` anticipates when it takes
--     `greatest(a.completed_at, coalesce(b.completed_at, a.completed_at))` as
--     `finished_at` — the speed rank is decided by when the *whole* reading was
--     finished, bid pages included;
--   * undoing the wird already releases the bid: the pre-existing
--     `on_completion_deleted` trigger returns it to `active`, pulls the pointer
--     back to `start_page - 1` and recomputes streaks and day points.
--
-- So `complete_wird` is **not** touched: making it complete the bid would have
-- claimed pages the member had not read yet, and made that `greatest` pointless.
-- (An earlier draft of this migration did exactly that; the live checks and the
-- `greatest` above are what caught it.)
--
-- **What was missing is the read.** `group_leaderboard` answers `bid_pages` for
-- *completed* bids over a period, so it cannot express «مزايد ولم يُنهِ» — the
-- state the bidders row and the dashed badge are for — and it carries no bid id,
-- so a member could not change or cancel their own. `group_bids(group)` returns
-- today's bids in both states, members only.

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
