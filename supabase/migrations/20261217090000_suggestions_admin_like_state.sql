-- The app admin's board said "you have not liked this" about every card.
--
-- Found on the owner's device (2026-12-17), and the owner is an app admin, which
-- is the only account the admin read serves:
--
--   * a like worked and the heart stayed red — until the board was re-read,
--     when every heart came back unliked;
--   * tapping one then *removed* the like the member already had, so the number
--     went down instead of up;
--   * the sort chips (and the «الأكثر طلباً» first-place ribbon, which is
--     derived from the list order) did nothing on that board at all.
--
-- Reproduced against production: `admin_list_suggestions` builds its row
-- **without `liked_by_me`**, which both other shapes carry — `list_suggestions`
-- and `suggestion_public_row` (the row every write returns). The app decoded
-- the missing field as `false`, so every card claimed the member had not liked
-- it, and the next tap flipped the server to the opposite of what the member
-- meant. It also has no `p_sort` at all, so «الأكثر طلباً / الأحدث» could not
-- reach the server from an admin's board.
--
-- Two changes:
--
--   1. the admin row is the **public shape plus the author** — which is what
--      "admin shape" has always meant — so it carries `liked_by_me`, and
--      `p_sort` is honoured exactly as `list_suggestions` honours it. The new
--      argument is **appended** with a default, so every existing caller (the
--      shipped app among them, which passes the three old arguments) keeps
--      working, and the superseded three-argument overload is dropped so a call
--      can never be ambiguous between them;
--
--   2. a like can be written as the **state the member means** rather than a
--      flip (`set_suggestion_like`). A flip is destructive whenever the
--      caller's view is stale — that is precisely how one missing read field
--      became a removed like — while saying "I like this" twice changes
--      nothing and pays nothing twice. `toggle_suggestion_like` stays as it is
--      for the builds already in the wild.

-- ---------------------------------------------------------------------------
-- 1. The app admin's read: the same fields, the same order
-- ---------------------------------------------------------------------------
-- The superseded signature has to go, not merely be shadowed: with both
-- present a PostgREST call naming `p_scope`/`p_limit`/`p_offset` would have two
-- candidates to choose from.
drop function if exists public.admin_list_suggestions(text, integer, integer);

create or replace function public.admin_list_suggestions(
  p_scope text default 'active',
  p_limit integer default 30,
  p_offset integer default 0,
  p_sort text default 'likes'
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
  if not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_scope not in ('active', 'done') then
    raise exception 'invalid_scope' using errcode = 'P0001';
  end if;
  if p_sort not in ('likes', 'newest') then
    raise exception 'invalid_sort' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(q.row order by q.ord), '[]'::jsonb)
  into result
  from (
    select
      row_number() over (
        order by
          -- «تم تنفيذها»: newest completion first, then newest creation. The
          -- other expressions collapse to NULL and do not reorder it.
          case when p_scope = 'done' then s.completed_at end desc nulls last,
          -- «الأكثر طلباً»: the same rule the public board orders by, so an
          -- admin's two boards can never disagree about what "first place" is.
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
        -- The member's own like state, exactly as the public read computes it.
        -- Without this the card cannot know, and a tap becomes a coin toss.
        'liked_by_me', exists (
          select 1
          from public.suggestion_likes l
          where l.suggestion_id = s.id and l.user_id = me
        ),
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
            'email', u.email
          )
        end
      ) as row
    from public.suggestions s
    left join public.profiles p on p.id = s.author_id
    left join auth.users u on u.id = s.author_id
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
  ) q;

  return coalesce(result, '[]'::jsonb);
end;
$function$;

revoke all on function public.admin_list_suggestions(text, integer, integer, text)
  from public, anon, authenticated;
grant execute on function public.admin_list_suggestions(text, integer, integer, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 2. A like, written as a state
-- ---------------------------------------------------------------------------
-- «shoot the state, not the difference»: the caller says which side it wants,
-- and the write is idempotent. A row that is already there is left alone —
-- `on conflict do nothing` means the counter trigger never fires twice — and
-- removing a like that is not there is a no-op. The returned row is the public
-- one, so the card settles on the server's own count wherever it lives.
create or replace function public.set_suggestion_like(
  p_suggestion uuid,
  p_liked boolean
)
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

  if p_liked then
    insert into public.suggestion_likes (suggestion_id, user_id)
    values (p_suggestion, me)
    on conflict do nothing;
  else
    delete from public.suggestion_likes
    where suggestion_id = p_suggestion and user_id = me;
  end if;

  return public.suggestion_public_row(p_suggestion, me);
end;
$fn$;

revoke all on function public.set_suggestion_like(uuid, boolean)
  from public, anon;
grant execute on function public.set_suggestion_like(uuid, boolean)
  to authenticated;

comment on function public.set_suggestion_like(uuid, boolean) is
  $c$
Writes the caller's like as the state they mean: `true` adds it, `false` removes
it. Idempotent in both directions — the primary key makes a second "like"
a no-op, and the counter trigger fires only on a real insert — so a card whose
view of the world is stale can no longer turn a tap into its opposite, which is
what `toggle_suggestion_like` did when the admin read forgot `liked_by_me`
(2026-12-17).
$c$;
