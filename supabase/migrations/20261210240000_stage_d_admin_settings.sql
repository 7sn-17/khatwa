-- Stage D — admin settings, real: the member limit, per-group reminders, the
-- limit-request queue, and support tickets.
--
-- Everything here follows the same two rules as the rest of the schema:
--   * the group admin self-serves only what the product allows (2–10 members,
--     the four feature switches, the two reminders, name/page/privacy), and
--     anything beyond that is an **app-admin** decision recorded as a request;
--   * every read is one small function per screen section, filtered on
--     `auth.uid()`, so the free plan is not billed for list-and-filter work.

-- ---------------------------------------------------------------------------
-- 1. The group's own settings.
-- ---------------------------------------------------------------------------
-- `max_members` is the hard cap `join_group_core` enforces. The column allows
-- up to 50 because an app admin can raise a group above the self-serve ceiling;
-- the group admin is capped at 10 by `update_group`, which is what makes the
-- request path necessary rather than decorative.
alter table public.groups
  add column if not exists max_members integer not null default 10,
  add column if not exists remind_afternoon boolean not null default true,
  add column if not exists remind_evening boolean not null default true;

alter table public.groups
  drop constraint if exists groups_max_members_check;
alter table public.groups
  add constraint groups_max_members_check check (max_members between 2 and 50);

comment on column public.groups.max_members is
  'Hard member cap for join_group_core. The group admin self-serves 2–10; a '
  'higher value only arrives through an approved member_limit_request.';
comment on column public.groups.remind_afternoon is
  'Whether the 16:00 Damascus reminder is enqueued for this group.';
comment on column public.groups.remind_evening is
  'Whether the 22:00 Damascus last-warning is enqueued for this group.';

-- `update_group` is the admin screen's one save: every argument is optional and
-- only the ones present are written, so a save costs one round trip instead of
-- one per field, and the `log_group_change` trigger records it as before.
create or replace function public.update_group(
  p_group uuid,
  p_name text default null,
  p_pages integer default null,
  p_join_policy text default null,
  p_max_members integer default null,
  p_remind_afternoon boolean default null,
  p_remind_evening boolean default null,
  p_encourage boolean default null,
  p_bidding boolean default null,
  p_freeze boolean default null,
  p_ranking boolean default null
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
        remind_afternoon = coalesce(p_remind_afternoon, g.remind_afternoon),
        remind_evening = coalesce(p_remind_evening, g.remind_evening),
        encourage_on = coalesce(p_encourage, g.encourage_on),
        bidding_on = coalesce(p_bidding, g.bidding_on),
        freeze_on = coalesce(p_freeze, g.freeze_on),
        ranking_on = coalesce(p_ranking, g.ranking_on)
    where g.id = p_group and g.status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  return updated;
end;
$fn$;

-- The settings log now also fires when only a reminder switch changed.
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
     or old.ranking_on is distinct from new.ranking_on
     or old.remind_afternoon is distinct from new.remind_afternoon
     or old.remind_evening is distinct from new.remind_evening then
    perform public.log_group_event(new.id, 'group_settings',
      jsonb_build_object(
        'encourage', new.encourage_on, 'bidding', new.bidding_on,
        'freeze', new.freeze_on, 'ranking', new.ranking_on,
        'remind_afternoon', new.remind_afternoon,
        'remind_evening', new.remind_evening));
  end if;
  if old.status is distinct from new.status and new.status = 'finished' then
    perform public.log_group_event(new.id, 'group_ended');
  end if;
  return null;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 2. The hard cap actually uses the column.
-- ---------------------------------------------------------------------------
create or replace function public.join_group_core(p_group uuid, p_user uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $function$
declare
  grp public.groups;
  member_count int;
  member_of int;
  start_pg int;
  end_pg int;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
  joiner_name text;
begin
  if p_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if public.is_blocked(p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;

  select * into grp
  from public.groups g
  where g.id = p_group and g.status = 'active'
  for update;
  if grp.id is null then
    raise exception 'invalid_group' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user and m.is_banned
  ) then
    raise exception 'banned' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = p_user
  ) then
    return grp;  -- already a member: idempotent
  end if;

  perform public.ensure_profile(p_user);

  select count(*) into member_count
  from public.group_members m
  where m.group_id = grp.id and not m.is_banned;
  -- The group's own cap: 10 by default, lower if the admin asked for fewer,
  -- higher only after the app admin approved a member-limit request.
  if member_count >= grp.max_members then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  select count(*) into member_of
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = p_user and m.role = 'member' and g.status = 'active'
    and not m.is_banned;
  if member_of >= 5 then
    raise exception 'too_many_groups' using errcode = 'P0001';
  end if;

  start_pg := grp.current_group_page + 1;
  end_pg := least(start_pg + grp.pages_per_day - 1, 604);

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, p_user, 'member', grp.current_group_page, 0);

  insert into public.streaks (user_id, group_id)
  values (p_user, grp.id)
  on conflict do nothing;

  if start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page,
      due_start_page, due_end_page
    )
    values (grp.id, p_user, syria_today, start_pg, end_pg, start_pg, end_pg)
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  update public.join_requests
    set status = 'approved', decided_at = now()
    where group_id = grp.id and user_id = p_user and status = 'pending';

  select display_name into joiner_name from public.profiles where id = p_user;
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    m.user_id, grp.id, 'member_joined',
    'member_joined:' || grp.id || ':' || p_user || ':' || m.user_id,
    syria_today,
    jsonb_build_object('name', joiner_name, 'group', grp.name)
  from public.group_members m
  where m.group_id = grp.id and m.user_id <> p_user and not m.is_banned
  on conflict (dedupe_key) do nothing;

  return grp;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. The reminder switches are enforced where the reminder is enqueued.
