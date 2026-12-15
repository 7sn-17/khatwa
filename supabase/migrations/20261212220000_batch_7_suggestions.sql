-- Batch 7 — «رأيك مسموع»: a public board of suggestions.
--
-- A signed-in member proposes, everyone likes, and the app admin moves a
-- suggestion between «قيد التنفيذ» and «تم تنفيذها» — or deletes it, with an
-- undo. Two tables carry the whole feature:
--
--   * `suggestions` — the text, its category, its state, and a **counter** of
--     likes. Deliberately absent: any sender column. A suggestion is not tied
--     to the member who wrote it, so "your suggestion" cannot exist, there is
--     no author to give a delete button to, and no read path — not even the app
--     admin's — can name a sender. `created_at` / `completed_at` exist for
--     ordering only and are never returned for display;
--   * `suggestion_likes` — who liked what, so one member cannot like twice
--     (likes do know their member; only the *sender* is unknown). The read
--     reports the counter and the caller's own `liked_by_me`, never another
--     member's row. The counter is moved by a trigger, never by the app.
--
-- Both tables are revoked from `anon` / `authenticated` and reached only
-- through the RPCs below, so the **server** is what refuses a member who is not
-- the app admin — hiding the panel is convenience, not the guard.
--
-- Anti-abuse (§17.2) stores no identity either: a creation counter keyed by
-- `md5(member || Damascus day)` and pruned daily, so yesterday's key can never
-- be matched to today's and no row names a person.

