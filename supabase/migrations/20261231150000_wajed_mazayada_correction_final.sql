-- 2026-12-31 — final targeted correction of Wajed Shaker's mazayada record.
-- Supersedes the guarded first repair after further stale-client writes:
-- keep only the first 3-page pledge (117-119), cancel every other bid that
-- day, remove erroneous page_reads/page_credits above page 119, set the
-- reading pointer to 120 (next wird starts 121) and recompute points.
do $repair$
declare
  u uuid;
  g uuid;
  a uuid;
  cyc uuid;
  keep_bid uuid;
  d constant date := date '2026-12-31';
  completed_sum integer;
  max_read integer;
  ptr integer;
begin
  select p.id into u from public.profiles p
  where p.display_name = 'Wajed Shaker' limit 1;
  if u is null then return; end if;

  select gm.group_id into g from public.group_members gm
  where gm.user_id = u and not gm.is_banned
  order by gm.joined_at desc limit 1;
  if g is null then return; end if;

  select da.id into a from public.daily_assignments da
  where da.user_id = u and da.group_id = g and da.assignment_date = d;
  if a is null then return; end if;

  select coalesce(sum(b.extra_pages), 0) into completed_sum
  from public.bids b
  where b.assignment_id = a and b.user_id = u and b.day = d
    and b.status = 'completed';

  select coalesce(max(pr.page), 0) into max_read
  from public.page_reads pr
  where pr.user_id = u and pr.day = d;

  select coalesce(gm.personal_page_pointer, 0) into ptr
  from public.group_members gm
  where gm.group_id = g and gm.user_id = u;

  -- Already in the corrected state.
  if completed_sum = 3 and max_read <= 119 and ptr = 120 then
    return;
  end if;

  select b.id into keep_bid from public.bids b
  where b.assignment_id = a and b.user_id = u and b.day = d
    and b.status = 'completed'
  order by b.seq asc limit 1;
  if keep_bid is null then return; end if;

  update public.bids
    set extra_pages = 3, bid_start_page = 117, bid_end_page = 119,
        status = 'completed', completed_at = coalesce(completed_at, now()),
        updated_at = now()
  where id = keep_bid;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
  where assignment_id = a and user_id = u and day = d and id <> keep_bid
    and status in ('active', 'completed');

  select up.cycle_id into cyc from public.user_progress up where up.user_id = u;

  delete from public.page_credits pc
  where pc.user_id = u and pc.cycle_id = cyc
    and pc.day = d and pc.page between 120 and 604;

  delete from public.page_reads pr
  where pr.user_id = u and pr.day = d
    and pr.cycle_id = cyc and pr.page between 120 and 604;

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
