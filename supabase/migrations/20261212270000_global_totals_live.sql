-- The all-time ranking can no longer sit a day behind the points.
--
-- `get_global_leaderboard('total_points')` reads `global_totals`, which was
-- reconciled only by the `khatwa_global_totals` cron at 00:25 Damascus (and
-- once when the migration ran). The moment a member earned points during the
-- day, the total-points tab therefore showed **nobody**: the table still held
-- the 0 it had when it was written. Groups and the period board looked right
-- because they read the ledger's own precomputed rows.
--
-- So the per-member all-time row is now maintained where the numbers change —
-- an `after` trigger on `global_points_days` (the member's day across every
-- group) and on `khatmah_members` (the all-time khatmah count) — and the
-- nightly reconciliation stays as the backstop for everything else.

create or replace function public.refresh_global_total_for(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if p_user is null then
    return;
  end if;
  insert into public.global_totals (user_id, points, pages, khatmahs, updated_at)
  select p_user,
         coalesce((
           select sum(d.points) from public.global_points_days d
           where d.user_id = p_user
         ), 0)::bigint,
         coalesce((
           select sum(d.pages) from public.global_points_days d
           where d.user_id = p_user
         ), 0)::bigint,
         coalesce((
           select count(*) from public.khatmah_members k
           where k.user_id = p_user
         ), 0)::int,
         now()
  on conflict (user_id) do update
    set points = excluded.points,
        pages = excluded.pages,
        khatmahs = excluded.khatmahs,
        updated_at = excluded.updated_at;
end;
$fn$;

revoke all on function public.refresh_global_total_for(uuid)
  from public, anon, authenticated;

create or replace function public.sync_global_total_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  target uuid;
begin
  target := case when tg_op = 'DELETE' then old.user_id else new.user_id end;
  perform public.refresh_global_total_for(target);
  return null;
end;
$fn$;

revoke all on function public.sync_global_total_row()
  from public, anon, authenticated;

drop trigger if exists global_points_days_sync on public.global_points_days;
create trigger global_points_days_sync
  after insert or update or delete on public.global_points_days
  for each row execute function public.sync_global_total_row();

drop trigger if exists khatmah_members_global_sync on public.khatmah_members;
create trigger khatmah_members_global_sync
  after insert or delete on public.khatmah_members
  for each row execute function public.sync_global_total_row();

-- Repair what the stale table was hiding, now.
select public.refresh_global_totals();

comment on function public.refresh_global_total_for(uuid) is
  $c$
Re-sums one member's all-time figures (points and pages from their own
`global_points_days`, khatmahs from `khatmah_members`) into `global_totals`.
Called by the row triggers on those two tables, so the total-points and
all-time-khatmahs boards are never behind the ledger; `refresh_global_totals()`
still reconciles every member nightly.
  $c$;