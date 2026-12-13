-- The referral trigger functions are not the client's to call (found by
-- `supabase/tests/phase_1_5_notifications.sql`, 2026-12-13).
--
-- Postgres grants EXECUTE on a new function to PUBLIC by default, so the four
-- trigger bodies the referral work added were reachable by `anon` and
-- `authenticated` unless they were revoked — and the structural check that
-- says "only the client API is exposed" caught it. A trigger function is
-- server innards: a client has no business calling `profiles_assign_referral_code`
-- (it would mint codes outside a profile write) or the counter syncs.
--
-- Same rule as every other internal here: if it is not in the client API list
-- in that suite, no client role may execute it.

revoke all on function public.profiles_assign_referral_code()
  from public, anon, authenticated;
revoke all on function public.confirm_referral_on_first_wird()
  from public, anon, authenticated;
revoke all on function public.referrals_sync_counters()
  from public, anon, authenticated;
revoke all on function public.group_members_sync_streak()
  from public, anon, authenticated;

comment on function public.profiles_assign_referral_code() is
  'Trigger only: gives a new profile its invitation code. No client role may call it.';
comment on function public.confirm_referral_on_first_wird() is
  'Trigger only: confirms a pending referral when the invitee finishes their first wird.';
