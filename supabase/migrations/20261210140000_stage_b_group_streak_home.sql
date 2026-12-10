-- Stage B — the group streak gets one home: the group row.
--
-- `streaks` holds one row per (user, group) and carried BOTH streaks, so a
-- group-level number was copied onto every member's row and rewritten for all
-- of them on every recompute. Two consequences, both of which this fixes:
--
--   * a member who joined after the last recompute kept the column default 0,
--     so reading "the group streak" out of that table was a trap: a `limit 1`
--     can pick a stale row and print a number that was never true, and only
--     `max()` stayed honest;
--   * `group_day_view` had to join `streaks` once per member to read one
--     group-wide number.
--
-- The streak is a property of the group, so it now lives on the group row.
-- `last_group_success_date` moves with it — it was written and never read by
-- anything, and leaving it behind would have kept the per-member replication.
-- `streaks` keeps strictly personal data (personal_streak and its last date).
--
-- Cost, honestly:
--   * WRITE — `recompute_streaks` wrote the group's member rows twice (one
--     statement for the group fields, one for `personal_streak`). It now writes
--     them once, plus a single group row: fewer row versions per recompute.
--   * READ — `group_day_view` loses its per-member `streaks` join.
--   * READ (app) — the Today card reads the streak with the group list it
--     already fetches (`select ... from groups`), so the card costs exactly
--     what it cost before: no extra query, no extra row, and `my_groups_today`
--     is untouched.
--
-- This is the only place the value is stored, so the card and the group screen
-- cannot disagree, and there is no stale copy to be honest about.

-- ===========================================================================
-- 1. The group's own streak
-- ===========================================================================
alter table public.groups
  add column group_streak integer not null default 0,
  add column last_group_success_date date;

alter table public.groups
  add constraint groups_group_streak_check check (group_streak >= 0);

-- Backfill once from the same history `recompute_streaks` reads: the days
-- after the last break, counting only successful ones, so a freeze day adds
-- nothing and breaks nothing (PRD §8.2). Set-based: one pass for every group,
-- not a loop of per-group recomputes.
update public.groups g
  set group_streak = coalesce((
        select count(*)
        from public.group_day_results r
        where r.group_id = g.id
          and r.succeeded
          and r.day > coalesce((
            select max(r2.day)
            from public.group_day_results r2
            where r2.group_id = g.id and r2.broken
          ), '0001-01-01'::date)
      ), 0),
      last_group_success_date = (
        select max(r.day)
        from public.group_day_results r
        where r.group_id = g.id and r.succeeded
      );

-- ===========================================================================
-- 2. One writer: the group row for the group counter, the member rows for the
--    personal one. Same values as before, same triggers, same job.
-- ===========================================================================
create or replace function public.recompute_streaks(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  -- Group streak: a freeze day counts for neither success nor break, so the
  -- count runs over the succeeded days after the last broken one.
  update public.groups g
    set group_streak = coalesce((
          select count(*)
          from public.group_day_results r
          where r.group_id = g.id
            and r.succeeded
            and r.day > coalesce((
              select max(r2.day)
              from public.group_day_results r2
              where r2.group_id = g.id and r2.broken
            ), '0001-01-01'::date)
        ), 0),
        last_group_success_date = (
          select max(r.day)
          from public.group_day_results r
          where r.group_id = g.id and r.succeeded
        )
    where g.id = p_group;

  update public.streaks s
    set personal_streak = coalesce((
          select count(*)
          from public.daily_assignments a
          where a.group_id = p_group
            and a.user_id = s.user_id
            and a.status = 'completed'
            and a.assignment_date > coalesce((
              select max(a2.assignment_date)
              from public.daily_assignments a2
              where a2.group_id = p_group
                and a2.user_id = s.user_id
                and a2.status = 'missed'
            ), '0001-01-01'::date)
        ), 0),
        last_personal_completed_date = (
          select max(a.assignment_date)
          from public.daily_assignments a
          where a.group_id = p_group
            and a.user_id = s.user_id
            and a.status = 'completed'
        ),
        updated_at = now()
    where s.group_id = p_group;

  update public.group_members m
    set personal_streak = s.personal_streak
    from public.streaks s
    where m.group_id = p_group
      and s.group_id = p_group
      and m.user_id = s.user_id;
end;
$fn$;

revoke all on function public.recompute_streaks(uuid) from public;

-- ===========================================================================
-- 3. The per-member table keeps only personal data
-- ===========================================================================
alter table public.streaks
  drop column group_streak,
  drop column last_group_success_date;

-- ===========================================================================
-- 4. `group_day_view` reads the group's number from the group row: the
--    per-member `streaks` join disappears, one row is read instead of one per
--    member.
-- ===========================================================================
create or replace function public.group_day_view(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  personal_streak integer,
  group_streak integer,
  has_assignment boolean,
  status text,
  start_page integer,
  end_page integer,
  group_froze_on date
)
language sql
stable
set search_path = ''
as $fn$
  select
    m.user_id,
    p.display_name,
    p.avatar_url,
    m.role,
    m.personal_streak,
    g.group_streak,
    a.id is not null as has_assignment,
    a.status,
    a.start_page,
    a.end_page,
    (
      select max(r.day) from public.group_day_results r
      where r.group_id = p_group and r.froze
    ) as group_froze_on
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  join public.groups g on g.id = m.group_id
  left join public.daily_assignments a
    on a.group_id = m.group_id and a.user_id = m.user_id
   and a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  where m.group_id = p_group and not m.is_banned
  order by (case when m.role = 'admin' then 0 else 1 end), m.joined_at;
$fn$;

grant execute on function public.group_day_view(uuid) to authenticated;

comment on column public.groups.group_streak is
  'The group streak: successful days since the last break. A freeze day adds '
  'neither success nor break (PRD 8.2). Written only by recompute_streaks.';
