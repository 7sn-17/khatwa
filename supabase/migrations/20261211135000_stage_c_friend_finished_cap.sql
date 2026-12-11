-- Stage C — a group of fifty gets three pushes, not forty-nine.
--
-- "A friend finished their wird" is queued once per other member, so one person
-- finishing a fifty-member group wrote forty-nine rows and the sender pushed
-- every one of them. On a free plan that is the single biggest burst the app
-- produces, and the forty-ninth is not news.
--
-- So the queue learns to distinguish delivery from push. `push_enabled` is new
-- on `notifications_log`, defaulting to true so every existing kind is unchanged;
-- the day's first three finishers in a group are pushed, and everyone after them
-- is written with `push_enabled = false`. The row is still rendered and still
-- marked sent — the sender delivers it into the inbox without calling FCM — so a
-- member who opens the app sees that their friend finished, and the app's bell
-- count still counts it. Nothing is hidden; only the interruption is gone.
--
-- Independent of the member's own switch: with «الأصدقاء» off there is no row at
-- all (the predicate the previous migration added), with it on the first three
-- are pushed and the rest arrive in-app.
--
-- No new job, no digest: a daily digest for the tail is recorded in tasks.md as a
-- future task, not built here.

-- ---------------------------------------------------------------------------
-- 1. Delivery and push become separate.
-- ---------------------------------------------------------------------------
alter table public.notifications_log
  add column if not exists push_enabled boolean not null default true;

comment on column public.notifications_log.push_enabled is
  'False = deliver into the inbox only, never over FCM. Set by the enqueue path '
  'for the friend-finished tail (the day''s first three finishers are pushed); '
  'true and unchanged for every other kind.';

-- The pending index already covers the drain's read; the flag is on the row.

-- ---------------------------------------------------------------------------
-- 2. The first three finishers are pushed.
-- ---------------------------------------------------------------------------
create or replace function public.enqueue_friend_finished(p_assignment uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  finisher text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  earlier integer;
  created integer;
begin
  select * into a from public.daily_assignments where id = p_assignment;
  if a.id is null or a.assignment_date <> today then
    -- A late offline finish of an earlier day is never announced (PRD §12.5).
    return 0;
  end if;

  select p.display_name into finisher
  from public.profiles p where p.id = a.user_id;

  -- Who got here first. Only the day's first three finishers are pushed: in a
  -- group of fifty that is three notifications instead of forty-nine, and the
  -- rest are still delivered — into the inbox, not onto a lock screen. A tie is
  -- treated as "at or before", so two people finishing in the same second are
  -- both early rather than both late.
  select count(distinct a2.user_id) into earlier
  from public.daily_assignments a2
  where a2.group_id = a.group_id
    and a2.assignment_date = a.assignment_date
    and a2.status in ('completed', 'frozen')
    and a2.user_id <> a.user_id
    and a2.completed_at <= coalesce(a.completed_at, now());

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id,
    a.group_id,
    'friend_finished',
    'friend:' || a.assignment_date || ':' || a.group_id || ':' || a.user_id
      || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object(
      'name', coalesce(finisher, ''),
      'start_page', a.start_page,
      'end_page', a.end_page
    ),
    earlier < 3
  from public.group_members m
  where m.group_id = a.group_id
    and not m.is_banned
    and m.user_id <> a.user_id
    and public.notification_allowed(m.user_id, 'friend_finished')
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;