-- ---------------------------------------------------------------------------
-- No new job: the 16:00 and 22:00 runs already exist, and this only stops a
-- group's rows from being written when its admin turned that reminder off.
create or replace function public.enqueue_reminder_notifications(
  p_day date,
  p_type text
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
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
    and case
          when p_type = 'afternoon' then g.remind_afternoon
          else g.remind_evening
        end
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Member-limit requests: the queue the app admin answers.
-- ---------------------------------------------------------------------------
-- One pending request per group (the partial unique index), so a worried admin
-- cannot flood the queue by tapping again. The reason is required: the app
-- admin decides with context, not on a bare number.
create table if not exists public.member_limit_requests (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  requested_by uuid not null references public.profiles(id) on delete cascade,
  current_limit integer not null,
  requested_limit integer not null
    check (requested_limit between 11 and 50),
  reason text not null,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id)
);

create unique index if not exists member_limit_requests_one_pending
  on public.member_limit_requests (group_id)
  where status = 'pending';

-- The app admin reads the queue by status, oldest first.
create index if not exists member_limit_requests_queue_idx
  on public.member_limit_requests (status, created_at);

alter table public.member_limit_requests enable row level security;
revoke all on table public.member_limit_requests from public, anon, authenticated;

create or replace function public.request_member_limit(
  p_group uuid,
  p_limit integer,
  p_reason text
)
returns public.member_limit_requests
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  made public.member_limit_requests;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into grp from public.groups where id = p_group and status = 'active';
  if grp.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  if p_limit is null or p_limit not between 11 and 50 then
    raise exception 'invalid_limit' using errcode = '22023';
  end if;
  if reason is null or char_length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if char_length(reason) > 500 then
    raise exception 'reason_too_long' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.member_limit_requests r
    where r.group_id = p_group and r.status = 'pending'
  ) then
    raise exception 'request_pending' using errcode = 'P0001';
  end if;

  insert into public.member_limit_requests (
    group_id, requested_by, current_limit, requested_limit, reason
  )
  values (p_group, me, grp.max_members, p_limit, reason)
  returning * into made;

  return made;
end;
$fn$;

