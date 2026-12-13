-- A claimed reading moment can never be in the future (owner, 2026-12-13).
--
-- `set_reading_position` keeps a navigation only when it is newer than what is
-- stored. That rule needs the claimed moments to be comparable, and a device
-- whose clock runs fast would otherwise claim the future and block every other
-- device until that moment arrived. The claimed moment is capped at the server's
-- own `now()`:
--
--   * a fast device cannot jump ahead, so the ordering stays meaningful;
--   * a device that is merely *behind* still loses to a stored position it has
--     not caught up with — which is the rule the owner asked for;
--   * and a real navigation arriving after a capped claim still wins, so the
--     ordering self-heals rather than sticking.
--
-- One expression in one function; the table, the RPC shape and the grants are
-- untouched.

create or replace function public.set_reading_position(
  p_page integer,
  p_updated_at timestamptz default null
)
returns table (page integer, updated_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  at timestamptz := least(coalesce(p_updated_at, now()), now());
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  insert into public.reading_positions (user_id, page, updated_at, synced_at)
  values (
    me,
    least(greatest(coalesce(p_page, 1), 1), 604),
    at,
    now()
  )
  on conflict (user_id) do update
    set page = excluded.page,
        updated_at = excluded.updated_at,
        synced_at = now()
    where public.reading_positions.updated_at < excluded.updated_at;

  return query
  select r.page, r.updated_at
  from public.reading_positions r
  where r.user_id = me;
end;
$fn$;

comment on function public.set_reading_position(integer, timestamptz) is
  'Saves one navigation (the page and when the device saw it, capped at the server''s now so a fast clock cannot claim the future). An older write is ignored, so nothing can move the position backwards, and the answer is the row that won.';

revoke all on function public.set_reading_position(integer, timestamptz) from public, anon;
grant execute on function public.set_reading_position(integer, timestamptz) to authenticated;
