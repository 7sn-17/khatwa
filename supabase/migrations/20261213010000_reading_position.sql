-- One reading position per account, for every way into the reader (owner,
-- 2026-12-13).
--
-- The mushaf is the app's own download and the page the reader was on has always
-- been the *device's* note (`mushaf_last_page_v1` in shared preferences). That is
-- not an account fact: reinstalling, switching phones or signing in again lost
-- it, and two accounts on one phone shared it. This makes it what the owner
-- asked for — one position, held against the authenticated account (the Google
-- identity the app already signs in with), restored wherever the same account
-- signs in.
--
-- **Why a table and not two columns on `profiles`:** the profile row is readable
-- by everyone who shares a group (`profiles_select_self_or_comember`), and a
-- member's reading position is nobody else's business. A private table, revoked
-- from both client roles, keeps it behind the two RPCs below.
--
-- **Why the client's timestamp decides:** the position is a *navigation* fact,
-- and the only thing that orders two navigations is when they happened. The
-- write is accepted only when it is newer than what is kept, so a retry, a
-- replay, or a device that was offline for a day can never move the position
-- backwards — and the answer is the row that won, so the caller can adopt it.

create table public.reading_positions (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  page integer not null check (page between 1 and 604),
  -- When the member last turned to that page, as their device saw it. The
  -- comparison below is the only thing this column is for.
  updated_at timestamptz not null,
  -- When the server last heard about it (diagnostics only, never ordered by).
  synced_at timestamptz not null default now()
);

comment on table public.reading_positions is
  'One per account: the last page the member was actually shown, for «اقرأ الآن» everywhere (wird, mazayada, plain navigation). Private: the two functions below are the only way in.';

alter table public.reading_positions enable row level security;
-- No policies: the reads and writes are the RPCs.
revoke all on public.reading_positions from public, anon, authenticated;

-- The caller's own position, or nothing when they have never turned a page.
create or replace function public.my_reading_position()
returns table (page integer, updated_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $fn$
  select r.page, r.updated_at
  from public.reading_positions r
  where r.user_id = auth.uid();
$fn$;

comment on function public.my_reading_position() is
  'The caller''s saved reading position (page + when they turned to it), or no row when nothing was saved yet.';

revoke all on function public.my_reading_position() from public, anon;
grant execute on function public.my_reading_position() to authenticated;

-- Records one navigation. Kept only when it is newer than what is stored, and
-- the answer is always the stored row — the winner — so the caller can adopt a
-- position its own device had fallen behind on.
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
  at timestamptz := coalesce(p_updated_at, now());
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
  'Saves one navigation (the page and when the device saw it). An older write is ignored, so nothing can move the position backwards, and the answer is the row that won.';

revoke all on function public.set_reading_position(integer, timestamptz) from public, anon;
grant execute on function public.set_reading_position(integer, timestamptz) to authenticated;