-- ---------------------------------------------------------------------------
-- 1. The two tables
-- ---------------------------------------------------------------------------
create table public.suggestions (
  id uuid primary key default gen_random_uuid(),
  title text not null
    check (char_length(btrim(title)) between 8 and 60),
  body text not null default ''
    check (char_length(body) <= 300),
  category text not null
    check (category in ('new_feature', 'improvement', 'problem', 'other')),
  status text not null default 'open'
    check (status in ('open', 'in_progress', 'done')),
  -- The like counter: denormalised on purpose, so the board never recounts a
  -- join on every read (free tier, §15).
  likes_count integer not null default 0
    check (likes_count >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- Ordering only ("newest first" inside «تم تنفيذها»). Never displayed.
  completed_at timestamptz,
  -- Soft delete: the admin's undo needs the row, and the reads filter it out.
  deleted_at timestamptz,
  deleted_by uuid references auth.users(id) on delete set null
);

-- The four reads the board makes, each a partial index so Postgres never
-- touches the other groups' rows.
create index suggestions_active_likes_idx
  on public.suggestions (likes_count desc, created_at desc)
  where deleted_at is null and status <> 'done';

create index suggestions_active_new_idx
  on public.suggestions (created_at desc)
  where deleted_at is null and status <> 'done';

create index suggestions_done_idx
  on public.suggestions (completed_at desc, created_at desc)
  where deleted_at is null and status = 'done';

create table public.suggestion_likes (
  suggestion_id uuid not null
    references public.suggestions(id) on delete cascade,
  user_id uuid not null
    references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  -- A member likes a suggestion at most once: the key is the rule.
  primary key (suggestion_id, user_id)
);

-- `user_id` cascades from `auth.users`, so deleting one member must not
-- seq-scan the likes table. Indexed here, with the table, because the
-- pre-launch index migration predates this one in filename order.
create index suggestion_likes_user_idx
  on public.suggestion_likes (user_id);

-- The creation counter (§17.2). No member column: the key is a daily hash, so
-- the table cannot name a sender and an old key is meaningless.
create table public.suggestion_sends (
  sender_key text not null,
  sent_at timestamptz not null default now()
);

create index suggestion_sends_key_idx
  on public.suggestion_sends (sender_key, sent_at desc);

alter table public.suggestions enable row level security;
alter table public.suggestion_likes enable row level security;
alter table public.suggestion_sends enable row level security;

revoke all on table public.suggestions from public, anon, authenticated;
revoke all on table public.suggestion_likes from public, anon, authenticated;
revoke all on table public.suggestion_sends from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. The like counter moves with the row, atomically
-- ---------------------------------------------------------------------------
create or replace function public.suggestion_like_counter()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if tg_op = 'INSERT' then
    update public.suggestions
      set likes_count = likes_count + 1
      where id = new.suggestion_id;
    return new;
  end if;
  -- A like is only ever removed by the member who made it, so the counter
  -- cannot go under zero; `greatest` is a belt for a hand-run delete.
  update public.suggestions
    set likes_count = greatest(likes_count - 1, 0)
    where id = old.suggestion_id;
  return old;
end;
$fn$;

create trigger suggestion_likes_after_insert
  after insert on public.suggestion_likes
  for each row execute function public.suggestion_like_counter();

create trigger suggestion_likes_after_delete
  after delete on public.suggestion_likes
  for each row execute function public.suggestion_like_counter();

-- ---------------------------------------------------------------------------
-- 3. The one shape a client ever sees
-- ---------------------------------------------------------------------------
-- No author, no avatar, no date: the fields simply do not exist in the shape,
-- so no read path (and no app admin panel) can leak one.
create or replace function public.suggestion_public_row(
  p_id uuid,
  p_me uuid
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $fn$
  select jsonb_build_object(
    'id', s.id,
    'title', s.title,
    'body', s.body,
    'category', s.category,
    'status', s.status,
    'likes_count', s.likes_count,
    'liked_by_me', exists (
      select 1
      from public.suggestion_likes l
      where l.suggestion_id = s.id and l.user_id = p_me
    )
  )
  from public.suggestions s
  where s.id = p_id;
$fn$;

-- ---------------------------------------------------------------------------
-- 4. Reading the board
-- ---------------------------------------------------------------------------
-- One call per screen: the active list (most liked or newest) or the
-- implemented list, paged. The order is decided here, in one place, so two
-- clients can never disagree about what "first place" is.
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
set search_path = ''
as $fn$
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
          -- «تم تنفيذها»: newest completion first, then newest creation. The
          -- two other expressions collapse to NULL and do not reorder it.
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
$fn$;

-- The three headline numbers of the top card. "Active" is everything not
-- implemented — in-progress included — which is exactly what the bar's
-- counter means too.
create or replace function public.get_suggestion_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  result jsonb;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'active', count(*) filter (where s.status <> 'done'),
    'in_progress', count(*) filter (where s.status = 'in_progress'),
    'done', count(*) filter (where s.status = 'done')
  )
  into result
  from public.suggestions s
  where s.deleted_at is null;

  return result;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 5. Sending a suggestion
-- ---------------------------------------------------------------------------
-- The member is signed in (the caller checks that), the text is validated here
-- as well as in the app, and — the point of the feature — **no sender is
-- written**. The rate limit is a per-member daily count kept under a hash of
-- the member and the Damascus day, so the counter cannot be read back as a
-- person and yesterday's rows can never be matched to today's.
create or replace function public.create_suggestion(
  p_title text,
  p_body text default '',
  p_category text default 'new_feature'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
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

  -- The counter, pruned in the same breath so it stays a bounded few rows.
  delete from public.suggestion_sends where sent_at < now() - interval '1 day';
  key := md5(me::text || today::text);
  select count(*) into recent
  from public.suggestion_sends
  where sender_key = key;

  if recent >= 10 then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;

  insert into public.suggestion_sends (sender_key) values (key);

  insert into public.suggestions (title, body, category)
  values (clean_title, clean_body, p_category)
  returning id into new_id;

  return public.suggestion_public_row(new_id, me);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 6. Liking
-- ---------------------------------------------------------------------------
-- One row per member per suggestion: the second tap removes it. The count comes
-- back in the returned shape, so the screen replaces its optimistic copy with
-- the server's own number.
create or replace function public.toggle_suggestion_like(p_suggestion uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.suggestions s
    where s.id = p_suggestion and s.deleted_at is null
  ) then
    raise exception 'suggestion_not_found' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.suggestion_likes l
    where l.suggestion_id = p_suggestion and l.user_id = me
  ) then
    delete from public.suggestion_likes
    where suggestion_id = p_suggestion and user_id = me;
  else
    insert into public.suggestion_likes (suggestion_id, user_id)
    values (p_suggestion, me)
    on conflict do nothing;
  end if;

  return public.suggestion_public_row(p_suggestion, me);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 7. The app admin's hand
-- ---------------------------------------------------------------------------
-- Every one of these opens with the `forbidden` guard, so a member who is not
-- the app admin is refused by the server even if a request is sent by hand.
create or replace function public.admin_set_suggestion_status(
  p_suggestion uuid,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('open', 'in_progress', 'done') then
    raise exception 'invalid_status' using errcode = 'P0001';
  end if;

  update public.suggestions s
    set status = p_status,
        -- Completing records the moment (for «تم تنفيذها» order only); leaving
        -- «تم تنفيذها» clears it, so re-opening is honest.
        completed_at = case when p_status = 'done' then now() else null end,
        updated_at = now()
    where s.id = p_suggestion and s.deleted_at is null;

  if not found then
    raise exception 'suggestion_not_found' using errcode = 'P0001';
  end if;

  return public.suggestion_public_row(p_suggestion, me);
end;
$fn$;

create or replace function public.admin_delete_suggestion(p_suggestion uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  -- Soft: the undo needs the row, its state and its likes, and the reads filter
  -- `deleted_at` out, so it disappears from the board at once.
  update public.suggestions s
    set deleted_at = now(), deleted_by = me, updated_at = now()
    where s.id = p_suggestion and s.deleted_at is null;

  if not found then
    raise exception 'suggestion_not_found' using errcode = 'P0001';
  end if;

  -- The decision is in the insert-only trail before anything else can fail.
  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    'suggestion_deleted',
    p_suggestion,
    jsonb_build_object('reason', 'admin_delete_suggestion')
  );

  return public.suggestion_public_row(p_suggestion, me);
end;
$fn$;

create or replace function public.admin_restore_suggestion(p_suggestion uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  update public.suggestions s
    set deleted_at = null, deleted_by = null, updated_at = now()
    where s.id = p_suggestion and s.deleted_at is not null;

  if not found then
    raise exception 'suggestion_not_found' using errcode = 'P0001';
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    'suggestion_restored',
    p_suggestion,
    jsonb_build_object('reason', 'admin_restore_suggestion')
  );

  return public.suggestion_public_row(p_suggestion, me);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 8. The trail's vocabulary gains the two moderation decisions
-- ---------------------------------------------------------------------------
alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action in (
    'limit_approved', 'limit_rejected',
    'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned',
    'broadcast', 'warning_sent', 'user_deleted',
    'suggestion_deleted', 'suggestion_restored'
  ));

-- ---------------------------------------------------------------------------
-- 9. Only the RPCs are reachable
-- ---------------------------------------------------------------------------
revoke all on function public.suggestion_like_counter() from public, anon, authenticated;
revoke all on function public.suggestion_public_row(uuid, uuid) from public, anon, authenticated;

revoke all on function public.list_suggestions(text, text, integer, integer) from public, anon;
revoke all on function public.get_suggestion_stats() from public, anon;
revoke all on function public.create_suggestion(text, text, text) from public, anon;
revoke all on function public.toggle_suggestion_like(uuid) from public, anon;
revoke all on function public.admin_set_suggestion_status(uuid, text) from public, anon;
revoke all on function public.admin_delete_suggestion(uuid) from public, anon;
revoke all on function public.admin_restore_suggestion(uuid) from public, anon;

grant execute on function public.list_suggestions(text, text, integer, integer) to authenticated;
grant execute on function public.get_suggestion_stats() to authenticated;
grant execute on function public.create_suggestion(text, text, text) to authenticated;
grant execute on function public.toggle_suggestion_like(uuid) to authenticated;
grant execute on function public.admin_set_suggestion_status(uuid, text) to authenticated;
grant execute on function public.admin_delete_suggestion(uuid) to authenticated;
grant execute on function public.admin_restore_suggestion(uuid) to authenticated;

comment on table public.suggestions is
  $c$
One public suggestion. It carries no sender column at all: the feature has no
author, so no read path — including the app admin's — can name one, and there is
no "your suggestion" to delete. `created_at` and `completed_at` exist for
ordering only and are never returned for display.
$c$;

comment on function public.create_suggestion(text, text, text) is
  $c$
Creates a suggestion for the signed-in member and stores no sender with it. The
text, the category and the lengths are validated here as well as in the app, and
at most ten are accepted per member per Damascus day, counted under a hash of
the member and the day so no row names a person.
$c$;

comment on function public.list_suggestions(text, text, integer, integer) is
  $c$
One page of the board in the one public shape. `p_scope` is `active` (everything
not implemented) or `done`; `p_sort` is `likes` (most liked first, newest on a
tie) or `newest`, and it is ignored for `done`, which orders by completion.
$c$;
