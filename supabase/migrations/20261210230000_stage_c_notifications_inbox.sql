-- Stage C — the in-app notification inbox.
--
-- The member's notifications were already in the database. `notifications_log`
-- is the outbox behind FCM: one row per user per notification, and the
-- `send-notifications` Edge Function writes the rendered Arabic `title` and
-- `body` back onto the row when it actually sends the push (that is why a
-- `pending` row has no title yet — it has not been sent).
--
-- So nothing needed to be invented, only exposed and marked:
--
--   * the table grants `authenticated` SELECT with a `user_id = auth.uid()`
--     policy, so a member could already read their own rows;
--   * it grants no UPDATE at all, and there was no `read_at` column to set —
--     which is exactly why the screen was local-state only.
--
-- Three small functions, all `security definer` and filtered on `auth.uid()`:
-- the list (with the Damascus clock and a server-computed "how long ago"), the
-- unread count the bell badge shows, and the mark-read write.
--
-- **What appears in an inbox is what was really sent.** A row is listed only
-- when `status = 'sent'` and it has a title, so a notification that was
-- deliberately skipped (`stale_day`, `already_completed`, `paused`) or that
-- never got through is not shown as if it had arrived. The dispatch path is
-- untouched: the Edge Function still owns what is pushed.

-- ---------------------------------------------------------------------------
-- 1. The read marker.
-- ---------------------------------------------------------------------------
alter table public.notifications_log
  add column if not exists read_at timestamptz;

comment on column public.notifications_log.read_at is
  'When the member read this notification in the app; null means unread. Set '
  'only by mark_notifications_read(), never by the dispatch path.';

-- The inbox reads one member's sent rows, newest first. Partial on the status
-- the read filters on, so the index stays small.
create index if not exists notifications_log_inbox_idx
  on public.notifications_log (user_id, sent_at desc, id desc)
  where status = 'sent';

-- ---------------------------------------------------------------------------
-- 2. The list.
-- ---------------------------------------------------------------------------
-- `minutes_ago`, `day_offset` and `clock` are all computed here, against the
-- server's Damascus time: the phone's clock is never a time authority, and a
-- relative label ("قبل ٣ ساعات") has to agree with the day the notification
-- really belongs to.
create or replace function public.my_notifications(p_limit integer default 30)
returns table (
  id bigint,
  type text,
  title text,
  body text,
  group_id uuid,
  sent_at timestamptz,
  minutes_ago integer,
  day_offset integer,
  clock text,
  read_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with mine as (
    select
      n.id,
      n.type,
      n.title,
      n.body,
      n.group_id,
      n.read_at,
      coalesce(n.sent_at, n.created_at) as at
    from public.notifications_log n
    where n.user_id = auth.uid()
      and n.status = 'sent'
      and n.title is not null
  ),
  now_local as (
    select (now() at time zone 'Asia/Damascus') as t
  )
  select
    m.id,
    m.type,
    m.title,
    m.body,
    m.group_id,
    m.at,
    greatest(0, (extract(epoch from (n.t - (m.at at time zone 'Asia/Damascus'))) / 60)::int),
    (n.t::date - (m.at at time zone 'Asia/Damascus')::date),
    to_char(m.at at time zone 'Asia/Damascus', 'HH24:MI'),
    m.read_at
  from mine m
  cross join now_local n
  order by m.at desc, m.id desc
  limit least(greatest(coalesce(p_limit, 30), 1), 100);
$fn$;

-- ---------------------------------------------------------------------------
-- 3. The bell badge.
-- ---------------------------------------------------------------------------
create or replace function public.my_unread_notifications()
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select count(*)::int
  from public.notifications_log n
  where n.user_id = auth.uid()
    and n.status = 'sent'
    and n.title is not null
    and n.read_at is null;
$fn$;

-- ---------------------------------------------------------------------------
-- 4. Marking read (all, or a list of ids).
-- ---------------------------------------------------------------------------
-- Idempotent on purpose: the sheet can mark one row on tap and then "mark all",
-- and a retry after a dropped response must not fail or double-count.
create or replace function public.mark_notifications_read(
  p_ids bigint[] default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  marked integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  update public.notifications_log n
    set read_at = now()
    where n.user_id = me
      and n.status = 'sent'
      and n.read_at is null
      and (p_ids is null or n.id = any (p_ids));
  get diagnostics marked = row_count;

  return marked;
end;
$fn$;

revoke all on function public.my_notifications(integer) from public, anon;
revoke all on function public.my_unread_notifications() from public, anon;
revoke all on function public.mark_notifications_read(bigint[]) from public, anon;
grant execute on function public.my_notifications(integer) to authenticated;
grant execute on function public.my_unread_notifications() to authenticated;
grant execute on function public.mark_notifications_read(bigint[]) to authenticated;
