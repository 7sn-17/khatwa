-- Global reports: flagging someone you share no group with (owner, 2026-12-15).
--
-- The two audiences were already separated before this file existed, and the
-- separation is structural rather than a policy someone must remember:
--
--   * `reports` has no `scope` column. Scope is **derived**: `group_id IS NOT
--     NULL` is a group report, `group_id IS NULL` is a global one.
--   * the table has RLS enabled with **no policies** and **no grants** to `anon`
--     or `authenticated`, so no client can read it at all; every read is a
--     SECURITY DEFINER RPC.
--   * `admin_report_list(p_group, p_status)` refuses anyone who is not an app
--     admin unless they name a group they administer, and then filters
--     `r.group_id = p_group`. A group admin therefore cannot see another group's
--     reports **and cannot see a global one** — that needs `p_group IS NULL`,
--     which the guard permits for an app admin alone.
--
-- What was missing was a way to *file* a global report: `report_member` requires
-- `is_group_member(p_group)` and refuses with `target_not_member` unless the
-- reported member is in that group, so both parties were always in one group.
-- This adds the second road, and nothing else.
--
-- Owner approval is required before this runs against production.

create or replace function public.report_user(
  p_reported uuid,
  p_reason text,
  p_details text default null
)
returns public.reports
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  trimmed text := btrim(coalesce(p_reason, ''));
  created public.reports;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_reported is null then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_reported = me then
    raise exception 'cannot_report_self' using errcode = 'P0001';
  end if;

  -- They share a group: that is a **group** report, and it must go through
  -- `report_member` so it reaches that group's own admins and is rate-limited
  -- there. Refusing here keeps one report from having two homes, and stops the
  -- global road being used to route around a group admin.
  if exists (
    select 1
    from public.group_members mine
    join public.group_members theirs on theirs.group_id = mine.group_id
    where mine.user_id = me and theirs.user_id = p_reported
  ) then
    raise exception 'use_group_report' using errcode = 'P0001';
  end if;

  if trimmed = '' or char_length(trimmed) not between 2 and 60 then
    raise exception 'invalid_reason' using errcode = '22023';
  end if;
  if p_details is not null and char_length(p_details) > 500 then
    raise exception 'details_too_long' using errcode = '22023';
  end if;

  -- One report per reporter per target per Damascus day, **whichever road** was
  -- used: the filter is deliberately not narrowed to a group.
  if exists (
    select 1
    from public.reports r
    where r.reporter_id = me
      and r.reported_id = p_reported
      and (r.created_at at time zone 'Asia/Damascus')::date = today
  ) then
    raise exception 'already_reported_today' using errcode = 'P0001';
  end if;

  -- `group_id` NULL is the whole point: this row belongs to no group, so no
  -- group admin can ever be shown it.
  insert into public.reports (
    reporter_id, reported_id, group_id, reason, details, category
  )
  values (
    me, p_reported, null, trimmed,
    nullif(btrim(coalesce(p_details, '')), ''),
    'other'
  )
  returning * into created;

  return created;
end;
$fn$;

revoke all on function public.report_user(uuid, text, text) from public, anon;
grant execute on function public.report_user(uuid, text, text) to authenticated;

comment on function public.report_user(uuid, text, text) is
  $c$
Files a report about someone the caller shares no group with — the general
leaderboard's road. It writes `group_id = NULL`, which is what confines the row
to the app admin: `admin_report_list` reaches such a row only when p_group is
null, and it permits that for an app admin alone. Refused with `use_group_report`
when the two do share a group (that is `report_member`'s job), `cannot_report_self`
for oneself, `already_reported_today` for a second report on the same person that
day whichever road filed the first, and `invalid_reason` / `details_too_long`
for text the table itself would reject.
  $c$;