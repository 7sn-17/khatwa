-- The freeze price moved to 100 in `20261212290000_points_economy`, but the
-- `freezes` table still carried `CHECK (points_spent = 70)`, so **every**
-- purchase was refused: the price had been living in two places after all, and
-- the one the app cannot see refused the write.
--
-- The price now lives in exactly one place, `public.freeze_price()` (the three
-- functions that mention it all call it), and the table only asserts that
-- something positive was paid — a state check, not a price copy.
--
-- Caught by `supabase/tests/phase_4_points_bids_freeze.sql` check 6.1 before any
-- user could hit it.

alter table public.freezes
  drop constraint if exists freezes_points_spent_check;

alter table public.freezes
  add constraint freezes_points_spent_check check (points_spent > 0);