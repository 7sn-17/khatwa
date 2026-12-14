-- Referral redemption: idempotent response, and confirmation at once for an
-- invitee who already reads.
--
-- Both are owner reports (2026-12-15):
--
-- 1. A replay of the same code answered `already_referred`, so a member whose
--    success response was lost was told they had already used a code. The RPC
--    now returns the prior success (same inviter, same points) when the stored
--    `code_used` matches, and refuses only a *different* code.
-- 2. Confirmation was stamped only by a `completions` insert *after* the link,
--    so an invitee who was already reading stayed `pending` for ever and the
--    «الدعوات» board never counted them — a real invitation could leave the board
--    empty. The link is inserted as `confirmed` when the invitee has any
--    completion, and the pending rows already in the table are backfilled.

create or replace function public.enter_referral_code(p_code text)
returns table (inviter_name text, points integer)
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  me uuid := auth.uid();
  normalised text := upper(btrim(coalesce(p_code, '')));
  inviter public.profiles;
  my_code text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  bonus integer := public.referral_points();
  my_name text;
  existing public.referrals;
  prior public.profiles;
  has_read boolean;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if normalised !~ '^[A-Z0-9]{4}$' then
    raise exception 'invalid_code' using errcode = '22023';
  end if;

  select p.referral_code, p.display_name
    into my_code, my_name
  from public.profiles p where p.id = me;

  if my_code is not null and my_code = normalised then
    raise exception 'own_code' using errcode = '22023';
  end if;

  -- Already linked? A replay of the *same* code is the same success, not a
  -- refusal: the write may have landed and its response been lost.
  select * into existing from public.referrals r where r.invitee_id = me;
  if existing.invitee_id is not null then
    if existing.code_used = normalised then
      select * into prior from public.profiles p where p.id = existing.inviter_id;
      return query select coalesce(prior.display_name, ''), bonus;
      return;
    end if;
    raise exception 'already_referred' using errcode = '23505';
  end if;

  select * into inviter
  from public.profiles p where p.referral_code = normalised;
  if inviter.id is null then
    raise exception 'invalid_code' using errcode = '22023';
  end if;

  -- An invitee who already read has already done the thing that confirms a
  -- referral.
  select exists (
    select 1 from public.completions c where c.user_id = me
  ) into has_read;

  begin
    insert into public.referrals (
      invitee_id, inviter_id, code_used, day, status, confirmed_at
    )
    values (
      me, inviter.id, normalised, today,
      case when has_read then 'confirmed' else 'pending' end,
      case when has_read then now() end
    );
  exception when unique_violation then
    raise exception 'already_referred' using errcode = '23505';
  end;

  update public.profiles p
     set has_redeemed_invite = true
   where p.id = me;

  perform public.credit_referral_points(inviter.id, today);
  perform public.credit_referral_points(me, today);

  if has_read then
    perform public.sync_global_totals_counters(inviter.id);
  end if;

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

revoke all on function public.enter_referral_code(text) from public, anon;
grant execute on function public.enter_referral_code(text) to authenticated;

-- Backfill: a referral whose invitee already finished a wird is confirmed now,
-- and its inviter's invitations counter is recomputed.
do $backfill$
declare
  r record;
begin
  for r in
    update public.referrals rf
       set status = 'confirmed', confirmed_at = now()
     where rf.status = 'pending'
       and exists (
         select 1 from public.completions c where c.user_id = rf.invitee_id
       )
    returning rf.inviter_id
  loop
    if r.inviter_id is not null then
      perform public.sync_global_totals_counters(r.inviter_id);
    end if;
  end loop;
end;
$backfill$;