-- What the group admin sees: their latest request for that group, so the
-- screen can say «قيد المراجعة» / «تمت الموافقة» instead of pretending.
create or replace function public.my_member_limit_request(p_group uuid)
returns table (
  id uuid,
  requested_limit integer,
  reason text,
  status text,
  created_at timestamptz,
  reviewed_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select r.id, r.requested_limit, r.reason, r.status, r.created_at, r.reviewed_at
  from public.member_limit_requests r
  where r.group_id = p_group
    and r.requested_by = (select auth.uid())
  order by r.created_at desc
  limit 1;
$fn$;

-- The app admin's queue — this is the documented mechanism: a signed-in app
-- admin (`profiles.is_app_admin = true`) calls this, sees the count **and the
-- reason**, and answers it with review_member_limit_request below.
create or replace function public.admin_member_limit_requests(
  p_status text default 'pending'
)
returns table (
  id uuid,
  group_id uuid,
  group_name text,
  admin_name text,
  current_limit integer,
  requested_limit integer,
  reason text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_app_admin() then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;

  return query
  select r.id, r.group_id, g.name, p.display_name,
         r.current_limit, r.requested_limit, r.reason, r.created_at
  from public.member_limit_requests r
  join public.groups g on g.id = r.group_id
  join public.profiles p on p.id = r.requested_by
  where p_status is null or r.status = p_status
  order by r.created_at asc
  limit 100;
end;
$fn$;

-- Approving raises the group's cap to the requested number; rejecting leaves it
-- where it was. Either way the request is settled, and the group admin sees the
-- outcome in `my_member_limit_request`.
create or replace function public.review_member_limit_request(
  p_request uuid,
  p_status text
)
returns public.member_limit_requests
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  req public.member_limit_requests;
begin
  if not public.is_app_admin() then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;
  if p_status not in ('approved', 'rejected') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  select * into req
  from public.member_limit_requests
  where id = p_request
  for update;
  if req.id is null then
    raise exception 'request_not_found' using errcode = 'P0001';
  end if;
  if req.status <> 'pending' then
    raise exception 'request_not_pending' using errcode = 'P0001';
  end if;

  if p_status = 'approved' then
    update public.groups
      set max_members = req.requested_limit
      where id = req.group_id;
  end if;

  update public.member_limit_requests
    set status = p_status, reviewed_at = now(), reviewed_by = me
    where id = req.id
    returning * into req;

  return req;
end;
$fn$;

revoke all on function public.request_member_limit(uuid, integer, text)
  from public, anon;
revoke all on function public.my_member_limit_request(uuid) from public, anon;
revoke all on function public.admin_member_limit_requests(text) from public, anon;
revoke all on function public.review_member_limit_request(uuid, text)
  from public, anon;
grant execute on function public.request_member_limit(uuid, integer, text)
  to authenticated;
grant execute on function public.my_member_limit_request(uuid) to authenticated;
grant execute on function public.admin_member_limit_requests(text)
  to authenticated;
grant execute on function public.review_member_limit_request(uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 5. The admin screen's one read, and the member roster.
-- ---------------------------------------------------------------------------
-- Opening the screen costs one row: every draft field, the real member count,
-- whether the caller really is the admin, the two tab counts, and the member's
-- own limit request. The members/requests/reports lists stay separate reads,
-- loaded when their tab is opened.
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
  remind_afternoon boolean,
  remind_evening boolean,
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
  limit_requested_at timestamptz
)
language plpgsql
stable
security definer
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
    g.invite_code, g.max_members, g.remind_afternoon, g.remind_evening,
    g.encourage_on, g.bidding_on, g.freeze_on, g.ranking_on,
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
    (select r.status from public.member_limit_requests r
      where r.group_id = g.id and r.requested_by = me
      order by r.created_at desc limit 1),
    (select r.requested_limit from public.member_limit_requests r
      where r.group_id = g.id and r.requested_by = me
      order by r.created_at desc limit 1),
    (select r.created_at from public.member_limit_requests r
      where r.group_id = g.id and r.requested_by = me
      order by r.created_at desc limit 1)
  from public.groups g
  where g.id = p_group;
end;
$fn$;

-- The roster the Members tab renders: role, ban state, join date and streak.
-- A non-admin does not see banned rows (they are the moderator's business).
create or replace function public.group_members_list(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  is_banned boolean,
  joined_at timestamptz,
  personal_streak integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  admin boolean;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  admin := public.is_group_admin(p_group);

  return query
  select m.user_id, p.display_name, p.avatar_url, m.role, m.is_banned,
         m.joined_at, m.personal_streak, m.user_id = auth.uid()
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  where m.group_id = p_group
    and (admin or not m.is_banned)
  order by (m.role = 'admin') desc, m.is_banned, m.joined_at asc;
end;
$fn$;

revoke all on function public.group_admin_overview(uuid) from public, anon;
revoke all on function public.group_members_list(uuid) from public, anon;
grant execute on function public.group_admin_overview(uuid) to authenticated;
grant execute on function public.group_members_list(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Support: one-way replies, not a chat.
-- ---------------------------------------------------------------------------
-- A ticket belongs to one member (the group admin who wrote it) and one group.
-- The platform admin replies; the member reads. There is deliberately no
-- member→ticket second message path: continuing the conversation leaves the
-- app (WhatsApp/Telegram), which is the product decision.
create table if not exists public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  group_id uuid references public.groups(id) on delete set null,
  subject text not null check (char_length(subject) between 3 and 120),
  body text not null check (char_length(body) between 3 and 2000),
  status text not null default 'open'
    check (status in ('open', 'closed')),
  created_at timestamptz not null default now(),
  last_reply_at timestamptz
);

create table if not exists public.support_replies (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  admin_id uuid references public.profiles(id) on delete set null,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);

-- The member's list: own tickets, newest activity first.
create index if not exists support_tickets_owner_idx
  on public.support_tickets (user_id, created_at desc);
-- The detail read and the unread count both go through the ticket.
create index if not exists support_replies_ticket_idx
  on public.support_replies (ticket_id, created_at);
-- The app admin's queue.
create index if not exists support_tickets_status_idx
  on public.support_tickets (status, created_at);

alter table public.support_tickets enable row level security;
alter table public.support_replies enable row level security;
revoke all on table public.support_tickets from public, anon, authenticated;
revoke all on table public.support_replies from public, anon, authenticated;

comment on table public.support_tickets is
  'One-way support: a member asks, the app admin replies (support_replies). '
  'There is no in-app follow-up from the member; they continue on '
  'WhatsApp/Telegram. Read only through the support_* functions.';

-- The member opens a ticket. A group admin may attach their group (the
-- escalation path); the group is validated so nobody can attach a stranger's.
create or replace function public.create_support_ticket(
  p_group uuid,
  p_subject text,
  p_body text
)
returns public.support_tickets
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  subject text := nullif(btrim(coalesce(p_subject, '')), '');
  body text := nullif(btrim(coalesce(p_body, '')), '');
  made public.support_tickets;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if subject is null or char_length(subject) < 3 then
    raise exception 'subject_required' using errcode = '22023';
  end if;
  if body is null or char_length(body) < 3 then
    raise exception 'body_required' using errcode = '22023';
  end if;
  if char_length(subject) > 120 or char_length(body) > 2000 then
    raise exception 'message_too_long' using errcode = '22023';
  end if;
  if p_group is not null and not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  insert into public.support_tickets (user_id, group_id, subject, body)
  values (me, p_group, subject, body)
  returning * into made;

  return made;
end;
$fn$;

-- The Support tab's list: the caller's own tickets, with the last reply's
-- preview and whether it is unread. One small read per tab open.
create or replace function public.my_support_tickets(p_limit integer default 30)
returns table (
  id uuid,
  group_id uuid,
  subject text,
  status text,
  created_at timestamptz,
  last_activity_at timestamptz,
  last_reply_preview text,
  has_reply boolean,
  unread boolean
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    t.id,
    t.group_id,
    t.subject,
    t.status,
    t.created_at,
    coalesce(t.last_reply_at, t.created_at),
    (select left(r.body, 140) from public.support_replies r
      where r.ticket_id = t.id order by r.created_at desc limit 1),
    exists (select 1 from public.support_replies r where r.ticket_id = t.id),
    exists (select 1 from public.support_replies r
      where r.ticket_id = t.id and r.read_at is null)
  from public.support_tickets t
  where t.user_id = (select auth.uid())
  order by coalesce(t.last_reply_at, t.created_at) desc, t.id desc
  limit least(greatest(coalesce(p_limit, 30), 1), 100);
$fn$;

-- One ticket with its replies, as one jsonb document: opening a card costs one
-- call, not two.
create or replace function public.support_ticket(p_ticket uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  t public.support_tickets;
  doc jsonb;
begin
  select * into t
  from public.support_tickets
  where id = p_ticket
    and (user_id = auth.uid() or public.is_app_admin());
  if t.id is null then
    raise exception 'not_found' using errcode = 'P0001';
  end if;

  select jsonb_build_object(
    'ticket', jsonb_build_object(
      'id', t.id, 'group_id', t.group_id, 'subject', t.subject,
      'body', t.body, 'status', t.status, 'created_at', t.created_at
    ),
    'replies', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', r.id, 'body', r.body, 'created_at', r.created_at,
        'read', r.read_at is not null
      ) order by r.created_at asc)
      from public.support_replies r where r.ticket_id = t.id
    ), '[]'::jsonb)
  ) into doc;

  return doc;
end;
$fn$;

-- Opening a ticket is reading it: the member's own unread replies are marked
-- read here, which is what makes the tab badge clear for real.
create or replace function public.mark_support_read(p_ticket uuid)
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
  if not exists (
    select 1 from public.support_tickets t
    where t.id = p_ticket and t.user_id = me
  ) then
    raise exception 'not_found' using errcode = 'P0001';
  end if;

  update public.support_replies r
    set read_at = now()
    where r.ticket_id = p_ticket and r.read_at is null;
  get diagnostics marked = row_count;
  return marked;
end;
$fn$;

create or replace function public.my_unread_support_count()
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select count(*)::int
  from public.support_replies r
  join public.support_tickets t on t.id = r.ticket_id
  where t.user_id = (select auth.uid())
    and r.read_at is null;
$fn$;

-- The app admin's side of support: the queue (with the ticket body, so one
-- call is enough to answer) and the reply write. The app admin is
-- `profiles.is_app_admin = true`; there is no member-side reply path at all.
create or replace function public.admin_support_tickets(
  p_status text default 'open'
)
returns table (
  id uuid,
  group_id uuid,
  group_name text,
  requester_name text,
  subject text,
  body text,
  status text,
  created_at timestamptz,
  replies integer
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_app_admin() then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;

  return query
  select t.id, t.group_id, g.name, p.display_name, t.subject, t.body,
         t.status, t.created_at,
         (select count(*)::int from public.support_replies r
           where r.ticket_id = t.id)
  from public.support_tickets t
  join public.profiles p on p.id = t.user_id
  left join public.groups g on g.id = t.group_id
  where p_status is null or t.status = p_status
  order by t.created_at asc
  limit 100;
end;
$fn$;

create or replace function public.admin_reply_support_ticket(
  p_ticket uuid,
  p_body text
)
returns public.support_replies
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  body text := nullif(btrim(coalesce(p_body, '')), '');
  made public.support_replies;
begin
  if not public.is_app_admin() then
    raise exception 'not_app_admin' using errcode = '42501';
  end if;
  if body is null then
    raise exception 'body_required' using errcode = '22023';
  end if;
  if char_length(body) > 2000 then
    raise exception 'message_too_long' using errcode = '22023';
  end if;
  if not exists (select 1 from public.support_tickets t where t.id = p_ticket) then
    raise exception 'not_found' using errcode = 'P0001';
  end if;

  insert into public.support_replies (ticket_id, admin_id, body)
  values (p_ticket, me, body)
  returning * into made;

  update public.support_tickets
    set last_reply_at = now()
    where id = p_ticket;

  return made;
end;
$fn$;

revoke all on function public.create_support_ticket(uuid, text, text)
  from public, anon;
revoke all on function public.my_support_tickets(integer) from public, anon;
revoke all on function public.support_ticket(uuid) from public, anon;
revoke all on function public.mark_support_read(uuid) from public, anon;
revoke all on function public.my_unread_support_count() from public, anon;
revoke all on function public.admin_support_tickets(text) from public, anon;
revoke all on function public.admin_reply_support_ticket(uuid, text)
  from public, anon;
grant execute on function public.create_support_ticket(uuid, text, text)
  to authenticated;
grant execute on function public.my_support_tickets(integer) to authenticated;
grant execute on function public.support_ticket(uuid) to authenticated;
grant execute on function public.mark_support_read(uuid) to authenticated;
grant execute on function public.my_unread_support_count() to authenticated;
grant execute on function public.admin_support_tickets(text) to authenticated;
grant execute on function public.admin_reply_support_ticket(uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Support is bounded like every other growing table.
-- ---------------------------------------------------------------------------
-- Closed tickets older than 180 days, or anything untouched for a year, pruned
-- in bounded batches by the nightly job that already exists. No new cron.
create or replace function public.prune_support(p_limit integer default 200)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  gone integer;
begin
  with victims as (
    select t.id
    from public.support_tickets t
    where (t.status = 'closed' and t.created_at < now() - interval '180 days')
       or t.created_at < now() - interval '365 days'
    order by t.created_at
    limit least(greatest(coalesce(p_limit, 200), 1), 1000)
  )
  delete from public.support_tickets t
  using victims v
  where t.id = v.id;
  get diagnostics gone = row_count;
  return gone;
end;
$fn$;

revoke all on function public.prune_support(integer) from public, anon, authenticated;

-- The existing nightly prune job runs both prunes, through one wrapper: no new
-- schedule is added, and pg_cron still has a single statement to execute.
create or replace function public.prune_nightly()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  perform public.prune_group_events(180, 5000);
  perform public.prune_support(200);
end;
$fn$;

revoke all on function public.prune_nightly() from public, anon, authenticated;

select cron.schedule(
  'khatwa_prune_group_events',
  '20 21 * * *',
  'select public.prune_nightly()'
);