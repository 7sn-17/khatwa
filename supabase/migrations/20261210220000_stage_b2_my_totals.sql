-- Stage B.2 — the caller's own lifetime totals, in one tiny read.
--
-- The Profile screen has been showing the prototype's numbers to every member:
-- «486 صفحة» read and «2460 نقطة». Both are facts the ledger already holds, but
-- there was no way to read them: `my_points_balance()` returns the points only,
-- and nothing exposed the pages at all.
--
-- One row per caller, `security definer`, filtered on `auth.uid()`. The ledger is
-- private (RLS on, no grant to `authenticated`), so this is the only way a member
-- can read their own totals.
--
-- `points` includes the negative `freeze_purchase` rows, so it is the real
-- balance a freeze is bought from — the same number `my_freeze()` reports.
-- `pages_read` sums what the daily rows recorded: a page read counts even when it
-- was owed and earned no points (PRD §6.1), so «صفحات قرأتها» never flatters or
-- hides the backlog.
create or replace function public.my_totals()
returns table (points integer, pages_read integer)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    coalesce(sum(l.total_points), 0)::int,
    coalesce(sum(l.pages_read), 0)::int
  from public.points_ledger l
  where l.user_id = auth.uid();
$fn$;

revoke all on function public.my_totals() from public, anon;
grant execute on function public.my_totals() to authenticated;