-- The app admin's own suggestion list — fixed so it can actually run.
--
-- Found on the owner's device (2026-12-16): «رأيك مسموع» answered «تعذّر تحميل
-- الاقتراحات». Reproduced against production: this function selects `p.email`
-- from `profiles`, which has no such column — the email lives in
-- `auth.users`. It has therefore **never** run: the author was never shown
-- (the app quietly fell back to the public list) and, once the board began
-- reading it as an app admin, the whole board failed.
--
-- The fix is the source of one field: the email comes from `auth.users`, joined
-- on the same id. Everything else is the function exactly as it shipped.
-- `security definer` already runs as the owner, which is what makes
-- `auth.users` reachable here.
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
      s.created_at desc,
      s.id
    limit lim offset off
  ) q;

  return coalesce(result, '[]'::jsonb);
end;
$function$;

revoke all on function public.admin_list_suggestions(text, integer, integer)
  from public;
grant execute on function public.admin_list_suggestions(text, integer, integer)
  to authenticated;
