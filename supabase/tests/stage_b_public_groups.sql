-- Stage B — public-group discovery (`public_groups_list`, `join_public_group`).
--
-- Run against the linked project:
--   psql "$DATABASE_URL" -f supabase/tests/stage_b_public_groups.sql
-- or paste it into the SQL editor. The final SELECT is the result: every row
-- must have ok = true.
--
-- What this pins is exactly what the Groups tab now relies on:
--   * only **active public** groups are discoverable — a private group and an
--     ended one are not, and a group that banned you does not come back through
--     the public list;
--   * the invite code never leaves the server;
--   * `is_member` and `is_full` are the server's answer, so the card does not
--     re-derive a rule it does not own;
--   * a banned row is a tombstone, not a member: it neither counts towards
--     `member_count` nor towards the ten-member limit;
--   * joining is idempotent, and a private group cannot be joined through the
--     public door.
--
-- It removes everything it makes.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the viewer
  ub uuid := gen_random_uuid();   -- admin of every group below
  uc uuid := gen_random_uuid();   -- second member
  gpub uuid := gen_random_uuid();
  gpriv uuid := gen_random_uuid();
  gend uuid := gen_random_uuid();
  gfull uuid := gen_random_uuid();
  gban uuid := gen_random_uuid();
  fillers uuid[];
  rows_seen int;
  n int;
  flag boolean;
  cols text;
  raised text;
