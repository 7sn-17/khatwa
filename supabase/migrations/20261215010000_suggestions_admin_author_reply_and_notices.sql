-- «رأيك مسموع»: the author (admins only), the admin's reply, a push to the app
-- admins when a suggestion arrives, and a quiet in-app notice when someone
-- likes one.
--
-- Owner, 2026-12-15. This deliberately revises the original anonymity rule: a
-- suggestion is still shown publicly with no name, but the app admin must be
-- able to see who wrote it (to review, reply and follow up). The author column
-- is never returned by any public RPC — `list_suggestions` and
-- `suggestion_public_row` keep their explicit jsonb shape, and `suggestions`
-- carries no client grants at all, so nothing leaks.
--
-- Two notification kinds are added, both written straight into the existing
-- inbox (`notifications_log`) rather than a second table:
--
--   * `admin_new_suggestion` — pushed to the app admins (never to the author).
--   * `suggestion_like` — in-app only (`push_enabled = false`): no FCM, no
--     second Edge Function call, one row per suggestion per author per day that
--     carries the running like count.

-- A. Columns -----------------------------------------------------------------
alter table public.suggestions
  add column if not exists author_id uuid
    references public.profiles(id) on delete set null,
  add column if not exists admin_reply text,
  add column if not exists admin_replied_at timestamptz,
  add column if not exists admin_replied_by uuid
    references public.profiles(id) on delete set null;

alter table public.suggestions
  drop constraint if exists suggestions_admin_reply_check;
alter table public.suggestions
  add constraint suggestions_admin_reply_check
  check (admin_reply is null or char_length(admin_reply) between 1 and 500);

create index if not exists suggestions_author_idx
  on public.suggestions (author_id)
  where deleted_at is null;

-- B. The new decision names in the insert-only trail --------------------------
alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action = any (array[
    'limit_approved', 'limit_rejected', 'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned', 'broadcast', 'warning_sent',
    'user_deleted', 'suggestion_deleted', 'suggestion_restored',
    'suggestion_replied', 'suggestion_reply_cleared',
    'user_points_reset', 'user_pages_reset'
  ]));

