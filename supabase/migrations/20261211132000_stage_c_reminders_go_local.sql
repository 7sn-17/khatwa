-- Stage C — the reminders become the device's, and the server stops minding.
--
-- Until now the server sent three moments a day (PRD §12.1): the 06:00 wird,
-- a 16:00 "your wird is not done" nudge, and a 22:00 last warning. The group
-- admin could switch the last two off for their whole group
-- (\`groups.remind_afternoon\` / \`remind_evening\`).
--
-- Stage C moves the reminders to the phone, where they belong: the member picks
-- their own three times per group, and they fire locally with no round trip, no
-- push quota and no dependence on a dispatcher that runs every fifteen minutes.
-- Two of the three server reminders therefore stop existing, and the per-group
-- switches that gated them have nothing left to gate.
--
-- What stays: the 06:00 wird assignment and its notification. That is not a
-- reminder — it is the day's wird being handed out, the one thing a member
-- cannot get from their own device (it needs the server's distribution), and it
-- is unchanged.
--
-- What goes: \`enqueue_reminder_notifications\`, its two calls in the dispatcher,
-- and the two columns. Nothing else read them except the admin overview, the
-- admin write and the group change log, all three of which shed them here.
--
-- No other kind, job, or schedule changes. The dispatcher still runs at the same
-- fifteen-minute cadence for the wird and for the completion pokes.

-- ---------------------------------------------------------------------------
-- 1. The dispatcher no longer queues a reminder.
-- ---------------------------------------------------------------------------
create or replace function public.dispatch_notifications(
  p_now timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  damascus timestamp := (coalesce(p_now, now()) at time zone 'Asia/Damascus');
  today date := damascus::date;
  hh integer := extract(hour from damascus)::integer;
  paused boolean;
  created integer := 0;
  pending integer;
begin
  perform public.prune_notifications(p_now);

  select coalesce(f.enabled, false) into paused
  from public.feature_flags f where f.key = 'notifications_paused';
  paused := coalesce(paused, false);

  -- Catch up a missed 06:00 distribution (PRD §16.16): without it there are no
  -- assignments, so the day would be lost. `distribute_daily_wird` is idempotent
  -- and records its watermark.
  if hh >= 6 and coalesce(
       (select s.last_day from public.job_state s where s.job = 'distribute'),
       '0001-01-01'::date
     ) < today then
    perform public.distribute_daily_wird();
  end if;

  -- Today's wird: due at 06:00, once a day, and still catch-up-able later the
  -- same day if the 06:00 run was missed.
  --
  -- The watermark is what makes this safe. The old guard asked "does any
  -- wird row exist for today?" — a global question: if a row ever went
  -- missing (a prune, a manual delete, a bug) the next run treated the whole
  -- day as un-sent and pushed the wird to every member a second time.
  if hh >= 6 and coalesce(
       (select s.last_day from public.job_state s
         where s.job = 'wird_notifications'),
       '0001-01-01'::date
     ) < today then
    created := created + public.enqueue_wird_notifications(today, hh >= 7);
    insert into public.job_state (job, last_day, updated_at)
    values ('wird_notifications', today, now())
    on conflict (job) do update
      set last_day = excluded.last_day, updated_at = now();
  end if;

  -- Apply the pause only after queueing, so this run cannot enqueue a kind the
  -- pause is meant to stop. The 06:00 wird is essential and stays (PRD §12.5);
  -- the afternoon and evening reminders are no longer the server's to send —
  -- they are the device's own schedule now (Stage C).
  if paused then
    update public.notifications_log
      set status = 'skipped', error = 'paused'
      where status = 'pending' and type = 'friend_finished';
  end if;

  select count(*) into pending
  from public.notifications_log where status = 'pending';
  if pending > 0 then
    perform public.poke_notifier();
  end if;

  insert into public.job_state (job, last_day, updated_at)
  values ('notifications', today, now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return created;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 2. The reminder enqueue has no callers left.
-- ---------------------------------------------------------------------------
drop function if exists public.enqueue_reminder_notifications(date, text);

-- ---------------------------------------------------------------------------
-- 3. The admin overview sheds the two switches.
-- ---------------------------------------------------------------------------
-- A changed OUT list cannot be \`create or replace\`d, so the function is dropped
-- and recreated and its grants are re-issued.
drop function if exists public.group_admin_overview(uuid);

create or replace function public.group_admin_overview(p_group uuid)
returns table (
  id uuid,
  name text,
  pages_per_day integer,
  current_group_page integer,
  join_policy text,
  type text,
  invite_code text,
  max_members integer,
  encourage_on boolean,
  bidding_on boolean,
  freeze_on boolean,
  ranking_on boolean,
  member_count integer,
  is_admin boolean,
  join_requests integer,
  open_reports integer,
  limit_request_status text,
  limit_requested integer,
  limit_approved integer,
  limit_message text
)
language plpgsql
stable security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  admin boolean;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  admin := public.is_group_admin(p_group);

  return query
  select
    g.id, g.name, g.pages_per_day, g.current_group_page, g.join_policy, g.type,
    g.invite_code, g.max_members, g.encourage_on, g.bidding_on, g.freeze_on, g.ranking_on,
    (select count(*)::int from public.group_members m
      where m.group_id = g.id and not m.is_banned),
    admin,
    case when admin then (
      select count(*)::int from public.join_requests jr
      where jr.group_id = g.id and jr.status = 'pending'
    ) else 0 end,
    case when admin then (
      select count(*)::int from public.reports r
      where r.group_id = g.id and r.status = 'open'
    ) else 0 end,
    lr.status, lr.requested_limit, lr.approved_limit, lr.message
  from public.groups g
  left join lateral (
    select r.status, r.requested_limit, r.approved_limit, r.message
    from public.member_limit_requests r
    where r.group_id = g.id and admin
    order by r.created_at desc
    limit 1
  ) lr on true
  where g.id = p_group;
end;
$fn$;

revoke all on function public.group_admin_overview(uuid) from public, anon;
grant execute on function public.group_admin_overview(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. The admin write sheds the two parameters.
-- ---------------------------------------------------------------------------
drop function if exists public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  boolean, boolean, text, integer, text
);

create function public.update_group(
  p_group uuid,
  p_name text default null,
  p_pages integer default null,
  p_join_policy text default null,
  p_max_members integer default null,
  p_encourage boolean default null,
  p_bidding boolean default null,
  p_freeze boolean default null,
  p_ranking boolean default null,
  p_icon_name text default null,
  p_cover integer default null,
  p_picture_url text default null
)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  updated public.groups;
  clean_name text := nullif(btrim(coalesce(p_name, '')), '');
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  if p_name is not null
     and (clean_name is null or char_length(clean_name) not between 2 and 40) then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages is not null and p_pages not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;
  if p_join_policy is not null
     and p_join_policy not in ('open', 'code', 'approval') then
    raise exception 'invalid_policy' using errcode = '22023';
  end if;
  -- Above 10 is the app admin's call, not the group admin's.
  if p_max_members is not null and p_max_members not between 2 and 10 then
    raise exception 'limit_requires_request' using errcode = 'P0001';
  end if;

  update public.groups g
    set name = coalesce(clean_name, g.name),
        pages_per_day = coalesce(p_pages, g.pages_per_day),
        join_policy = coalesce(p_join_policy, g.join_policy),
        type = case
                 when p_join_policy is null then g.type
                 when p_join_policy = 'open' then 'public'
                 else 'private'
               end,
        max_members = coalesce(p_max_members, g.max_members),
        encourage_on = coalesce(p_encourage, g.encourage_on),
        bidding_on = coalesce(p_bidding, g.bidding_on),
        freeze_on = coalesce(p_freeze, g.freeze_on),
        ranking_on = coalesce(p_ranking, g.ranking_on),
        icon_name = coalesce(p_icon_name, g.icon_name),
        cover = coalesce(p_cover, g.cover),
        picture_url = coalesce(p_picture_url, g.picture_url)
    where g.id = p_group and g.status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  return updated;
end;
$fn$;

revoke all on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text
) from public, anon;

grant execute on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text
) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. The change log stops tracking them.
-- ---------------------------------------------------------------------------
create or replace function public.log_group_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if old.name is distinct from new.name then
    perform public.log_group_event(new.id, 'group_renamed',
      jsonb_build_object('from', old.name, 'to', new.name));
  end if;
  if old.pages_per_day is distinct from new.pages_per_day then
    perform public.log_group_event(new.id, 'pages_changed',
      jsonb_build_object('from', old.pages_per_day, 'to', new.pages_per_day));
  end if;
  if old.type is distinct from new.type or old.join_policy is distinct from new.join_policy then
    perform public.log_group_event(new.id, 'privacy_changed',
      jsonb_build_object('type', new.type, 'join_policy', new.join_policy));
  end if;
  if old.invite_code is distinct from new.invite_code then
    perform public.log_group_event(new.id, 'code_regenerated');
  end if;
  if old.admin_id is distinct from new.admin_id then
    perform public.log_group_event(new.id, 'admin_transfer',
      jsonb_build_object('from', old.admin_id, 'to', new.admin_id));
  end if;
  if old.encourage_on is distinct from new.encourage_on
     or old.bidding_on is distinct from new.bidding_on
     or old.freeze_on is distinct from new.freeze_on
     or old.ranking_on is distinct from new.ranking_on then
    perform public.log_group_event(new.id, 'group_settings',
      jsonb_build_object(
        'encourage', new.encourage_on, 'bidding', new.bidding_on,
        'freeze', new.freeze_on, 'ranking', new.ranking_on));
  end if;
  if old.status is distinct from new.status and new.status = 'finished' then
    perform public.log_group_event(new.id, 'group_ended');
  end if;
  return null;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 6. The columns themselves.
-- ---------------------------------------------------------------------------
alter table public.groups
  drop column if exists remind_afternoon,
  drop column if exists remind_evening;

comment on table public.groups is
  'One khatmah reading group. The per-group afternoon/evening reminder switches '
  'were dropped in Stage C: reminders are the member''s own device schedule now '
  '(ReminderPrefs), not a server setting, and the server sends only the 06:00 '
  'wird assignment.';
