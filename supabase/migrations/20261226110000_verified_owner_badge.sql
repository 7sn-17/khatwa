-- Verified owner badge (owner, 2026-12-26): the app owner's account carries a
-- silver verification badge beside their name everywhere in the app. The flag
-- is server-owned, protected like `is_app_admin`, and assigned from the
-- owner's Google email; one tiny authenticated RPC tells the client which
-- member id is verified so screens never hardcode an id or email.

alter table public.profiles
  add column if not exists is_verified_owner boolean not null default false;

create or replace function public.protect_verified_owner_flag()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $fn$
begin
  if tg_op = 'INSERT' then
    if new.is_verified_owner
       and current_user not in ('postgres', 'supabase_admin', 'service_role') then
      raise exception 'is_verified_owner_protected' using errcode = '42501';
    end if;
  elsif new.is_verified_owner is distinct from old.is_verified_owner
        and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'is_verified_owner_protected' using errcode = '42501';
  end if;
  return new;
end;
$fn$;

revoke all on function public.protect_verified_owner_flag()
  from public, anon, authenticated;

drop trigger if exists profiles_protect_verified_owner on public.profiles;
create trigger profiles_protect_verified_owner
  before insert or update on public.profiles
  for each row execute function public.protect_verified_owner_flag();

-- Keep new sign-ups assigned correctly too; existing owner profile is marked
-- by the update below.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.profiles (
    id, display_name, avatar_url, is_verified_owner
  )
  values (
    new.id,
    coalesce(
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      nullif(new.raw_user_meta_data ->> 'name', ''),
      split_part(coalesce(new.email, ''), '@', 1),
      ''
    ),
    coalesce(
      nullif(new.raw_user_meta_data ->> 'avatar_url', ''),
      nullif(new.raw_user_meta_data ->> 'picture', '')
    ),
    lower(coalesce(new.email, '')) = 'hasantaha5689@gmail.com'
  )
  on conflict (id) do nothing;
  return new;
end;
$fn$;

update public.profiles p
set is_verified_owner = true
from auth.users u
where u.id = p.id
  and lower(coalesce(u.email, '')) = 'hasantaha5689@gmail.com';

create or replace function public.verified_owner()
returns table (
  user_id uuid,
  display_name text,
  avatar_url text
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select p.id, p.display_name, p.avatar_url
  from public.profiles p
  where p.is_verified_owner
  order by p.created_at, p.id
  limit 1;
$fn$;

revoke all on function public.verified_owner() from public, anon;
grant execute on function public.verified_owner() to authenticated;
