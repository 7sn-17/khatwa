-- Phase 1.8 verification — the client trust surface (PRD §15.5).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/phase_1_8_trust_surface.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true. It checks the grants, the default privileges our
-- migrations create objects under, the dropped policies, and (with two
-- throwaway users, actually running as `authenticated`) that a member reads
-- their own group through RLS while a non-member sees nothing.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();
  ub uuid := gen_random_uuid();
  g uuid;
  code text;
  seen int;
  def_anon int;
  def_auth int;
begin
  -- ===== 1. anon has nothing =============================================
  insert into t_check (name, ok, detail)
  values ('anon holds no table privilege in public',
          not exists (
            select 1 from information_schema.role_table_grants
            where table_schema = 'public' and grantee = 'anon'
              and table_name <> 'app_catalogs'
          ),
          'anon table grants (app_catalogs is readable by design)');

  -- ===== 2. authenticated surface =======================================
  insert into t_check (name, ok, detail)
  values ('authenticated may read groups',
          has_table_privilege('authenticated', 'public.groups', 'SELECT'),
          'groups select');
  insert into t_check (name, ok, detail)
  values ('authenticated may read the day view tables',
          has_table_privilege('authenticated', 'public.group_members', 'SELECT')
          and has_table_privilege(
                'authenticated', 'public.daily_assignments', 'SELECT')
          and has_table_privilege('authenticated', 'public.streaks', 'SELECT')
          and has_table_privilege(
                'authenticated', 'public.group_day_results', 'SELECT'),
          'readable tables');
  insert into t_check (name, ok, detail)
  values ('a user may edit only their display name and picture',
          has_column_privilege('authenticated', 'public.profiles',
                               'display_name', 'UPDATE')
          and has_column_privilege('authenticated', 'public.profiles',
                                   'avatar_url', 'UPDATE')
          and not has_column_privilege('authenticated', 'public.profiles',
                                       'total_points_lifetime', 'UPDATE')
          and not has_column_privilege('authenticated', 'public.profiles',
                                       'is_app_admin', 'UPDATE'),
          'profiles columns');
  insert into t_check (name, ok, detail)
  values ('group tables are never directly writable',
          not has_table_privilege('authenticated', 'public.groups', 'INSERT')
          and not has_table_privilege('authenticated', 'public.groups', 'UPDATE')
          and not has_table_privilege('authenticated', 'public.groups', 'DELETE')
          and not has_table_privilege(
                'authenticated', 'public.group_members', 'INSERT')
          and not has_table_privilege(
                'authenticated', 'public.group_members', 'UPDATE')
          and not has_table_privilege(
                'authenticated', 'public.group_members', 'DELETE'),
          'groups/group_members read-only');
  insert into t_check (name, ok, detail)
  values ('no client role can TRUNCATE any public table',
          not exists (
            select 1
            from information_schema.role_table_grants
            where table_schema = 'public'
              and grantee in ('anon', 'authenticated')
              and privilege_type in ('TRUNCATE', 'TRIGGER', 'REFERENCES')
          ),
          'no truncate/trigger/references');
  insert into t_check (name, ok, detail)
  values ('the internal tables are invisible to a client',
          not has_table_privilege('authenticated', 'public.device_tokens',
                                  'SELECT')
          and not has_table_privilege('authenticated', 'public.usage_daily',
                                      'SELECT')
          and not has_table_privilege('authenticated', 'public.feature_flags',
                                      'SELECT')
          and not has_table_privilege('authenticated', 'public.job_state',
                                      'SELECT')
          and not has_table_privilege('authenticated', 'public.server_config',
                                      'SELECT'),
          'internals hidden');

  -- ===== 3. future tables start private (the defaults our migrations use;
  -- `supabase_admin`'s own defaults are platform-managed and not ours to set)
  select count(*) into def_anon
  from pg_default_acl d
  join pg_namespace n on n.oid = d.defaclnamespace
  where n.nspname = 'public' and d.defaclobjtype = 'r'
    and d.defaclrole = (select oid from pg_roles where rolname = 'postgres')
    and exists (
      select 1 from aclexplode(d.defaclacl) a
      join pg_roles r on r.oid = a.grantee
      where r.rolname = 'anon'
    );
  select count(*) into def_auth
  from pg_default_acl d
  join pg_namespace n on n.oid = d.defaclnamespace
  where n.nspname = 'public' and d.defaclobjtype = 'r'
    and d.defaclrole = (select oid from pg_roles where rolname = 'postgres')
    and exists (
      select 1 from aclexplode(d.defaclacl) a
      join pg_roles r on r.oid = a.grantee
      where r.rolname = 'authenticated'
    );
  insert into t_check (name, ok, detail)
  values ('new public tables grant nothing to anon or authenticated',
          def_anon = 0 and def_auth = 0,
          'anon=' || def_anon || ' authenticated=' || def_auth);

  -- ===== 4. the dead policies are gone ==================================
  insert into t_check (name, ok, detail)
  values ('the direct group write policies were dropped',
          not exists (
            select 1 from pg_policies
            where schemaname = 'public'
              and policyname in (
                'groups_update_admin', 'groups_delete_admin',
                'group_members_update_admin', 'group_members_delete_admin'
              )
          ),
          'four policies dropped');

  -- ===== 5. functional RLS (actually running as `authenticated`) ========
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p18-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'p18-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now());

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  select id into g from public.create_group('مجموعة الإذن', 2);
  select invite_code into code from public.groups where id = g;

  -- Phase 5b makes approval the default for a private group; these
  -- fixtures cover the instant code path, so pin them to it.
  update public.groups set join_policy = 'code', type = 'private'
    where id = g;

  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  perform public.join_group_by_code(code);

  -- As `authenticated` the member reads their group...
  execute 'set local role authenticated';
  select count(*) into seen from public.groups where id = g;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a member reads their own group under RLS', seen = 1,
          'groups visible=' || seen);

  -- ...and after leaving, the same user sees nothing.
  delete from public.group_members where group_id = g and user_id = ub;
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ub)::text, true);
  execute 'set local role authenticated';
  select count(*) into seen from public.groups where id = g;
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('a non-member sees no group under RLS', seen = 0,
          'groups visible=' || seen);

  -- The invoker `group_day_view` still resolves for the remaining member.
  perform set_config('request.jwt.claims',
                     json_build_object('sub', ua)::text, true);
  execute 'set local role authenticated';
  select count(*) into seen from public.group_day_view(g);
  execute 'reset role';
  insert into t_check (name, ok, detail)
  values ('group_day_view still works after the grant reset', seen >= 1,
          'rows=' || seen);

  -- ===== cleanup ========================================================
  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
  insert into t_check (name, ok, detail)
  values ('cleanup removed every fixture',
          not exists (select 1 from public.profiles where id in (ua, ub))
          and not exists (select 1 from public.groups where id = g),
          'users and group gone');
end;
$test$;

select n, name, ok, detail from t_check order by n;
