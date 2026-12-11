-- Stage C — one bid notice a day, however many times the bid changes.
--
-- `friend_bid` was the only notification kind whose dedupe key did not follow
-- the rule the rest of them follow: at most one row per (recipient, kind,
-- subject, day). Its key carried `b.extra_pages`, so a member who bids three
-- pages and then raises it to five produces a row for each value — the same
-- friend's bid, announced twice in one afternoon.
--
-- The subject of "a friend bid" is the friend's own reading that day, not the
-- number they picked, so the key is the bidder's day, group and user:
-- re-bidding updates the existing row (the RPC already upserts on the
-- assignment) and announces nothing new, while the notice still carries the
-- current `extra_pages`, so what the member reads stays true.
--
-- Audited at the same time and left alone, because each already means what it
-- says: `wird` (day, group, member), `friend_finished` (day, group, finisher,
-- recipient), `winner` / `group_frozen` (group, day, member), `nudge` (group,
-- sender, recipient, day), `khatmah_*` (group, round, member — once per round,
-- which is the subject), `freeze_available` (member, month), `usage:` (day,
-- metric, threshold, admin), the join and member kinds (group, subject,
-- recipient) and the two admin-authored kinds (their own row id).

create or replace function public.place_bid(
  p_assignment uuid,
  p_extra_pages integer
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  remaining integer;
  extra integer;
  bidder text;
  b public.bids;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.assignment_date <> today then
    raise exception 'not_today' using errcode = 'P0001';
  end if;
  if a.status <> 'pending' then
    -- Bidding is only before finishing (§10.1).
    raise exception 'already_finished' using errcode = 'P0001';
  end if;

  -- Never past the end of the khatmah (§16.20).
  remaining := 604 - a.end_page;
  if remaining < 1 then
    raise exception 'khatmah_complete' using errcode = 'P0001';
  end if;

  extra := least(greatest(coalesce(p_extra_pages, 0), 1), remaining);
  if extra < 1 then
    raise exception 'invalid_extra_pages' using errcode = '22023';
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, completed_at, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, extra,
    a.end_page + 1, a.end_page + extra, 'active', null, now()
  )
  on conflict (assignment_id) do update
    set extra_pages = excluded.extra_pages,
        bid_start_page = excluded.bid_start_page,
        bid_end_page = excluded.bid_end_page,
        status = 'active',
        completed_at = null,
        updated_at = now()
  returning * into b;

  select display_name into bidder from public.profiles where id = me;

  -- "A friend bid +N" to the rest of the group (§12.2.6). Queued only.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    m.user_id, a.group_id, 'friend_bid',
    'friend_bid:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object('name', bidder, 'extra_pages', b.extra_pages)
  from public.group_members m
  where m.group_id = a.group_id and m.user_id <> me and not m.is_banned
    and public.notification_allowed(m.user_id, 'friend_bid')
  on conflict (dedupe_key) do nothing;

  return b;
end;
$fn$;
