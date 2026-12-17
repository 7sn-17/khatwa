-- The day a member reported someone is a **Damascus** day, never the server's
-- (owner's rule: Asia/Damascus is the only time authority).
--
-- Found while a CI run happened to fall in the 21:00–24:00 UTC window: the
-- server's TimeZone is UTC, so `created_at::date` is the *UTC* date, while
-- `today` is the Damascus date — and for three hours every night they differ.
-- A member could then file a second report against the same person in the
-- same Damascus day, because the dedupe compared a Damascus day to a UTC one.
--
-- One line changes: the day is derived by casting the timestamp **into**
-- Damascus first. Everything else is the function exactly as it shipped.

create or replace function public.report_member(
  p_group uuid,
  p_reported uuid,
  p_reason text,
  p_details text default null,
  p_category text default 'other'
)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  created public.reports;
  today date := (now() at time zone 'Asia/Damascus')::date;
  recent int;
  cat text := coalesce(nullif(btrim(p_category), ''), 'other');
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if cat not in ('inappropriate', 'harassment', 'spam', 'cheating', 'other') then
    raise exception 'invalid_category' using errcode = '22023';
  end if;
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if p_reported = me then
    raise exception 'cannot_report_self' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.group_members m
    where m.group_id = p_group and m.user_id = p_reported and not m.is_banned
  ) then
    raise exception 'target_not_member' using errcode = 'P0001';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 2 and 60 then
    raise exception 'invalid_reason' using errcode = '22023';
  end if;
  if p_details is not null and char_length(p_details) > 500 then
    raise exception 'details_too_long' using errcode = '22023';
  end if;

  -- One report per person per group per day, and a hard daily cap: the button
  -- must not become a spam channel (free tier, §3.2).
  if exists (
    select 1 from public.reports r
    where r.reporter_id = me and r.reported_id = p_reported
      and r.group_id = p_group
      and (r.created_at at time zone 'Asia/Damascus')::date = today
  ) then
    raise exception 'already_reported_today' using errcode = 'P0001';
  end if;
  select count(*) into recent
  from public.reports r
  where r.reporter_id = me and r.created_at > now() - interval '1 day';
  if recent >= 10 then
    raise exception 'report_limit' using errcode = 'P0001';
  end if;

  insert into public.reports (
    reporter_id, reported_id, group_id, reason, details, category
  )
  values (
    me, p_reported, p_group, btrim(p_reason), nullif(btrim(p_details), ''), cat
  )
  returning * into created;

  return created;
end;
$fn$;

revoke all on function public.report_member(uuid, uuid, text, text, text)
  from public;
grant execute on function public.report_member(uuid, uuid, text, text, text)
  to authenticated;
