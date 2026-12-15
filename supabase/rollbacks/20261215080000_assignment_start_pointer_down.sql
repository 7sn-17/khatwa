-- ROLLBACK for `20261215080000_assignment_start_pointer.sql`.
--
-- **Never applied automatically.** It lives outside `supabase/migrations/` so no
-- replay, no CI job and no `supabase db push` can ever pick it up: it exists to
-- be run **by hand**, only if the forward migration's suite
-- (`supabase/tests/batch_9_reading_and_undo.sql`) reports a failure.
--
-- It restores the database to exactly what it was before the forward migration:
-- the column gone, the trigger gone, and `on_completion_deleted` back to the
-- body it had in `20261213000000_mazayada_sessions.sql` — the `start_page - 1`
-- formula with the `>= a.end_page` guard, and no `floor_pointer` variable.

-- 1. The trigger and its function --------------------------------------------

drop trigger if exists daily_assignments_set_start_pointer
  on public.daily_assignments;

drop function if exists public.set_assignment_start_pointer();

-- 2. `on_completion_deleted`, back to the previous body ----------------------

create or replace function public.on_completion_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
begin
  select * into a from public.daily_assignments where id = old.assignment_id;
  if a.id is null then
    return old;
  end if;

  update public.daily_assignments
    set status = 'pending', completed_at = null
    where id = a.id and status = 'completed';

  update public.bids
    set status = 'active', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is null;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is not null;

  update public.group_members
    set personal_page_pointer = a.start_page - 1
    where group_id = a.group_id and user_id = a.user_id
      and personal_page_pointer >= a.end_page;

  perform public.recompute_streaks(a.group_id);
  perform public.recompute_day_points(a.group_id, a.assignment_date);

  return old;
end;
$fn$;

revoke all on function public.on_completion_deleted()
  from public, anon, authenticated;

-- 3. The column ---------------------------------------------------------------

alter table public.daily_assignments drop column if exists start_pointer;
