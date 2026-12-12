-- Deleting a member must not fail on the all-time totals.
--
-- `sync_global_total_row` (the after-trigger that keeps `global_totals` live)
-- recomputes a member's totals whenever their `global_points_days` rows change.
-- When an **account** is deleted, the cascade removes those rows *while the
-- profile is going*, so the trigger re-inserted a `global_totals` row for a
-- member who no longer exists — `global_totals_user_id_fkey` refused it and the
-- whole deletion failed.
--
-- The recompute now does nothing when the member is gone: there is nothing to
-- total, and the cascade is already removing their row. (Caught by the phase-4
-- suite's own cleanup, which deletes four throwaway users.)

create or replace function public.refresh_global_total_for(p_user uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_user is null then
    return;
  end if;
  -- The member may be on the way out (account deletion): the FK would refuse a
  -- row for a profile that no longer exists, and the cascade is deleting it
  -- anyway.
  if not exists (select 1 from public.profiles p where p.id = p_user) then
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
$function$;