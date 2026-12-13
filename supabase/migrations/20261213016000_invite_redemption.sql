-- Invitations, part two — the anti-cheat flag (owner, 2026-12-13).
--
-- The rule was already enforced by the shape of `referrals`: it is keyed by
-- `invitee_id`, so a second link is impossible rather than merely refused. This
-- migration adds the fact the **app** needs to show the truth — a redeemed
-- invitation turns the Settings gift into a checkmark — without asking the
-- client to infer it from a count.
--
--   * `profiles.has_redeemed_invite` — true once, never back to false. It is
--     written by `enter_referral_code` in the same transaction as the link, so
--     the flag and the row can never disagree, and it is protected from client
--     writes by a trigger of its own (a member cannot clear it to redeem again).
--   * `my_referral_stats()` answers it, so the app reads one small row.
--
-- `enter_referral_code` *is* the redeem RPC: it validates the code, normalises
-- it, refuses a self-redeem and a second redeem, pays both sides once and tells
-- both members. Its name is kept deliberately — 1.0.2 already calls it, and
-- renaming it would break installed clients for no gain.

-- ---------------------------------------------------------------------------
-- 1. The flag
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column if not exists has_redeemed_invite boolean not null default false;

comment on column public.profiles.has_redeemed_invite is
  'True once the member has redeemed an invitation code. Monotonic: set by enter_referral_code, never by a client, never back to false.';

-- Backfill from the table that is the record (the flag is the app's copy of it).
update public.profiles p
   set has_redeemed_invite = true
 where p.has_redeemed_invite = false
   and exists (select 1 from public.referrals r where r.invitee_id = p.id);

-- The flag is the server's to write, exactly like `is_app_admin`. SECURITY
-- INVOKER on purpose: inside a SECURITY DEFINER function `current_user` is the
-- definer and the guard would always pass. It fires only when the column is
-- named in the UPDATE, so an ordinary profile save never pays for it.
create or replace function public.protect_redeemed_invite_flag()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $fn$
begin
  if new.has_redeemed_invite is distinct from old.has_redeemed_invite
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'has_redeemed_invite_protected' using errcode = '42501';
  end if;
  return new;
end;
$fn$;

revoke all on function public.protect_redeemed_invite_flag()
  from public, anon, authenticated;

drop trigger if exists profiles_protect_redeemed_invite on public.profiles;
create trigger profiles_protect_redeemed_invite
  before update of has_redeemed_invite on public.profiles
  for each row execute function public.protect_redeemed_invite_flag();

-- ---------------------------------------------------------------------------
-- 2. The read the app uses: the same row, plus the flag
-- ---------------------------------------------------------------------------
-- `returns table` cannot be widened in place, so the function is dropped and
-- rebuilt (its grants go with it and are re-made below).
drop function if exists public.my_referral_stats();

create or replace function public.my_referral_stats()
returns table (
  code text,
  joined integer,
  confirmed integer,
  points_each integer,
  has_redeemed boolean
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    coalesce(p.referral_code, ''),
    coalesce(j.n, 0)::int,
    coalesce(c.n, 0)::int,
    public.referral_points(),
    coalesce(p.has_redeemed_invite, false)
  from public.profiles p
  left join (
    select r.inviter_id, count(*)::int as n
    from public.referrals r where r.inviter_id is not null group by r.inviter_id
  ) j on j.inviter_id = p.id
  left join (
    select r.inviter_id, count(*)::int as n
    from public.referrals r
    where r.status = 'confirmed' and r.inviter_id is not null
    group by r.inviter_id
  ) c on c.inviter_id = p.id
  where p.id = auth.uid();
$fn$;

comment on function public.my_referral_stats() is
  'The caller''s invitation code, how many friends joined with it, how many became readers, what each invitation pays, and whether the caller has already redeemed someone else''s code.';

revoke all on function public.my_referral_stats() from public, anon;
grant execute on function public.my_referral_stats() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. The redeem RPC gains the flag, in the same transaction as the link
-- ---------------------------------------------------------------------------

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
  if normalised !~ '^[A-Z0-9]{4,12}$' then
    raise exception 'invalid_code' using errcode = '22023';
  end if;

  select p.referral_code, p.display_name, p.has_redeemed_invite
    into my_code, my_name, already
  from public.profiles p where p.id = me;

  if my_code is not null and my_code = normalised then
    raise exception 'own_code' using errcode = '22023';
  end if;

  -- Two witnesses, asked together: the flag (fast, and the app's own truth) and
  -- the row (the record). Either one is enough to refuse, and the primary key
  -- below is the third.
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
    -- Two attempts raced: the first one is the referral, and this one is a
    -- refusal, never a second bonus.
    raise exception 'already_referred' using errcode = '23505';
  end;

  -- The flag lands with the link, inside this transaction: the app can trust it
  -- the moment the call returns. The guard trigger passes because this runs as
  -- the function's definer.
  update public.profiles p
     set has_redeemed_invite = true
   where p.id = me;

  -- Both sides, once each, in this transaction.
  perform public.credit_referral_points(inviter.id, today);
  perform public.credit_referral_points(me, today);

  -- The inviter hears who joined through their code, and what it paid.
  perform public.enqueue_notification(
    inviter.id, null, 'referral_joined', 'referral:inviter:' || me,
    jsonb_build_object(
      'name', coalesce(my_name, ''),
      'points', bonus,
      'role', 'inviter'
    ),
    today
  );
  -- The invitee is told their welcome landed.
  perform public.enqueue_notification(
    me, null, 'referral_joined', 'referral:invitee:' || me,
    jsonb_build_object('points', bonus, 'role', 'invitee'),
    today
  );

  return query select coalesce(inviter.display_name, ''), bonus;
end;
$fn$;

comment on function public.enter_referral_code(text) is
  'The redeem RPC: links the caller to the member whose code they entered, sets profiles.has_redeemed_invite, pays both sides once, and tells both. Refuses invalid_code / own_code / already_referred.';

revoke all on function public.enter_referral_code(text) from public, anon;
grant execute on function public.enter_referral_code(text) to authenticated;