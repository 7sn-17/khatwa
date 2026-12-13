-- An invitation code is four characters, like a group's (owner, 2026-12-13).
--
-- The reason is the one the group code already had: a code is read aloud, typed
-- from a screenshot and sent over WhatsApp, and six characters is two too many
-- for that. The alphabet stays confusable-free (no `O/0`, `I/1/L`), and the code
-- is still the server's to mint, never a client's to choose.
--
-- Codes already handed out are six characters, which the new rule does not
-- allow, so every one is re-minted in one pass. **A code that was already shared
-- stops working** — the invitation is a day old and the owner asked for the
-- shorter shape. This note is here so that trade is not discovered later.

-- ---------------------------------------------------------------------------
-- 1. The generator
-- ---------------------------------------------------------------------------

create or replace function public.generate_referral_code()
returns text
language plpgsql
volatile
set search_path = ''
as $fn$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  code text := '';
  i integer;
begin
  for i in 1..4 loop
    code := code ||
      substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
  end loop;
  return code;
end;
$fn$;

comment on function public.generate_referral_code() is
  'One invitation code: exactly four characters, no confusables. Server-side only.';

revoke all on function public.generate_referral_code() from public, anon;
revoke all on function public.generate_referral_code() from authenticated;

-- ---------------------------------------------------------------------------
-- 2. The stored codes, and the column's own rule
-- ---------------------------------------------------------------------------
-- Six hundred thousand four-character codes over this alphabet, and a unique
-- index behind them; a collision is retried rather than accepted.
do $regenerate$
declare
  p record;
  candidate text;
  tries integer;
begin
  for p in
    select id from public.profiles where referral_code !~ '^[A-Z0-9]{4}$'
  loop
    tries := 0;
    loop
      candidate := public.generate_referral_code();
      exit when not exists (
        select 1 from public.profiles x where x.referral_code = candidate
      );
      tries := tries + 1;
      if tries > 50 then
        raise exception 'referral_code_exhausted';
      end if;
    end loop;
    update public.profiles set referral_code = candidate where id = p.id;
  end loop;
end;
$regenerate$;

comment on column public.profiles.referral_code is
  'The member''s own invitation code: four uppercase characters, unique, assigned by the server.';

-- The shape is the column's rule, not the RPC's memory: the group code carries
-- the same CHECK, and a malformed code can never be stored by any path.
alter table public.profiles
  drop constraint if exists profiles_referral_code_check;
alter table public.profiles
  add constraint profiles_referral_code_check
  check (referral_code ~ '^[A-Z0-9]{4}$');

-- ---------------------------------------------------------------------------
-- 3. The redeem RPC accepts exactly that shape
-- ---------------------------------------------------------------------------
-- Body unchanged except for the validation: four characters, normalised
-- (trimmed, uppercased) first, so `abc1`, `ABC1` and ` abc1 ` are one code. The
-- flag, the refusals, the +5/+5 and both notifications are untouched.

create or replace function public.enter_referral_code(p_code text)
returns table (inviter_name text, points integer)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  normalised text := upper(btrim(coalesce(p_code, '')));
  inviter public.profiles;
  my_code text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  bonus integer := public.referral_points();
  my_name text;
  already boolean;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if normalised !~ '^[A-Z0-9]{4}$' then
    raise exception 'invalid_code' using errcode = '22023';
  end if;

  select p.referral_code, p.display_name, p.has_redeemed_invite
    into my_code, my_name, already
  from public.profiles p where p.id = me;

  if my_code is not null and my_code = normalised then
    raise exception 'own_code' using errcode = '22023';
  end if;

  if coalesce(already, false)
     or exists (select 1 from public.referrals r where r.invitee_id = me) then
    raise exception 'already_referred' using errcode = '23505';
  end if;

  select * into inviter
  from public.profiles p where p.referral_code = normalised;
  if inviter.id is null then
    raise exception 'invalid_code' using errcode = '22023';
  end if;

  begin
    insert into public.referrals (invitee_id, inviter_id, code_used, day)
    values (me, inviter.id, normalised, today);
  exception when unique_violation then
    raise exception 'already_referred' using errcode = '23505';
  end;

  update public.profiles p
     set has_redeemed_invite = true
   where p.id = me;

  perform public.credit_referral_points(inviter.id, today);
  perform public.credit_referral_points(me, today);

  perform public.enqueue_notification(
    inviter.id, null, 'referral_joined', 'referral:inviter:' || me,
    jsonb_build_object(
      'name', coalesce(my_name, ''),
      'points', bonus,
      'role', 'inviter'
    ),
    today
  );
  perform public.enqueue_notification(
    me, null, 'referral_joined', 'referral:invitee:' || me,
    jsonb_build_object('points', bonus, 'role', 'invitee'),
    today
  );

  return query select coalesce(inviter.display_name, ''), bonus;
end;
$fn$;

comment on function public.enter_referral_code(text) is
  'The redeem RPC: links the caller to the member whose four-character code they entered, sets profiles.has_redeemed_invite, pays both sides once, and tells both. Refuses invalid_code / own_code / already_referred.';

revoke all on function public.enter_referral_code(text) from public, anon;
grant execute on function public.enter_referral_code(text) to authenticated;