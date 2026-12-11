-- Stage C — the preference helpers stay internal.
--
-- `notification_pref_kind` and `notification_allowed` were created with a grant
-- to `authenticated`. They did not need it: every caller is a SECURITY DEFINER
-- function that runs as its owner, so the calling member never executes them
-- directly. A grant nobody needs is a bigger client surface than the app's own
-- API list allows — the Phase 1.5 suite, which enumerates exactly what a client
-- may call, caught them on the very next run.
--
-- The two real RPCs stay: `my_notification_prefs` and `set_notification_pref`
-- are the screen's read and write, and they pin `auth.uid()` themselves.
--
-- The table grant is untouched: a member still reads their own rows under RLS,
-- because the screen's read goes through the RPC anyway and the policy is what
-- keeps a direct read honest.

revoke all on function public.notification_pref_kind(text)
  from public, anon, authenticated;

revoke all on function public.notification_allowed(uuid, text)
  from public, anon, authenticated;

comment on function public.notification_pref_kind(text) is
  $c$
Internal: the switch a notification kind belongs to, or null when no switch owns
it (administrative and core kinds). Called from SECURITY DEFINER functions that
run as their owner, never by a client — no role holds EXECUTE on purpose.
  $c$;

comment on function public.notification_allowed(uuid, text) is
  $c$
Internal: may this member be told something of this kind right now? True when no
switch owns the kind or when the member's switch for it is on; a missing row
means on. Called from the enqueue paths, which are SECURITY DEFINER, so no client
role holds EXECUTE on purpose.
  $c$;
