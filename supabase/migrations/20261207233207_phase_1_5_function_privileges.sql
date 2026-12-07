-- Phase 1.5 hardening — lock down the RPC surface (PRD §15.5).
--
-- Supabase's default privileges grant EXECUTE on every new function in the
-- `public` schema to `anon`, `authenticated` and `service_role`. The earlier
-- phases revoked from the `PUBLIC` pseudo-role, which does not remove those
-- explicit grants, so in practice a client (signed in, or even anonymous) could
-- call internals such as `run_midnight_job()`, `distribute_daily_wird()`,
-- `finalize_group_day()`, `enqueue_notification()` or `poke_notifier()`.
--
-- This migration keeps ONLY the API the app is meant to call, grants it to
-- `authenticated` alone, and makes future functions private by default.

do $blk$
declare
  -- The API the client calls. Everything else in `public` becomes internal.
  client_api text[] := array[
    'my_today_assignment', 'complete_wird', 'undo_wird', 'update_group_pages',
    'create_group', 'join_group_by_code', 'regenerate_invite_code',
    'transfer_admin', 'leave_group', 'end_group', 'delete_my_account',
    'group_day_view', 'register_device', 'unregister_device',
    -- Called from inside the RLS policies, so the caller needs EXECUTE.
    'is_group_member', 'is_group_admin', 'shares_group_with',
    'can_see_assignment'
  ];
  f record;
begin
  for f in
    select p.oid, p.proname, pg_catalog.oidvectortypes(p.proargtypes) as args
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
  loop
    if f.proname = any (client_api) then
      execute format(
        'revoke all on function public.%I(%s) from anon, public',
        f.proname, f.args
      );
      execute format(
        'grant execute on function public.%I(%s) to authenticated',
        f.proname, f.args
      );
    else
      -- Internal: no client role may execute it. `service_role` keeps whatever
      -- it has, so the Edge Functions can still call their helpers.
      execute format(
        'revoke all on function public.%I(%s) from anon, authenticated, public',
        f.proname, f.args
      );
    end if;
  end loop;
end;
$blk$;

-- Future functions in `public` start private; a later migration must grant
-- anything that is meant to be callable.
alter default privileges in schema public
  revoke execute on functions from anon, authenticated;
