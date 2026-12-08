-- Phase 1.8 — lock the client trust surface (PRD §15.5).
--
-- Phase 1.7 revoked a few specific grants, but Supabase's default privileges
-- had granted ALL on every new `public` table to `anon` and `authenticated`.
-- "ALL" includes TRUNCATE (which ignores RLS), REFERENCES and TRIGGER, and it
-- left INSERT/DELETE on `groups` and `group_members` even after the write
-- revokes. The surviving DELETE policies then let an admin write around the
-- RPCs and leave the schema inconsistent (an orphan `streaks` row, an adminless
-- group, a group deleted without its day results).
--
-- This migration pins the exact client surface and makes future `public`
-- tables private by default, so the claim in SECURITY.md ("a client can only
-- read/write its own rows and its own groups; group writes go through the
-- RPCs") is literally true of the grants, not just the policies:
--
--   * `anon` gets nothing — the app has no anonymous access path (every request
--     follows a Google sign-in);
--   * `authenticated` gets SELECT on the readable tables, plus the two
--     column-scoped writes on `profiles` the app performs directly;
--   * everything else (daily_stats, device_tokens, feature_flags, job_state,
--     notifications_log writes, server_config, usage_*, notify_state) is
--     reached only through SECURITY DEFINER functions;
--   * the four policies made dead by the write revokes are dropped.
--
-- SECURITY DEFINER functions run as their owner, so every RPC, the RLS helpers
-- and the scheduled jobs keep working unchanged.

-- ===========================================================================
-- 1. anon: no table access at all (RLS already denied every row; this removes
-- the grants so a future policy cannot accidentally expose them).
-- ===========================================================================
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;

-- ===========================================================================
-- 2. authenticated: reset, then grant only what the client uses.
-- ===========================================================================
revoke all on all tables in schema public from authenticated;
revoke all on all sequences in schema public from authenticated;
alter default privileges in schema public revoke all on tables from authenticated;

grant usage on schema public to authenticated;

-- profiles: read your own/co-members, and edit only your name and picture.
grant select on public.profiles to authenticated;
grant insert (id, display_name, avatar_url) on public.profiles to authenticated;
grant update (display_name, avatar_url) on public.profiles to authenticated;

-- Read-only tables the client (or the invoker `group_day_view`) reads.
grant select on
  public.groups,
  public.group_members,
  public.daily_assignments,
  public.completions,
  public.streaks,
  public.group_day_results,
  public.notifications_log
to authenticated;

-- ===========================================================================
-- 3. Drop the policies the write revokes turned into dead code. Every group
-- mutation now goes through a SECURITY DEFINER RPC.
-- ===========================================================================
drop policy if exists groups_update_admin on public.groups;
drop policy if exists groups_delete_admin on public.groups;
drop policy if exists group_members_update_admin on public.group_members;
drop policy if exists group_members_delete_admin on public.group_members;