-- C. The public row carries the reply, never the author ----------------------
create or replace function public.suggestion_public_row(p_id uuid, p_me uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  select jsonb_build_object(
    'id', s.id,
    'title', s.title,
    'body', s.body,
    'category', s.category,
    'status', s.status,
    'likes_count', s.likes_count,
    'admin_reply', s.admin_reply,
    'admin_replied_at', s.admin_replied_at,
    'liked_by_me', exists (
      select 1
      from public.suggestion_likes l
      where l.suggestion_id = s.id and l.user_id = p_me
    )
  )
  from public.suggestions s
  where s.id = p_id;
$function$;

create or replace function public.list_suggestions(
  p_sort text default 'likes',
  p_scope text default 'active',
  p_limit integer default 30,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  lim integer := greatest(1, least(coalesce(p_limit, 30), 50));
  off integer := greatest(0, coalesce(p_offset, 0));
  result jsonb;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if p_scope not in ('active', 'done') then
    raise exception 'invalid_scope' using errcode = 'P0001';
  end if;
  if p_sort not in ('likes', 'newest') then
    raise exception 'invalid_sort' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(p.row order by p.ord), '[]'::jsonb)
  into result
  from (
    select
      row_number() over (
        order by
          case when p_scope = 'done' then s.completed_at end desc nulls last,
          case
            when p_scope = 'active' and p_sort = 'likes' then s.likes_count
          end desc nulls last,
          s.created_at desc,
          s.id
      ) as ord,
      jsonb_build_object(
        'id', s.id,
        'title', s.title,
        'body', s.body,
        'category', s.category,
        'status', s.status,
        'likes_count', s.likes_count,
        'admin_reply', s.admin_reply,
        'admin_replied_at', s.admin_replied_at,
        'liked_by_me', exists (
          select 1
          from public.suggestion_likes l
          where l.suggestion_id = s.id and l.user_id = me
        )
      ) as row
    from public.suggestions s
    where s.deleted_at is null
      and case
        when p_scope = 'done' then s.status = 'done'
        else s.status <> 'done'
      end
    order by
      case when p_scope = 'done' then s.completed_at end desc nulls last,
      case
        when p_scope = 'active' and p_sort = 'likes' then s.likes_count
      end desc nulls last,
      s.created_at desc,
      s.id
    limit lim offset off
  ) p;

  return coalesce(result, '[]'::jsonb);
end;
$function$;

-- D. `create_suggestion` records the author, server-side ---------------------
create or replace function public.create_suggestion(
  p_title text,
  p_body text default '',
  p_category text default 'new_feature'
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  clean_title text := btrim(coalesce(p_title, ''));
  clean_body text := btrim(coalesce(p_body, ''));
  today date := (now() at time zone 'Asia/Damascus')::date;
  key text;
  recent integer;
  new_id uuid;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  if char_length(clean_title) < 8 then
    raise exception 'title_too_short' using errcode = 'P0001';
  end if;
  if char_length(clean_title) > 60 then
    raise exception 'title_too_long' using errcode = 'P0001';
  end if;
  if char_length(clean_body) > 300 then
    raise exception 'body_too_long' using errcode = 'P0001';
  end if;
  if p_category is null
    or p_category not in ('new_feature', 'improvement', 'problem', 'other')
  then
    raise exception 'invalid_category' using errcode = 'P0001';
  end if;

  delete from public.suggestion_sends where sent_at < now() - interval '1 day';
  key := md5(me::text || today::text);
  select count(*) into recent
  from public.suggestion_sends
  where sender_key = key;

  if recent >= 10 then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;

  insert into public.suggestion_sends (sender_key) values (key);

  insert into public.suggestions (title, body, category, author_id)
  values (clean_title, clean_body, p_category, me)
  returning id into new_id;

  return public.suggestion_public_row(new_id, me);
end;
$function$;

-- E. The admin's reply -------------------------------------------------------
create or replace function public.admin_reply_suggestion(
  p_suggestion uuid,
  p_reply text
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  clean text;
  before text;
  s public.suggestions;
begin
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- One paragraph, collapsed: a reply is one thing said, not a document.
  clean := nullif(btrim(regexp_replace(
    regexp_replace(coalesce(p_reply, ''), '[[:cntrl:]]+', ' ', 'g'),
    '[[:space:]]+', ' ', 'g'
  )), '');
  if clean is not null and char_length(clean) > 500 then
    raise exception 'reply_too_long' using errcode = '22023';
  end if;

  select * into s
  from public.suggestions
  where id = p_suggestion and deleted_at is null;
  if s.id is null then
    raise exception 'suggestion_not_found' using errcode = 'P0001';
  end if;

  before := s.admin_reply;

  update public.suggestions
    set admin_reply = clean,
        admin_replied_at = case when clean is null then null else now() end,
        admin_replied_by = case when clean is null then null else me end,
        updated_at = now()
    where id = s.id
    returning * into s;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    case when clean is null then 'suggestion_reply_cleared' else 'suggestion_replied' end,
    s.id,
    jsonb_build_object(
      'had_reply', before is not null,
      'length', coalesce(char_length(clean), 0)
    )
  );

  return public.suggestion_public_row(s.id, me)
    || jsonb_build_object(
         'admin_reply', s.admin_reply,
         'admin_replied_at', s.admin_replied_at
       );
end;
$function$;

-- F. The admin's own view, with the author -----------------------------------
create or replace function public.admin_list_suggestions(
  p_scope text default 'active',
  p_limit integer default 30,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  lim integer := greatest(1, least(coalesce(p_limit, 30), 50));
  off integer := greatest(0, coalesce(p_offset, 0));
  result jsonb;
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_scope not in ('active', 'done') then
    raise exception 'invalid_scope' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(q.row order by q.ord), '[]'::jsonb)
  into result
  from (
    select
      row_number() over (
        order by
          case when p_scope = 'done' then s.completed_at end desc nulls last,
          s.created_at desc,
          s.id
      ) as ord,
      jsonb_build_object(
        'id', s.id,
        'title', s.title,
        'body', s.body,
        'category', s.category,
        'status', s.status,
        'likes_count', s.likes_count,
        'created_at', s.created_at,
        'completed_at', s.completed_at,
        'admin_reply', s.admin_reply,
        'admin_replied_at', s.admin_replied_at,
        'author', case
          when s.author_id is null then null
          else jsonb_build_object(
            'id', s.author_id,
            'display_name', p.display_name,
            'avatar_url', p.avatar_url,
            'email', p.email
          )
        end
      ) as row
    from public.suggestions s
    left join public.profiles p on p.id = s.author_id
    where s.deleted_at is null
      and case
        when p_scope = 'done' then s.status = 'done'
        else s.status <> 'done'
      end
    order by
      case when p_scope = 'done' then s.completed_at end desc nulls last,
      s.created_at desc,
      s.id
    limit lim offset off
  ) q;

  return coalesce(result, '[]'::jsonb);
end;
$function$;

-- G. A new suggestion reaches the app admins, never its own author -----------
create or replace function public.suggestions_notify_admins()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  d date := (now() at time zone 'Asia/Damascus')::date;
  excerpt text := left(btrim(coalesce(new.title, '')), 120);
  author_name text;
begin
  if new.deleted_at is not null then
    return new;
  end if;

  if new.author_id is not null then
    select display_name into author_name
    from public.profiles where id = new.author_id;
  end if;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    a.id,
    null,
    'admin_new_suggestion',
    'admin_suggestion:' || new.id::text || ':' || a.id::text,
    d,
    jsonb_build_object(
      'suggestion_id', new.id,
      'excerpt', excerpt,
      'author', coalesce(author_name, '')
    ),
    true
  from public.profiles a
  where a.is_app_admin
    -- An admin's own suggestion does not notify them.
    and (new.author_id is null or a.id <> new.author_id)
  on conflict (dedupe_key) do nothing;

  return new;
end;
$function$;

drop trigger if exists suggestions_notify_admins on public.suggestions;
create trigger suggestions_notify_admins
  after insert on public.suggestions
  for each row execute function public.suggestions_notify_admins();

-- H. A like is a quiet, in-app notice to the author ---------------------------
create or replace function public.suggestion_like_notice()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  author uuid;
  n integer;
  d date := (now() at time zone 'Asia/Damascus')::date;
  key text;
begin
  select s.author_id into author
  from public.suggestions s where s.id = new.suggestion_id;

  -- Nothing to tell: a legacy row with no author, or liking one's own idea.
  if author is null or author = new.user_id then
    return new;
  end if;

  select count(*) into n
  from public.suggestion_likes
  where suggestion_id = new.suggestion_id;

  key := 'suggestion_like:' || new.suggestion_id::text || ':'
         || author::text || ':' || d::text;

  -- In-app only, and already delivered: the row carries its own sentence so the
  -- inbox shows it without the sender and without an FCM push, and the
  -- statement-level poke finds nothing pending to send.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled,
    title, body, status, sent_at
  ) values (
    author,
    null,
    'suggestion_like',
    key,
    d,
    jsonb_build_object(
      'suggestion_id', new.suggestion_id,
      'likes', n
    ),
    false,
    'اقتراحك أعجب أحدهم',
    case
      when n > 1 then n || ' أشخاص أُعجبوا باقتراحك في «رأيك مسموع».'
      else 'أُعجب أحدهم باقتراحك في «رأيك مسموع».'
    end,
    'sent',
    now()
  )
  on conflict (dedupe_key) do update
    set data = excluded.data,
        title = excluded.title,
        body = excluded.body,
        push_enabled = false,
        status = 'sent',
        sent_at = now(),
        read_at = null,
        created_at = now();

  return new;
end;
$function$;

drop trigger if exists suggestion_like_notice on public.suggestion_likes;
create trigger suggestion_like_notice
  after insert on public.suggestion_likes
  for each row execute function public.suggestion_like_notice();

-- I. Grants ------------------------------------------------------------------
revoke all on function public.admin_reply_suggestion(uuid, text) from public;
revoke all on function public.admin_list_suggestions(text, integer, integer)
  from public;
grant execute on function public.admin_reply_suggestion(uuid, text)
  to authenticated;
grant execute on function public.admin_list_suggestions(text, integer, integer)
  to authenticated;
-- J. The inbox accepts the two new kinds --------------------------------------
-- `notifications_log.type` is a CHECK list; a kind that is not on it makes the
-- trigger raise instead of enqueuing, which is how the first live probe found
-- this. `notification_pref_kind` maps both to no switch (always delivered), and
-- `suggestion_like` is written with `push_enabled = false`, so it is in-app only.
alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type = any (array[
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
    'member_limit_request_rejected', 'member_warning', 'group_announcement',
    'app_warning', 'weekly_summary', 'achievement', 'app_announcement',
    'app_broadcast_push', 'group_deleted', 'referral_joined',
    'admin_new_suggestion', 'suggestion_like'
  ]));
