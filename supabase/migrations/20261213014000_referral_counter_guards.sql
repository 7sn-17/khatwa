-- Deleting an inviter must not crash the counters (found by
-- `supabase/tests/referrals.sql`, 2026-12-13).
--
-- `referrals.inviter_id` is `on delete set null`, so removing an account issues
-- an UPDATE on its referrals rows. The sync trigger then asked for the *old*
-- inviter's counters — a profile that no longer exists — and the upsert into
-- `global_totals` failed its foreign key, which took the whole account deletion
-- with it. An account deletion must never depend on the state of a counter.
--
-- The guard is one question: there is nothing to count for a member who is not
-- there. Every other caller keeps working exactly as before.

create or replace function public.sync_global_totals_counters(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  best_streak integer;
  invited integer;
begin
  -- A deleted account has no counters and no row to keep them in. This is the
  -- path an account deletion takes (the FK nulls the column, the trigger fires,
  -- the profile is gone), so it must be a quiet no-op rather than a failure.
  if p_user is null
     or not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select coalesce(max(m.personal_streak), 0)::int into best_streak
  from public.group_members m
  where m.user_id = p_user and not m.is_banned;

  select count(*)::int into invited
  from public.referrals r
  where r.inviter_id = p_user and r.status = 'confirmed';

  insert into public.global_totals (user_id, streak, invitations)
  values (p_user, best_streak, invited)
  on conflict (user_id) do update
    set streak = excluded.streak,
        invitations = excluded.invitations,
        updated_at = now()
    where (public.global_totals.streak, public.global_totals.invitations)
      is distinct from (excluded.streak, excluded.invitations);
end;
$fn$;

comment on function public.sync_global_totals_counters(uuid) is
  'Recomputes the streak and invitation counters of one member. A deleted or unknown member is a quiet no-op, so an account deletion can never fail on a counter.';

revoke all on function public.sync_global_totals_counters(uuid)
  from public, anon, authenticated;
