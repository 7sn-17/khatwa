-- `register_device` could never succeed: the address capture named a PL/pgSQL
-- variable `ip`, the same name as the column it inserts into, so Postgres
-- rejected the statement as ambiguous (42702) on every call.
--
-- That is the real reason no device was ever registered — the app was calling
-- the RPC correctly the whole time, and the API answered 400. With no FID in
-- `device_tokens`, every pushable notification was written off as `no_device`,
-- so an encouragement reached nobody. The regression arrived with the ban
-- feature (`20261211160000_stage_d2_admin_dashboard.sql`), which added the IP
-- capture to this function — before it, registration worked.
--
-- Two fixes:
--   * the variables are named `client_ip`, so no unqualified reference can
--     collide with a column (`b.ip = client_ip`, `on conflict (user_id, ip)`);
--   * the capture runs in its own block, so a failure in the ban bookkeeping
--     can never cost the device its registration again.
--
-- `assert_not_blocked` had the same collision (`b.ip = ip`) and is fixed with
-- it; it is called by `register_device`, and by anything else that guards on a
-- ban.

create or replace function public.assert_not_blocked(p_user uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  client_ip text;
begin
  if exists (select 1 from public.blocked_users b where b.user_id = p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  client_ip := public.request_ip();
  if client_ip is not null and exists (
    select 1 from public.blocked_ips b where b.ip = client_ip
  ) then
    raise exception 'ip_blocked' using errcode = 'P0001';
  end if;
end;
$fn$;

revoke all on function public.assert_not_blocked(uuid)
  from public, anon, authenticated;

create or replace function public.register_device(
  p_token text,
  p_platform text default 'android'
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  client_ip text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_token is null or char_length(p_token) not between 8 and 512 then
    raise exception 'invalid_token' using errcode = '22023';
  end if;

  -- A banned account, or a banned address, cannot even register a device.
  perform public.assert_not_blocked(me);

  perform public.ensure_profile(me);

  insert into public.device_tokens (token, user_id, platform, updated_at)
  values (p_token, me, coalesce(p_platform, 'android'), now())
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        updated_at = now();

  -- The address is for the ban feature only. It is remembered in its own block
  -- so no problem here can roll back the registration above.
  begin
    client_ip := public.request_ip();
    if client_ip is not null then
      insert into public.user_ip_addresses (user_id, ip, last_seen_at)
      values (me, client_ip, now())
      on conflict (user_id, ip) do update set last_seen_at = now();
    end if;
  exception
    when others then
      null;
  end;
end;
$fn$;

comment on function public.register_device(text, text) is
  $c$
Stores this device's Firebase Installation ID (FID) so the sender can address
it, and remembers the request address for the ban feature. The registration is
never lost to a failure in that bookkeeping: the address capture is isolated.
  $c$;