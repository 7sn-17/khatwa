-- Phase 1.1 — Row Level Security (PRD §15.5).
-- Rule: a user sees only the groups they belong to and cannot write about others.

-- Helper functions are SECURITY DEFINER so policies can look at membership
-- without recursing into group_members' own RLS.
create or replace function public.is_group_member(gid uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid and m.user_id = (select auth.uid())
  );
$fn$;

create or replace function public.is_group_admin(gid uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid and m.user_id = (select auth.uid()) and m.role = 'admin'
  );
$fn$;

create or replace function public.shares_group_with(other uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select exists (
    select 1
    from public.group_members me
    join public.group_members them on them.group_id = me.group_id
    where me.user_id = (select auth.uid()) and them.user_id = other
  );
$fn$;

create or replace function public.can_see_assignment(aid uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select exists (
    select 1 from public.daily_assignments a
    where a.id = aid and public.is_group_member(a.group_id)
  );
$fn$;

revoke all on function public.is_group_member(uuid) from public;
revoke all on function public.is_group_admin(uuid) from public;
revoke all on function public.shares_group_with(uuid) from public;
revoke all on function public.can_see_assignment(uuid) from public;
grant execute on function public.is_group_member(uuid) to authenticated;
grant execute on function public.is_group_admin(uuid) to authenticated;
grant execute on function public.shares_group_with(uuid) to authenticated;
grant execute on function public.can_see_assignment(uuid) to authenticated;

alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.daily_assignments enable row level security;
alter table public.completions enable row level security;
alter table public.streaks enable row level security;
alter table public.daily_stats enable row level security;

-- profiles --------------------------------------------------------------------
create policy profiles_select_self_or_comember on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or public.shares_group_with(id));

create policy profiles_insert_self on public.profiles
  for insert to authenticated
  with check (id = (select auth.uid()));

create policy profiles_update_self on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- groups ----------------------------------------------------------------------
-- Creation (and, later, joining) go through SECURITY DEFINER RPCs, so there is
-- deliberately no INSERT policy here.
create policy groups_select_member on public.groups
  for select to authenticated
  using (public.is_group_member(id));

create policy groups_update_admin on public.groups
  for update to authenticated
  using (public.is_group_admin(id))
  with check (public.is_group_admin(id));

create policy groups_delete_admin on public.groups
  for delete to authenticated
  using (public.is_group_admin(id));

-- group_members ---------------------------------------------------------------
-- Insert/leave go through SECURITY DEFINER RPCs (Phase 1.2), so no INSERT policy.
create policy group_members_select_member on public.group_members
  for select to authenticated
  using (public.is_group_member(group_id));

create policy group_members_update_admin on public.group_members
  for update to authenticated
  using (public.is_group_admin(group_id))
  with check (public.is_group_admin(group_id));

create policy group_members_delete_admin on public.group_members
  for delete to authenticated
  using (public.is_group_admin(group_id));

-- daily_assignments -----------------------------------------------------------
-- Written only by the scheduled jobs / SECURITY DEFINER functions.
create policy daily_assignments_select_member on public.daily_assignments
  for select to authenticated
  using (public.is_group_member(group_id));

-- completions -----------------------------------------------------------------
create policy completions_select_visible on public.completions
  for select to authenticated
  using (user_id = (select auth.uid()) or public.can_see_assignment(assignment_id));

create policy completions_insert_own on public.completions
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy completions_delete_own on public.completions
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- streaks ---------------------------------------------------------------------
create policy streaks_select_member on public.streaks
  for select to authenticated
  using (public.is_group_member(group_id));

-- daily_stats -----------------------------------------------------------------
-- No policies: service_role only (aggregate internal data).

-- Table privileges (RLS still applies on top).
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.groups to authenticated;
grant select, insert, update, delete on public.group_members to authenticated;
grant select, insert, update, delete on public.daily_assignments to authenticated;
grant select, insert, update, delete on public.completions to authenticated;
grant select, insert, update, delete on public.streaks to authenticated;
grant select, insert, update, delete on public.daily_stats to authenticated;
