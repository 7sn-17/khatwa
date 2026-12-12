-- Batch 5 — an app admin deletes an account, proven live.
--
-- Run as one script in the SQL editor / through MCP. It builds an app admin, a
-- second app admin, an owner with a member, and a member who owns a group
-- alone, exercises the real RPC, asserts, and cleans up.
--
-- What it proves:
--   * a non-app-admin is refused (`forbidden`), and so are the admin themselves
--     (`cannot_delete_self`), another app admin (`cannot_delete_app_admin`) and
--     an id nobody has (`user_not_found`);
--   * deleting an owner hands their group to its **oldest remaining member** —
--     the new owner is `role = 'owner'` and `groups.admin_id` names them, so the
--     group is never left without an owner;
--   * a target who owns a group alone takes the group with them (no husk left);
--   * the target's profile and memberships are gone, while their `auth.users`
--     row is still there — the Edge Function removes that, with the service role
--     this function deliberately does not hold;
--   * the decision is appended to `app_admin_actions` as `user_deleted`, once
--     per deletion.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();          -- the app admin
  uc uuid := gen_random_uuid();          -- a second app admin
  uo uuid := gen_random_uuid();          -- owner, to be deleted
  um uuid := gen_random_uuid();          -- the member who inherits the group
  us uuid := gen_random_uuid();          -- owns a group alone, to be deleted
  g1 uuid;                               -- uo owns it, um is a member
  g2 uuid;                               -- us owns it alone
  n int;
  msg text;
  owner_now uuid;
  role_now text;
  trail int;
begin
  -- -----------------------------------------------------------------------
  -- Fixtures
  -- -----------------------------------------------------------------------
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    last_sign_in_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  )
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-del-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider', 'google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (
    select ua as id, 'الأدمن'::text as nm
    union all select uc, 'أدمن آخر'
    union all select uo, 'المالك'
    union all select um, 'العضو'
    union all select us, 'وحيد'
  ) x
  on conflict (id) do nothing;

  update public.profiles set is_app_admin = true where id in (ua, uc);

  -- g1: uo owns it, um joins by code (pin the policy: approval is the default).
  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  select (public.create_group('مجموعة الخلافة', 2, 'private')).id into g1;
  update public.groups set join_policy = 'code' where id = g1;
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  perform public.join_group_by_code(
    (select invite_code from public.groups where id = g1));

  -- g2: us is the only member.
  perform set_config('request.jwt.claims',
    json_build_object('sub', us, 'role', 'authenticated')::text, true);
  select (public.create_group('مجموعة وحيدة', 2, 'private')).id into g2;

  select count(*) into n from public.group_members
  where group_id = g1 and not is_banned;
  insert into t_check (name, ok, detail)
  values ('fixtures: the owned group has two members', n = 2, 'members=' || n);

  -- -----------------------------------------------------------------------
  -- 1. Every refusal, before anything is written
  -- -----------------------------------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_delete_account(ua);
    insert into t_check (name, ok, detail)
    values ('a non-admin is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a non-admin is refused', msg = 'forbidden', msg);
  end;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_delete_account(ua);
    insert into t_check (name, ok, detail)
    values ('the admin cannot delete themselves here', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('the admin cannot delete themselves here',
            msg = 'cannot_delete_self', msg);
  end;

  begin
    perform public.admin_delete_account(uc);
    insert into t_check (name, ok, detail)
    values ('another app admin is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('another app admin is refused',
            msg = 'cannot_delete_app_admin', msg);
  end;

  begin
    perform public.admin_delete_account(gen_random_uuid());
    insert into t_check (name, ok, detail)
    values ('an unknown id is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an unknown id is refused', msg = 'user_not_found', msg);
  end;

  select count(*) into trail from public.app_admin_actions
  where admin_id = ua and action = 'user_deleted';
  insert into t_check (name, ok, detail)
  values ('a refused deletion writes no trail row', trail = 0, 'rows=' || trail);

  -- -----------------------------------------------------------------------
  -- 2. The owner is deleted, and the group is handed on
  -- -----------------------------------------------------------------------
  perform public.admin_delete_account(uo);

  select g.admin_id into owner_now from public.groups g where g.id = g1;
  select m.role into role_now from public.group_members m
  where m.group_id = g1 and m.user_id = um;
  insert into t_check (name, ok, detail)
  values ('the group is handed to its oldest remaining member',
          owner_now = um and role_now = 'owner',
          'admin_id=' || coalesce(owner_now::text, 'null') ||
          ' role=' || coalesce(role_now, 'null'));

  select count(*) into n from public.group_members
  where group_id = g1 and user_id = uo;
  insert into t_check (name, ok, detail)
  values ('the deleted owner is no longer a member', n = 0, 'rows=' || n);

  select count(*) into n from public.profiles where id = uo;
  select count(*) into trail from auth.users where id = uo;
  insert into t_check (name, ok, detail)
  values ('the profile is gone and the auth row is left to the function',
          n = 0 and trail = 1,
          'profiles=' || n || ' auth=' || trail);

  select count(*) into n from public.groups where id = g1;
  insert into t_check (name, ok, detail)
  values ('the group itself survives with its new owner', n = 1, 'rows=' || n);

  -- -----------------------------------------------------------------------
  -- 3. A group only the target was in goes with them
  -- -----------------------------------------------------------------------
  perform public.admin_delete_account(us);

  select count(*) into n from public.groups where id = g2;
  insert into t_check (name, ok, detail)
  values ('a group the target owned alone is removed', n = 0, 'rows=' || n);

  select count(*) into trail from public.app_admin_actions
  where admin_id = ua and action = 'user_deleted'
    and target in (uo, us);
  insert into t_check (name, ok, detail)
  values ('each deletion appends exactly one trail row', trail = 2, 'rows=' || trail);

  -- -----------------------------------------------------------------------
  -- Clean up
  -- -----------------------------------------------------------------------
  delete from public.notifications_log where group_id in (g1, g2);
  delete from public.group_members where group_id in (g1, g2);
  delete from public.groups where id in (g1, g2);
  delete from public.app_admin_actions where admin_id = ua;
  delete from auth.users where id in (ua, uc, uo, um, us);
  perform public.refresh_admin_stats();
end;
$test$;

select n, name, ok, detail from t_check order by n;