begin
  fillers := array(select gen_random_uuid() from generate_series(1, 12));

  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  select id, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated',
         'authenticated', mail, 'x', now(), now(),
         jsonb_build_object('provider', 'google'), jsonb_build_object('full_name', name),
         now(), now()
  from (
    values
      (ua, 'sb-pub-a@khatwa.test', 'أحمد'),
      (ub, 'sb-pub-b@khatwa.test', 'بشار'),
      (uc, 'sb-pub-c@khatwa.test', 'جمال')
  ) as v(id, mail, name)
  union all
  select f, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated',
         'authenticated', 'sb-pub-filler-' || f || '@khatwa.test', 'x',
         now(), now(), jsonb_build_object('provider', 'google'), jsonb_build_object('full_name', 'عضو'),
         now(), now()
  from unnest(fillers) as f;

  -- ---------------------------------------------------------------------
  -- The groups.
  -- ---------------------------------------------------------------------
  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id, status)
  values
    (gpub,  'SB public',  'public',  'open',     'P001', 5, ub, 'active'),
    (gpriv, 'SB private', 'private', 'approval', 'P002', 5, fillers[10], 'active'),
    (gend,  'SB ended',   'public',  'open',     'P003', 5, fillers[11], 'finished'),
    (gfull, 'SB full',    'public',  'open',     'P004', 5, fillers[9], 'active'),
    (gban,  'SB banned',  'public',  'open',     'P005', 5, fillers[12], 'active');

  insert into public.group_members (group_id, user_id, role)
  values (gpub, ub, 'admin'), (gpub, uc, 'member'),
         (gpriv, fillers[10], 'admin'),
         (gend, fillers[11], 'admin'),
         (gfull, fillers[9], 'admin'),
         (gfull, ua, 'member'),
         (gban, fillers[12], 'admin');

  insert into public.group_members (group_id, user_id, role, is_banned)
  values (gban, ua, 'member', true);

  -- Eight more members + owner + ua make `gfull` a ten-member group.
  insert into public.group_members (group_id, user_id, role)
  select gfull, f, 'member' from unnest(fillers[1:8]) as f;

  -- ---------------------------------------------------------------------
  -- 1. Discovery is the caller's view, so play the viewer.
  -- ---------------------------------------------------------------------
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text,
    true
  );

  select count(*) into rows_seen
  from public.public_groups_list(50, 0) r where r.id = gpub;
  insert into t_check (name, ok, detail)
  values ('a public active group is discoverable', rows_seen = 1,
          'rows=' || rows_seen);

  select count(*) into rows_seen
  from public.public_groups_list(50, 0) r where r.id = gpriv;
  insert into t_check (name, ok, detail)
  values ('a private group is not', rows_seen = 0, 'rows=' || rows_seen);

  select count(*) into rows_seen
  from public.public_groups_list(50, 0) r where r.id = gend;
  insert into t_check (name, ok, detail)
  values ('an ended group is not', rows_seen = 0, 'rows=' || rows_seen);

  select count(*) into rows_seen
  from public.public_groups_list(50, 0) r where r.id = gban;
  insert into t_check (name, ok, detail)
  values ('a banned caller does not see it', rows_seen = 0,
          'rows=' || rows_seen);

  -- ---------------------------------------------------------------------
  -- 2. The row carries what the card draws.
  -- ---------------------------------------------------------------------
  select r.member_count, r.is_member into n, flag
  from public.public_groups_list(50, 0) r where r.id = gpub;
  insert into t_check (name, ok, detail)
  values ('member_count is the real count', n = 2, 'count=' || n);
  insert into t_check (name, ok, detail)
  values ('a non-member reads is_member = false', flag is false,
          'is_member=' || coalesce(flag::text, 'null'));

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text,
    true
  );
  select r.is_member into flag
  from public.public_groups_list(50, 0) r where r.id = gpub;
  insert into t_check (name, ok, detail)
  values ('a member reads is_member = true', flag is true,
          'is_member=' || coalesce(flag::text, 'null'));

  select r.is_full into flag
  from public.public_groups_list(50, 0) r where r.id = gfull;
  insert into t_check (name, ok, detail)
  values ('ten members make a group full', flag is true,
          'is_full=' || coalesce(flag::text, 'null'));

  select r.is_full into flag
  from public.public_groups_list(50, 0) r where r.id = gpub;
  insert into t_check (name, ok, detail)
  values ('two members do not', flag is false,
          'is_full=' || coalesce(flag::text, 'null'));

  -- A banned row is a tombstone, not a member: it must not fill the group.
  update public.group_members set is_banned = true
    where group_id = gfull and user_id = fillers[1];
  select r.is_full, r.member_count into flag, n
  from public.public_groups_list(50, 0) r where r.id = gfull;
  insert into t_check (name, ok, detail)
  values ('a banned row neither counts nor fills the group',
          flag is false and n = 9, 'is_full=' || coalesce(flag::text, 'null')
          || ' count=' || n);
  update public.group_members set is_banned = false
    where group_id = gfull and user_id = fillers[1];

  -- The invite code never leaves the server: neither function returns it.
  select string_agg(p.proargnames::text, ',') into cols
  from pg_proc p
  join pg_namespace sp on sp.oid = p.pronamespace
  where sp.nspname = 'public'
    and p.proname in ('public_groups_list', 'join_public_group');
  insert into t_check (name, ok, detail)
  values ('no public-group function returns the invite code',
          coalesce(cols, '') not like '%invite_code%',
          'args=' || coalesce(cols, '-'));

  -- ---------------------------------------------------------------------
  -- 3. Joining: the public door only, and idempotent.
  -- ---------------------------------------------------------------------
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text,
    true
  );

  begin
    perform public.join_public_group(gpriv);
    raised := 'none';
  exception when others then
    raised := sqlerrm;
  end;
  insert into t_check (name, ok, detail)
  values ('a private group cannot be joined through the public door',
          raised = 'not_public', 'raised=' || raised);

  perform public.join_public_group(gpub);
  perform public.join_public_group(gpub);  -- twice: still one membership
  select count(*) into rows_seen
  from public.group_members m
  where m.group_id = gpub and m.user_id = ua;
  insert into t_check (name, ok, detail)
  values ('joining twice leaves one membership', rows_seen = 1,
          'memberships=' || rows_seen);

  select r.member_count, r.is_member into n, flag
  from public.public_groups_list(50, 0) r where r.id = gpub;
  insert into t_check (name, ok, detail)
  values ('after joining, the same row says member', flag is true and n = 3,
          'is_member=' || coalesce(flag::text, 'null') || ' count=' || n);

  -- p_limit is honoured (and clamped server-side).
  select count(*) into rows_seen from public.public_groups_list(1, 0);
  insert into t_check (name, ok, detail)
  values ('p_limit is honoured', rows_seen = 1, 'rows=' || rows_seen);

  -- ---------------------------------------------------------------------
  -- Clean up everything this test made.
  -- ---------------------------------------------------------------------
  delete from public.groups
  where id in (gpub, gpriv, gend, gfull, gban);
  delete from auth.users
  where id in (ua, ub, uc) or id = any (fillers);
end;
$test$;

select n, name, ok, detail from t_check order by n;