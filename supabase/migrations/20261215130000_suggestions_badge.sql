-- The suggestions badge: the number a member has not seen yet (owner,
-- 2026-12-15).
--
-- «رأيك مسموع» has no way of telling anyone it is alive: a suggestion posted by
-- someone else, an answer from the app admin, or an idea moving to «قيد
-- التنفيذ» all happen where the member is not looking. The bell solved the same
-- problem with an unread count; the megaphone gets the same shape.
--
-- Three things make the count honest, and none of them is a per-member row per
-- event:
--
--   1. `suggestions.status_changed_at` — when a suggestion last *moved*. The
--      row itself is not news a second time, so the count reads the greatest of
--      its three moments (created, moved, answered).
--   2. `profiles.suggestions_seen_at` — when the member last opened the board.
--      It is written by `mark_suggestions_seen()` alone: `profiles` is granted
--      column by column, and this column is not in any client grant, so nothing
--      but the function can move it (the same shape as `has_redeemed_invite`).
--   3. One `count(*)` over `suggestions`, which is a small bounded table — a
--      member may post ten a day, and the board is one screen's worth of rows.

-- A. When a suggestion last moved ---------------------------------------------
alter table public.suggestions
  add column if not exists status_changed_at timestamptz;

-- Every existing row moved the moment it was created (or finished).
update public.suggestions
   set status_changed_at = coalesce(completed_at, created_at)
 where status_changed_at is null;

create or replace function public.touch_suggestion_status_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  -- Only a *move* is news. Editing the text (the app does not, but the console
  -- can) must not raise a badge on every member's phone.
  if new.status is distinct from old.status then
    new.status_changed_at := now();
  end if;
  return new;
end;
$function$;

drop trigger if exists suggestions_status_changed on public.suggestions;
create trigger suggestions_status_changed
  before update of status on public.suggestions
  for each row execute function public.touch_suggestion_status_changed();

create index if not exists suggestions_status_changed_idx
  on public.suggestions (status_changed_at desc)
  where deleted_at is null;

comment on column public.suggestions.status_changed_at is
  'When this suggestion last moved between states. News for the badge; null on rows that have never moved since the column existed (backfilled from created_at).';

-- B. When the member last looked ----------------------------------------------
alter table public.profiles
  add column if not exists suggestions_seen_at timestamptz;

comment on column public.profiles.suggestions_seen_at is
  'When this member last opened «رأيك مسموع». Written only by mark_suggestions_seen(): no INSERT or UPDATE grant names the column, so a client cannot move it. Reading one''s own value is allowed — profiles carries a table-level SELECT grant and RLS scopes the row to its owner — and it is that member''s own timestamp.';

-- C. The count ----------------------------------------------------------------
-- One integer, no author, no rows: whatever the badge needs and nothing else.
-- A member's own suggestion is not news to them, and a deleted one is gone.
create or replace function public.suggestions_unseen_count()
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  me uuid := auth.uid();
  seen timestamptz;
  unseen integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select p.suggestions_seen_at into seen
  from public.profiles p
  where p.id = me;

  -- Never looked: everything is news.
  seen := coalesce(seen, 'epoch'::timestamptz);

  select count(*) into unseen
  from public.suggestions s
  where s.deleted_at is null
    and (s.author_id is null or s.author_id <> me)
    and greatest(
          s.created_at,
          coalesce(s.status_changed_at, s.created_at),
          coalesce(s.admin_replied_at, s.created_at)
        ) > seen;

  return unseen;
end;
$function$;

-- D. Marking them seen --------------------------------------------------------
-- Opening the board is the act: the list is in front of the member, so the
-- badge is answered. Returns nothing — the app re-reads the count.
create or replace function public.mark_suggestions_seen()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  update public.profiles
     set suggestions_seen_at = now()
   where id = me;
end;
$function$;

-- E. Grants -------------------------------------------------------------------
revoke all on function public.suggestions_unseen_count() from public;
revoke all on function public.mark_suggestions_seen() from public;
grant execute on function public.suggestions_unseen_count() to authenticated;
grant execute on function public.mark_suggestions_seen() to authenticated;

revoke all on function public.touch_suggestion_status_changed() from public;
