-- Phase 1.5 — notifications, realtime, free-tier monitoring (PRD §3.2.9, §12,
-- §14.10, §15.1–§15.4, §16.16).
--
-- Notification model: nothing is *sent* from a trigger. Cheap batch inserts
-- only queue rows in `notifications_log`; a single Edge Function
-- (`send-notifications`) drains that queue over FCM HTTP v1 and is the only
-- thing that talks to Firebase. The queue is flushed by the catch-up dispatcher
-- below (the three reminder moments, §12.1) and by one async poke per
-- completion (so "a friend finished" arrives at once, §12.2) — never one call
-- per member and never one per recipient (PRD §3.2.4).

-- ===========================================================================
-- 1. Notification queue and log (PRD §12, §14.10)
-- ===========================================================================
create table public.notifications_log (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  group_id uuid references public.groups (id) on delete cascade,
  type text not null check (
    type in ('wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert')
  ),
  -- Makes "each notification is sent only once" structural (PRD §12.5).
  dedupe_key text not null unique,
  -- The Damascus day the notification belongs to; a row from an earlier day is
  -- never sent (PRD §12.5: nothing after midnight).
  day date not null,
  -- Everything the sender needs to render the text (page range, group name,
  -- member name, usage metric). Text lives in the sender, so the app can be
  -- localised without a database migration.
  data jsonb not null default '{}'::jsonb,
  status text not null default 'pending'
    check (status in ('pending', 'sent', 'failed', 'skipped')),
  attempts integer not null default 0,
  -- Filled in by the sender once it knows what it actually sent.
  title text,
  body text,
  error text,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);

create index notifications_log_pending_idx
  on public.notifications_log (id) where status = 'pending';
create index notifications_log_user_idx
  on public.notifications_log (user_id, created_at desc);
create index notifications_log_day_idx on public.notifications_log (day);

