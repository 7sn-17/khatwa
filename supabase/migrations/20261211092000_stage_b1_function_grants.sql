-- Stage B.1 — the client function surface starts closed, and the leaks close.
--
-- PostgreSQL gives every new function EXECUTE to PUBLIC, so a migration that
-- creates a function and grants it to `authenticated` also leaves it callable by
-- `anon` unless the PUBLIC grant is revoked. Phase 1.8 already set that
-- convention for tables (`new public tables grant nothing to anon or
-- authenticated`); this does the same for functions, so a future RPC cannot leak
-- just by forgetting its revoke.
--
-- Four earlier batches did forget, and the Phase 1.5 privilege suite caught
-- them: `anon` could reach all of these.
--
--   * `update_group`        — an admin write; only a signed-in caller may try it
--   * `my_groups_today`     — the caller's own groups
--   * `my_week_summary`     — the caller's own week
--   * `assert_bidding_on` / `assert_encourage_on` / `assert_freeze_on`
--                           — internal trigger guards, not a client API
--
-- Each keeps its intended grant and loses the PUBLIC one. The trigger guards
-- are closed to every client role: they are fired by the tables' triggers, and
-- PostgreSQL checks EXECUTE when a trigger is created, not when it fires.

alter default privileges in schema public
  revoke execute on functions from public, anon;

revoke all on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  boolean, boolean
) from public, anon;

grant execute on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  boolean, boolean
) to authenticated;

revoke all on function public.my_groups_today() from public, anon;
grant execute on function public.my_groups_today() to authenticated;

revoke all on function public.my_week_summary(uuid) from public, anon;
grant execute on function public.my_week_summary(uuid) to authenticated;

revoke all on function public.assert_bidding_on() from public, anon, authenticated;
revoke all on function public.assert_encourage_on() from public, anon, authenticated;
revoke all on function public.assert_freeze_on() from public, anon, authenticated;
