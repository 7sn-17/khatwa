-- Group look consistency: the discovery list must carry the same identity
-- columns the group row already has, so one group renders identically in
-- Discover, the Today chooser and My Groups.
--
-- `public_groups_list` RETURNS TABLE, and CREATE OR REPLACE cannot change a
-- function's return type, so the function is replaced. The signature
-- (int, int) is unchanged, so the app's call site and grant do not change
-- shape; the three new columns are appended and older clients ignore them.

drop function if exists public.public_groups_list(int, int);

create function public.public_groups_list(
  p_limit int default 30,
  p_offset int default 0
)
returns table (
  id uuid,
  name text,
  pages_per_day int,
  member_count int,
  admin_name text,
  admin_avatar_url text,
  created_at timestamptz,
  is_member boolean,
  is_full boolean,
  cover int,
  icon_name text,
  picture_url text
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    g.id,
    g.name,
    g.pages_per_day,
    (select count(*) from public.group_members m
      where m.group_id = g.id and not m.is_banned)::int,
    p.display_name,
    p.avatar_url,
    g.created_at,
    exists (
      select 1 from public.group_members m
      where m.group_id = g.id and m.user_id = (select auth.uid())
        and not m.is_banned
    ),
    (select count(*) from public.group_members m
      where m.group_id = g.id and not m.is_banned) >= g.max_members,
    g.cover,
    g.icon_name,
    g.picture_url
  from public.groups g
  left join public.profiles p on p.id = g.admin_id
  where g.status = 'active'
    and g.type = 'public'
    and not exists (
      select 1 from public.group_members m
      where m.group_id = g.id and m.user_id = (select auth.uid())
        and m.is_banned
    )
  order by g.created_at desc, g.id
  limit least(greatest(coalesce(p_limit, 30), 1), 50)
  offset greatest(coalesce(p_offset, 0), 0);
$fn$;

revoke all on function public.public_groups_list(int, int) from public, anon;
grant execute on function public.public_groups_list(int, int) to authenticated;