-- FCM device registrations (Firebase Installation ids). Private: never readable
-- by a client, written through the RPCs below only.
create table public.device_tokens (
  token text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  platform text not null default 'android',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index device_tokens_user_idx on public.device_tokens (user_id);

-- ===========================================================================
-- 2. Free-tier monitoring (PRD §3.2.9, §14.12, §18.12)
-- ===========================================================================

-- Internal configuration. `functions_base_url` is the project's functions
-- endpoint — public information (the same ref the app uses), not a secret.
create table public.server_config (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);

insert into public.server_config (key, value)
values ('functions_base_url',
        'https://nauuumdjpdqnqgcdtwkb.supabase.co/functions/v1')
on conflict (key) do nothing;

-- Small kill switches. `notifications_paused` is flipped on automatically at
-- 90% of a free-plan limit and pauses only the non-essential notifications
-- (PRD §3.2.9, §12.5).
create table public.feature_flags (
  key text primary key,
  enabled boolean not null default false,
  note text,
  updated_at timestamptz not null default now()
);

insert into public.feature_flags (key, enabled, note)
values ('notifications_paused', false, 'auto-set at 90% of a free-plan limit')
on conflict (key) do nothing;

-- The free-plan ceilings we can measure. Values from the Supabase free plan.
create table public.usage_limits (
  metric text primary key,
  limit_value bigint not null,
  unit text not null,
  period text not null,
  note text
);

insert into public.usage_limits (metric, limit_value, unit, period, note) values
  ('db_bytes', 524288000, 'bytes', 'absolute', 'database size (500 MB)'),
  ('mau', 50000, 'users', 'monthly', 'monthly active users'),
  ('edge_invocations', 500000, 'calls', 'monthly', 'edge function calls'),
  ('realtime_messages', 2000000, 'messages', 'monthly', 'realtime messages'),
  ('realtime_peak_connections', 200, 'connections', 'absolute',
   'realtime concurrent peak'),
  ('egress_bytes', 5368709120, 'bytes', 'monthly', 'unified egress (5 GB)')
on conflict (metric) do nothing;

-- One row per day: the measurable usage snapshots, plus small counters the
-- functions bump as work happens.
create table public.usage_daily (
  day date primary key,
  db_bytes bigint not null default 0,
  public_bytes bigint not null default 0,
  mau integer not null default 0,
  total_users integer not null default 0,
  total_groups integer not null default 0,
  completions integer not null default 0,
  notifications_sent integer not null default 0,
  realtime_messages bigint not null default 0,
  notify_pokes integer not null default 0,
  computed_at timestamptz not null default now()
);

-- One row per (day, metric, threshold) that was crossed.
create table public.usage_alerts (
  day date not null,
  metric text not null,
  threshold integer not null,
  used bigint not null,
  limit_value bigint not null,
  percent numeric(10, 2) not null,
  created_at timestamptz not null default now(),
  primary key (day, metric, threshold)
);

-- Atomic throttle for the public flush endpoint: one run per 5 seconds.
create table public.notify_state (
  id boolean primary key default true check (id),
  last_poke_at timestamptz not null default 'epoch'::timestamptz
);

insert into public.notify_state (id) values (true) on conflict (id) do nothing;

-- The app administrator(s) get the usage alerts (Phase 5 grows this into a
-- fuller admin role).
alter table public.profiles
  add column if not exists is_app_admin boolean not null default false;

-- ===========================================================================
-- 3. Queue writers (cheap single statements — never a per-user loop)
-- ===========================================================================

-- One generic enqueue used by the specific writers below.
create or replace function public.enqueue_notification(
  p_user uuid,
  p_group uuid,
  p_type text,
  p_dedupe_key text,
  p_data jsonb,
  p_day date
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  values (p_user, p_group, p_type, p_dedupe_key, p_day, p_data)
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

-- Today's wird (PRD §12.1.1): one row per assignment, in one statement.
-- `p_late` marks a catch-up send so the text can explain the delay (§16.16).
create or replace function public.enqueue_wird_notifications(
  p_day date,
  p_late boolean default false
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    a.user_id,
    a.group_id,
    'wird',
    'wird:' || p_day || ':' || a.group_id || ':' || a.user_id,
    p_day,
    jsonb_build_object(
      'start_page', a.start_page,
      'end_page', a.end_page,
      'group_name', g.name,
      'late', p_late
    )
  from public.daily_assignments a
  join public.groups g on g.id = a.group_id
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  where a.assignment_date = p_day
    and g.status = 'active'
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

-- The afternoon reminder and the 10 PM warning (PRD §12.1.2–3): only for
-- members who have not finished, so nobody is reminded twice.
create or replace function public.enqueue_reminder_notifications(
  p_day date,
  p_type text
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  if p_type not in ('afternoon', 'warning') then
    raise exception 'invalid_reminder_type' using errcode = '22023';
  end if;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    a.user_id,
    a.group_id,
    p_type,
    p_type || ':' || p_day || ':' || a.group_id || ':' || a.user_id,
    p_day,
    jsonb_build_object(
      'start_page', a.start_page,
      'end_page', a.end_page,
      'group_name', g.name
    )
  from public.daily_assignments a
  join public.groups g on g.id = a.group_id
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  where a.assignment_date = p_day
    and a.status = 'pending'
    and g.status = 'active'
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

-- "A friend finished their wird" (PRD §12.2.5): queued for the *other* members
-- of the group in one statement. Called by the completion trigger — this queues
-- only; the send still happens in the Edge Function (PRD §15.2).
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
  created integer;
begin
  select * into a from public.daily_assignments where id = p_assignment;
  if a.id is null or a.assignment_date <> today then
    -- A late offline finish of an earlier day is never announced (PRD §12.5).
    return 0;
  end if;

  select p.display_name into finisher
  from public.profiles p where p.id = a.user_id;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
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
    )
  from public.group_members m
  where m.group_id = a.group_id
    and not m.is_banned
    and m.user_id <> a.user_id
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

-- The usage alert to the app admins (PRD §3.2.9).
create or replace function public.enqueue_usage_alert(
  p_day date,
  p_metric text,
  p_threshold integer,
  p_percent numeric,
  p_limit bigint
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    p.id,
    null,
    'usage_alert',
    'usage:' || p_day || ':' || p_metric || ':' || p_threshold || ':' || p.id,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object(
      'metric', p_metric,
      'threshold', p_threshold,
      'percent', p_percent,
      'limit', p_limit
    )
  from public.profiles p
  where p.is_app_admin
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

-- ===========================================================================
-- 4. Drop what is stale, then send (PRD §12.5, §16.16)
-- ===========================================================================

-- A pending notification that is no longer true is skipped, not sent: a row
-- from an earlier Damascus day never goes out after midnight, and a reminder is
-- useless once that member has finished (PRD §12.5).
create or replace function public.prune_notifications(
  p_now timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (coalesce(p_now, now()) at time zone 'Asia/Damascus')::date;
  pruned integer;
begin
  update public.notifications_log n
    set status = 'skipped',
        error = case
          when n.day < today then 'stale_day'
          else 'already_completed'
        end
    where n.status = 'pending'
      and (
        n.day < today
        or (
          n.type in ('wird', 'afternoon', 'warning')
          and n.group_id is not null
          and exists (
            select 1
            from public.daily_assignments a
            where a.group_id = n.group_id
              and a.user_id = n.user_id
              and a.assignment_date = n.day
              and a.status = 'completed'
          )
        )
      );
  get diagnostics pruned = row_count;
  return pruned;
end;
$fn$;

-- One async HTTP call to the sender, which drains everything pending. `pg_net`
-- delivers it after this transaction commits, so the queued rows are already
-- visible to the function.
create or replace function public.poke_notifier()
returns bigint
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  base text;
  request_id bigint;
begin
  select value into base from public.server_config
  where key = 'functions_base_url';
  if base is null then
    return null;
  end if;

  insert into public.usage_daily (day, notify_pokes)
  values ((now() at time zone 'Asia/Damascus')::date, 1)
  on conflict (day) do update
    set notify_pokes = public.usage_daily.notify_pokes + 1;

  select net.http_post(
    url := base || '/send-notifications',
    headers := '{"Content-Type": "application/json"}'::jsonb,
    body := '{"source":"db"}'::jsonb,
    timeout_milliseconds := 8000
  ) into request_id;

  return request_id;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- The notification dispatcher. It runs every 15 minutes and sends only what is
-- due (06:00 wird, 16:00 afternoon reminder, 22:00 warning), which also makes a
-- missed run self-catching-up (PRD §16.16). Cheap: most runs do nothing.
-- `p_now` is for deterministic tests; the job calls it with the real clock.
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

  if paused then
    -- Essential types stay (today's wird and the last warning, PRD §12.5).
    update public.notifications_log
      set status = 'skipped', error = 'paused'
      where status = 'pending' and type in ('afternoon', 'friend_finished');
  end if;

  -- Today's wird: due at 06:00, and still catch-up-able later the same day.
  if hh >= 6 and not exists (
    select 1 from public.notifications_log
    where type = 'wird' and day = today
  ) then
    created := created + public.enqueue_wird_notifications(today, hh >= 7);
  end if;

  if hh >= 16 and hh < 22 then
    created := created + public.enqueue_reminder_notifications(today, 'afternoon');
  end if;

  -- Two hours before the end of the day, and never after midnight.
  if hh >= 22 then
    created := created + public.enqueue_reminder_notifications(today, 'warning');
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

-- ===========================================================================
-- 4b. The completion path: queue the "a friend finished" rows, then flush once
-- (PRD §12.2.5, §15.2). Still no per-member and no per-recipient call.
-- ===========================================================================
create or replace function public.on_completion_inserted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
begin
  select * into a from public.daily_assignments where id = new.assignment_id;
  if a.id is null then
    return new;
  end if;

  update public.daily_assignments
    set status = 'completed',
        completed_at = coalesce(completed_at, new.completed_at_server)
    where id = a.id and status <> 'completed';

  if found then
    update public.group_members
      set personal_page_pointer = greatest(personal_page_pointer, a.end_page)
      where group_id = a.group_id and user_id = a.user_id;

    perform public.recompute_streaks(a.group_id);

    -- Queue only — the Edge Function does the sending (PRD §15.2).
    perform public.enqueue_friend_finished(a.id);
  end if;

  return new;
end;
$fn$;

create or replace function public.complete_wird(
  p_assignment uuid,
  p_idempotency_key text,
  p_client_time timestamptz default null
)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
  effective timestamptz;
  inserted integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_idempotency_key is null
     or char_length(p_idempotency_key) not between 8 and 128 then
    raise exception 'invalid_key' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;

  -- Replay (double press, or an offline finish that already synced): success.
  if a.status = 'completed' then
    return a;
  end if;

  effective := coalesce(least(p_client_time, now()), now());
  if (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server,
    completed_at_client
  )
  values (a.id, me, p_idempotency_key, now(), p_client_time)
  on conflict (assignment_id) do nothing;
  get diagnostics inserted = row_count;

  select * into a from public.daily_assignments where id = a.id;

  -- If the day had already been finalized, recompute it (and the next day, whose
  -- outcome depends on it) so streaks match the real finish time.
  if exists (
    select 1 from public.group_day_results r
    where r.group_id = a.group_id and r.day = a.assignment_date
  ) then
    perform public.finalize_group_day(a.group_id, a.assignment_date, false);
    if exists (
      select 1 from public.group_day_results r
      where r.group_id = a.group_id and r.day = a.assignment_date + 1
    ) then
      perform public.finalize_group_day(a.group_id, a.assignment_date + 1, false);
    end if;
    perform public.recompute_streaks(a.group_id);
  end if;

  -- One asynchronous flush per real completion. Pruning first drops this
  -- member's now-pointless reminders (PRD §12.5); a replay never pokes.
  if inserted > 0 then
    perform public.prune_notifications();
    perform public.poke_notifier();
  end if;

  return a;
end;
$fn$;

-- ===========================================================================
-- 5. Usage recording and thresholds (PRD §3.2.9, §18.12)
-- ===========================================================================
create or replace function public.record_daily_usage(p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.usage_daily (
    day, db_bytes, public_bytes, mau, total_users, total_groups, completions,
    notifications_sent, computed_at
  )
  values (
    p_day,
    pg_database_size(current_database()),
    (
      select coalesce(sum(pg_total_relation_size(c.oid)), 0)
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relkind = 'r'
    ),
    (
      select count(*) from auth.users
      where last_sign_in_at > now() - interval '30 days'
    ),
    (select count(*) from auth.users),
    (select count(*) from public.groups where status = 'active'),
    (
      select count(*) from public.daily_assignments
      where assignment_date = p_day and status = 'completed'
    ),
    (
      select count(*) from public.notifications_log
      where day = p_day and status = 'sent'
    ),
    now()
  )
  on conflict (day) do update
    set db_bytes = excluded.db_bytes,
        public_bytes = excluded.public_bytes,
        mau = excluded.mau,
        total_users = excluded.total_users,
        total_groups = excluded.total_groups,
        completions = excluded.completions,
        notifications_sent = excluded.notifications_sent,
        computed_at = now();
end;
$fn$;

-- Alert at 70%, pause the non-essential notifications at 90% (PRD §3.2.9).
create or replace function public.check_usage_thresholds(p_day date)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  u public.usage_daily;
  rec record;
  pct numeric;
  band integer;
  created integer := 0;
begin
  select * into u from public.usage_daily where day = p_day;
  if u.day is null then
    return 0;
  end if;

  for rec in
    select
      l.metric,
      l.limit_value,
      case l.metric
        when 'db_bytes' then u.db_bytes
        when 'mau' then u.mau::bigint
        when 'edge_invocations' then u.notify_pokes::bigint
        when 'realtime_messages' then u.realtime_messages
        else 0
      end as used
    from public.usage_limits l
  loop
    if rec.limit_value <= 0 or rec.used is null then
      continue;
    end if;

    pct := least(round(rec.used * 100.0 / rec.limit_value, 2), 9999.99);
    if pct >= 90 then
      band := 90;
    elsif pct >= 70 then
      band := 70;
    else
      continue;
    end if;

    insert into public.usage_alerts (
      day, metric, threshold, used, limit_value, percent
    )
    values (p_day, rec.metric, band, rec.used, rec.limit_value, pct)
    on conflict (day, metric, threshold) do nothing;

    if found then
      created := created + 1;

      if band = 90 then
        insert into public.feature_flags (key, enabled, note, updated_at)
        values (
          'notifications_paused', true,
          'auto: ' || rec.metric || ' at ' || pct || '% on ' || p_day,
          now()
        )
        on conflict (key) do update
          set enabled = true, note = excluded.note, updated_at = now();
      end if;

      created := created + public.enqueue_usage_alert(
        p_day, rec.metric, band, pct, rec.limit_value
      );
    end if;
  end loop;

  return created;
end;
$fn$;

-- The midnight job records the day's usage after it settles the streaks, so
-- there is no extra scheduled job for monitoring (PRD §3.2.3).
create or replace function public.run_midnight_job()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  yday date := today - 1;
  last date;
  d date;
  g uuid;
  processed integer := 0;
begin
  select last_day into last from public.job_state where job = 'midnight';
  d := coalesce(last + 1, yday);

  while d <= yday loop
    for g in
      select id from public.groups
      where status = 'active'
        and (created_at at time zone 'Asia/Damascus')::date <= d
    loop
      perform public.finalize_group_day(g, d);
    end loop;
    perform public.refresh_daily_stats(d);
    perform public.record_daily_usage(d);
    perform public.check_usage_thresholds(d);
    processed := processed + 1;
    d := d + 1;
  end loop;

  for g in select id from public.groups where status = 'active' loop
    perform public.recompute_streaks(g);
  end loop;

  insert into public.job_state (job, last_day, updated_at)
  values ('midnight', greatest(coalesce(last, yday), yday), now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  if exists (
    select 1 from public.notifications_log where status = 'pending'
  ) then
    perform public.poke_notifier();
  end if;

  return processed;
end;
$fn$;

-- ===========================================================================
-- 6. Device registration RPCs
-- ===========================================================================
create or replace function public.register_device(
  p_token text,
  p_platform text default 'android'
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_token is null or char_length(p_token) not between 8 and 512 then
    raise exception 'invalid_token' using errcode = '22023';
  end if;

  perform public.ensure_profile(me);

  insert into public.device_tokens (token, user_id, platform, updated_at)
  values (p_token, me, coalesce(p_platform, 'android'), now())
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        updated_at = now();
end;
$fn$;

create or replace function public.unregister_device(p_token text)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  delete from public.device_tokens
  where token = p_token and user_id = me;
end;
$fn$;

-- What the completion path and the dispatcher read to know if the sender is
-- already busy (the send endpoint is public, so the throttle lives here).
create or replace function public.claim_notifier_slot(p_seconds integer default 5)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  claimed boolean;
begin
  update public.notify_state
    set last_poke_at = now()
    where id and last_poke_at < now() - make_interval(secs => p_seconds)
    returning true into claimed;

  return coalesce(claimed, false);
end;
$fn$;

-- ===========================================================================
-- 7. Writes that must stay trusted: queue rows go through the RPCs only
-- ===========================================================================
alter table public.notifications_log enable row level security;
alter table public.device_tokens enable row level security;
alter table public.server_config enable row level security;
alter table public.feature_flags enable row level security;
alter table public.usage_limits enable row level security;
alter table public.usage_daily enable row level security;
alter table public.usage_alerts enable row level security;
alter table public.notify_state enable row level security;

-- A member can read their own notification history (useful for a later
-- settings screen); nothing else on these tables is client-visible.
create policy notifications_log_select_own on public.notifications_log
  for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.notifications_log from anon, authenticated;
revoke all on public.device_tokens from anon, authenticated;
revoke all on public.server_config from anon, authenticated;
revoke all on public.feature_flags from anon, authenticated;
revoke all on public.usage_limits from anon, authenticated;
revoke all on public.usage_daily from anon, authenticated;
revoke all on public.usage_alerts from anon, authenticated;
revoke all on public.notify_state from anon, authenticated;

grant select on public.notifications_log to authenticated;

revoke all on function public.enqueue_notification(uuid, uuid, text, text, jsonb, date)
  from public;
revoke all on function public.enqueue_wird_notifications(date, boolean) from public;
revoke all on function public.enqueue_reminder_notifications(date, text) from public;
revoke all on function public.enqueue_friend_finished(uuid) from public;
revoke all on function public.enqueue_usage_alert(date, text, integer, numeric, bigint)
  from public;
revoke all on function public.prune_notifications(timestamptz) from public;
revoke all on function public.poke_notifier() from public;
revoke all on function public.dispatch_notifications(timestamptz) from public;
revoke all on function public.record_daily_usage(date) from public;
revoke all on function public.check_usage_thresholds(date) from public;
revoke all on function public.claim_notifier_slot(integer) from public;
revoke all on function public.register_device(text, text) from public;
revoke all on function public.unregister_device(text) from public;

grant execute on function public.register_device(text, text) to authenticated;
grant execute on function public.unregister_device(text) to authenticated;
-- `claim_notifier_slot` is called by the service role from the Edge Function.
grant execute on function public.claim_notifier_slot(integer) to service_role;

-- Re-assert the completion path's access (these were replaced above).
revoke all on function public.on_completion_inserted() from public;
revoke all on function public.complete_wird(uuid, text, timestamptz) from public;
grant execute on function public.complete_wird(uuid, text, timestamptz)
  to authenticated;

-- ===========================================================================
-- 8. Realtime: one channel per group, an event only when a row actually
-- changes (PRD §15.3). Postgres Changes, so no polling anywhere.
-- ===========================================================================
do $blk$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime')
  then
    create publication supabase_realtime;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'daily_assignments'
  ) then
    alter publication supabase_realtime add table public.daily_assignments;
  end if;
end;
$blk$;

-- Filters and old-row images need the whole row in the WAL stream.
alter table public.daily_assignments replica identity full;

-- ===========================================================================
-- 9. The notification dispatcher: every 15 minutes, 5 past the hour so it runs
-- after the 06:00 distribution. It only sends what is due.
-- ===========================================================================
select cron.schedule(
  'khatwa_notify_dispatch',
  '5,20,35,50 * * * *',
  $job$select public.dispatch_notifications()$job$
);
