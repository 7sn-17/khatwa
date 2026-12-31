-- 2026-12-31 — Correct Wajed Shaker's accidental mazayada record.
--
-- His 2026-12-31 row carried five completed pledges totalling 25 pages, of
-- which only the first three-page pledge is kept. The live reading pages
-- 108-116 are untouched (real 25s-dwell pages); the corrected bid covers
-- 117-119; pages 120-141 are removed from page_reads/page_credits. The
-- reading pointer is set to 120 explicitly (owner request) so the next
-- wird starts on page 121, while points/streak are recomputed from the
-- remaining truth. The migration is guarded on the broken 25-page state so
-- it is a no-op after the correction (and on local/test databases without
-- that member).

do $repair$
declare
  u uuid;
  g uuid;
  a uuid;
  cyc uuid;
  keep_bid uuid;
  d constant date := date '2026-12-31';
begin
  select p.id into u
  from public.profiles p
  where p.display_name = 'Wajed Shaker'
  limit 1;
  if u is null then
    return;
  end if;

  select gm.group_id into g
  from public.group_members gm
  where gm.user_id = u and not gm.is_banned
  order by gm.joined_at desc
  limit 1;
  if g is null then
    return;
  end if;

  select da.id into a
  from public.daily_assignments da
  where da.user_id = u and da.group_id = g and da.assignment_date = d;
  if a is null then
    return;
  end if;

  -- Only the known broken state: five completed pledges summing to 25 pages.
  if (
    select coalesce(sum(b.extra_pages), 0)
    from public.bids b
    where b.assignment_id = a and b.user_id = u
      and b.day = d and b.status = 'completed'
  ) <> 25 then
    return;
  end if;

  select b.id into keep_bid
  from public.bids b
  where b.assignment_id = a and b.user_id = u
    and b.day = d and b.status = 'completed'
  order by b.seq asc
  limit 1;

  update public.bids
    set extra_pages = 3,
        bid_start_page = 117,
        bid_end_page = 119,
        status = 'completed',
        completed_at = coalesce(completed_at, now()),
        updated_at = now()
  where id = keep_bid;

  update public.bids
    set status = 'cancelled',
        completed_at = null,
        updated_at = now()
  where assignment_id = a and user_id = u and day = d
    and status = 'completed' and id <> keep_bid;

  select up.cycle_id into cyc
  from public.user_progress up where up.user_id = u;

  delete from public.page_credits pc
  where pc.user_id = u and pc.cycle_id = cyc
    and pc.day = d and pc.page between 120 and 141;

  delete from public.page_reads pr
  where pr.user_id = u and pr.day = d
    and pr.cycle_id = cyc and pr.page between 120 and 141;

  update public.group_members
    set personal_page_pointer = 120
  where group_id = g and user_id = u;

  insert into public.user_progress (user_id, page_pointer, updated_at)
  values (u, 120, now())
  on conflict (user_id) do update
    set page_pointer = 120, updated_at = now();

  perform public.recompute_day_points(g, d);
end;
$repair$;
