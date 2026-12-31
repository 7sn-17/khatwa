-- 2026-12-31 — final owner-requested correction for Wajed Shaker:
-- reading position and pages total both 120, with page 120 counted today.
-- Restores page 120 as a live extra page (through 120), keeps the single
-- +3 bid (117-119), sets the saved reading position to 120 and nudges the
-- durable pages total to 120 without touching other days' history.
do $repair$
declare
  u uuid;
  g uuid;
  a uuid;
  cyc uuid;
  d constant date := date '2026-12-31';
  owner_id uuid;
  pages_now bigint;
  delta_pages bigint;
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

  select up.cycle_id into cyc from public.user_progress up
  where up.user_id = u;
  if cyc is null then return; end if;

  select p.id into owner_id from public.profiles p
  where p.is_app_admin order by p.created_at limit 1;

  -- Keep nothing above page 120 in today's cycle.
  delete from public.page_credits pc
  where pc.user_id = u and pc.cycle_id = cyc
    and pc.day = d and pc.page > 120;
  delete from public.page_reads pr
  where pr.user_id = u and pr.day = d
    and pr.cycle_id = cyc and pr.page > 120;

  -- Page 120 counts today as a live extra page.
  insert into public.page_credits (
    user_id, cycle_id, page, day, group_id, credited_at
  )
  values (u, cyc, 120, d, g, now())
  on conflict (user_id, cycle_id, page) do nothing;

  insert into public.page_reads (
    user_id, day, page, group_id, first_shown_at, counted_at, is_live,
    cycle_id
  )
  values (u, d, 120, g, now(), now(), true, cyc)
  on conflict (user_id, day, page, cycle_id) do update
    set is_live = true
    where public.page_reads.is_live = false;

  update public.group_members
    set personal_page_pointer = 120
  where group_id = g and user_id = u;

  update public.user_progress
    set page_pointer = 120, updated_at = now()
  where user_id = u;

  update public.daily_assignments
    set current_page = 120
  where id = a;

  insert into public.reading_positions (
    user_id, page, updated_at, synced_at
  )
  values (u, 120, now(), now())
  on conflict (user_id) do update
    set page = 120,
        updated_at = now(),
        synced_at = now()
    where public.reading_positions.page <> 120;

  perform public.recompute_day_points(g, d);

  -- Durable pages top-up so profile/ranking show 120, as requested.
  select coalesce(sum(adj.pages), 0)::bigint into pages_now
  from public.adjusted_global_points_days adj
  where adj.user_id = u;

  if pages_now < 120 then
    delta_pages := 120 - pages_now;
    insert into public.member_adjustments (
      user_id, day, points_delta, pages_delta, reason, created_by
    )
    values (
      u, d, 0, delta_pages,
      'تصحيح الصفحات المقروءة إلى 120 مع احتساب الصفحة 120',
      owner_id
    );
    if owner_id is not null then
      insert into public.app_admin_actions (
        admin_id, action, target, details
      )
      values (
        owner_id,
        'user_totals_adjusted',
        u,
        jsonb_build_object(
          'reason',
          'Wajed Shaker final page 120 correction',
          'mode', 'wajed_page_120_final',
          'pages_added', delta_pages,
          'pages_target', 120,
          'reading_page_after', 120,
          'next_page_after', 121
        )
      );
    end if;
  end if;

  perform public.refresh_global_total_for(u);
  perform public.evaluate_user_badges(u);
  perform public.evaluate_leader_badge();
end;
$repair$;
