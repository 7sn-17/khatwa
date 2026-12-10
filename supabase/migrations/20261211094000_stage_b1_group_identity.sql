-- Stage B.1 — the group's own look (icon, cover, picture).
--
-- The Create Group screen already lets the admin pick an icon, a gradient
-- cover and a picture, but until now none of it survived the next server read:
-- `groups` had no columns for them and the app re-derived everything from the
-- group id. These three columns make the choice real.
--
-- All three are nullable on purpose: a group created before this migration has
-- no stored look, and the app keeps its id-derived fallback for exactly that
-- case (`uiGroup`). Null therefore means "not chosen yet", never a made-up
-- default.

alter table public.groups
  add column if not exists icon_name text,
  add column if not exists cover integer,
  add column if not exists picture_url text;

-- Honest bounds. The icon is one of the app's named icons, a short identifier:
-- 40 characters leaves plenty of room and still refuses a wall of text. The
-- cover is an index into the app's cover palette (`_groupCovers`, 8 entries
-- today); the ceiling allows that many with headroom so a slightly larger
-- palette never needs a migration, while a value far out of range is refused.
-- The picture is an ImageKit URL: bounded in length and, when present, HTTPS.
alter table public.groups
  drop constraint if exists groups_icon_name_check;
alter table public.groups
  add constraint groups_icon_name_check
    check (icon_name is null or char_length(icon_name) <= 40);

alter table public.groups
  drop constraint if exists groups_cover_check;
alter table public.groups
  add constraint groups_cover_check
    check (cover is null or cover between 0 and 15);

alter table public.groups
  drop constraint if exists groups_picture_url_check;
alter table public.groups
  add constraint groups_picture_url_check
    check (
      picture_url is null
      or (char_length(picture_url) <= 500 and picture_url like 'https://%')
    );

comment on column public.groups.icon_name is
  'The admin''s chosen group icon (a name the app maps to a glyph). Null: the '
  'app keeps the id-derived icon so pre-migration groups look unchanged.';
comment on column public.groups.cover is
  'The admin''s chosen cover: an index into the app''s cover palette. Null: the '
  'app keeps the id-derived gradient.';
comment on column public.groups.picture_url is
  'The admin''s chosen group picture (an ImageKit HTTPS URL), or null when none '
  'was chosen and the icon/cover is shown instead.';

-- `update_group` is the admin screen's one save. The three identity columns are
-- appended so a save can also carry the group's look, each meaning "leave
-- unchanged" when null — exactly like every other argument. The signature
-- changes, so the old overload is dropped first: two same-named overloads would
-- make the PostgREST RPC ambiguous.
drop function if exists public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  boolean, boolean
);

create function public.update_group(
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
        remind_afternoon = coalesce(p_remind_afternoon, g.remind_afternoon),
        remind_evening = coalesce(p_remind_evening, g.remind_evening),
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

-- The project's default is a closed function surface; the new signature is
-- granted explicitly and never to `anon`.
revoke all on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  boolean, boolean, text, integer, text
) from public, anon;

grant execute on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  boolean, boolean, text, integer, text
) to authenticated;
