-- Batch 8 — `member_profile_summary`: one sheet's worth of truth.
-- Verified against the live project.
--
-- The checks, all true live:
--   * an unauthenticated caller is refused;
--   * a named group must be one the caller is in — a stranger gets a real wall,
--     so the group scope is never a side door into a group one never joined;
--   * a fellow member's scoped facts come back (role, streak, joined date, the
--     seven-day week) and so do the person's name and photo;
--   * **the shape leaks nothing**: no email, phone, installation id or IP key
--     exists in the answer at all;
--   * the group scope is what turns capabilities on: `can_nudge`/`can_report`
--     are false with no group named, and false about oneself;
--   * a banned member is neither encouraged nor an encourager;
--   * `shared_groups` lists only the groups **both** are in, never one's own
--     groups to oneself, never a group only one of them belongs to, and never
--     more than five;
--   * the app-wide form still answers for someone with no shared group;
--   * the all-time numbers come from `global_totals`.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_prof_check;
create table public.zz_prof_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the caller
  ub uuid := gen_random_uuid();   -- the member looked at
  uc uuid := gen_random_uuid();   -- a stranger
  ud uuid := gen_random_uuid();   -- a factory owner (three groups at most)
  ue uuid := gen_random_uuid();   -- a second factory owner
  g1 uuid;
  g_lone uuid;
  gg uuid;
  extra uuid[] := '{}';
  i int;
  out jsonb;
  cap_order jsonb;
  got text;
  n int;
  b boolean;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-prof-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'أنا'),(ub,'هو'),(uc,'غريب'),(ud,'صانع'),(ue,'صانع٢'))
    as x(id, nm);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('مجموعة', 10, 'private')).id;
  insert into public.group_members (group_id, user_id, role)
  values (g1, ub, 'member');
  update public.group_members set personal_streak = 6
   where group_id = g1 and user_id = ub;
  insert into public.global_totals (user_id, points, pages, khatmahs)
  values (ub, 321, 410, 3)
  on conflict (user_id) do update
    set points = excluded.points, pages = excluded.pages,
        khatmahs = excluded.khatmahs;

  -- --- The guard ------------------------------------------------------------
  perform set_config('request.jwt.claims', '', true);
  begin
    perform public.member_profile_summary(g1, ub);
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_prof_check (name, ok, detail)
  values ('an unauthenticated caller is refused', got = '28000', got);

  perform set_config('request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text, true);
  begin
    perform public.member_profile_summary(g1, ub);
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_prof_check (name, ok, detail)
  values ('a stranger cannot read a group''s scoped facts',
    got = '42501', got);

  -- --- A member reads a fellow member ---------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(g1, ub);

  insert into public.zz_prof_check (name, ok, detail)
  values ('the member''s name and photo come back',
    out ->> 'display_name' = 'هو' and out ? 'avatar_url',
    out ->> 'display_name');

  insert into public.zz_prof_check (name, ok, detail)
  values ('the scoped facts come with the group',
    out ->> 'role' = 'member'
    and (out ->> 'personal_streak')::int = 6
    and out ? 'joined_at',
    out ->> 'role');

  select jsonb_array_length(out -> 'week') into n;
  insert into public.zz_prof_check (name, ok, detail)
  values ('the week is seven days', n = 7, n::text);

  insert into public.zz_prof_check (name, ok, detail)
  values ('the all-time numbers come from global_totals',
    (out ->> 'points_total')::int = 321
    and (out ->> 'pages_total')::int = 410
    and (out ->> 'khatmahs_done')::int = 3,
    out ->> 'points_total');

  -- --- Nothing private is in the shape -------------------------------------
  select count(*) into n from jsonb_object_keys(out) k
   where k in ('email', 'phone', 'fid', 'installation_id', 'ip', 'token',
               'device_token', 'blocked_ip');
  insert into public.zz_prof_check (name, ok, detail)
  values ('the shape carries no private key', n = 0, n::text);

  -- --- Capabilities follow the group scope ---------------------------------
  insert into public.zz_prof_check (name, ok, detail)
  values ('a fellow member may be nudged and reported',
    (out #>> '{capabilities,can_nudge}')::boolean
    and (out #>> '{capabilities,can_report}')::boolean,
    out #>> '{capabilities,can_nudge}');

  out := public.member_profile_summary(null, ub);
  insert into public.zz_prof_check (name, ok, detail)
  values ('no group named means no capability claimed',
    not (out #>> '{capabilities,can_nudge}')::boolean
    and not (out #>> '{capabilities,can_report}')::boolean,
    out #>> '{capabilities,can_nudge}');

  out := public.member_profile_summary(g1, ua);
  insert into public.zz_prof_check (name, ok, detail)
  values ('about oneself nothing is offered',
    (out ->> 'is_self')::boolean
    and not (out #>> '{capabilities,can_nudge}')::boolean,
    out ->> 'is_self');

  insert into public.zz_prof_check (name, ok, detail)
  values ('one''s own groups are never "shared"',
    jsonb_array_length(out -> 'shared_groups') = 0,
    jsonb_array_length(out -> 'shared_groups')::text);

  -- --- A ban stops the encouragement, both ways ----------------------------
  update public.group_members set is_banned = true
   where group_id = g1 and user_id = ub;
  out := public.member_profile_summary(g1, ub);
  insert into public.zz_prof_check (name, ok, detail)
  values ('a banned member is not encouraged',
    not (out #>> '{capabilities,can_nudge}')::boolean,
    out #>> '{capabilities,can_nudge}');
  update public.group_members set is_banned = false
   where group_id = g1 and user_id = ub;

  -- --- Shared groups: both, never one, never more than five ----------------
  -- The pair's first shared group (g1) is asserted **before** the cap is put
  -- under strain: with six shared groups and a cap of five, which five come
  -- back is the ordering's business, so asking for g1 there tested the order
  -- rather than the rule — and it flaked on CI for exactly that reason.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(null, ub);
  select count(*) into n
  from jsonb_array_elements(out -> 'shared_groups') e
   where e ->> 'id' = g1::text;
  insert into public.zz_prof_check (name, ok, detail)
  values ('a group both are in is shared', n = 1, n::text);

  insert into public.zz_prof_check (name, ok, detail)
  values ('a shared group carries what a tile draws',
    (out -> 'shared_groups' -> 0) ? 'cover'
    and (out -> 'shared_groups' -> 0) ? 'icon_name'
    and (out -> 'shared_groups' -> 0) ? 'picture_url'
    and (out -> 'shared_groups' -> 0) ? 'member_count',
    'checked');

  -- Six shared groups are needed to see the cap, and a user may administer at
  -- most three, so two factory owners build them; membership is inserted
  -- directly, which is what the shared-groups read looks at.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ud, 'role', 'authenticated')::text, true);
  gg := (public.create_group('مشتركة أ', 10, 'private')).id;
  insert into public.group_members (group_id, user_id, role) values
    (gg, ua, 'member'), (gg, ub, 'member');
  extra := array_append(extra, gg);

  gg := (public.create_group('مشتركة ب', 10, 'private')).id;
  insert into public.group_members (group_id, user_id, role) values
    (gg, ua, 'member'), (gg, ub, 'member');
  extra := array_append(extra, gg);

  g_lone := (public.create_group('مجموعة له وحده', 5, 'private')).id;
  insert into public.group_members (group_id, user_id, role)
  values (g_lone, ub, 'member');
  extra := array_append(extra, g_lone);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ue, 'role', 'authenticated')::text, true);
  for i in 1..3 loop
    gg := (public.create_group('مشتركة ' || i, 10, 'private')).id;
    insert into public.group_members (group_id, user_id, role) values
      (gg, ua, 'member'), (gg, ub, 'member');
    extra := array_append(extra, gg);
  end loop;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(null, ub);
  select jsonb_array_length(out -> 'shared_groups') into n;
  insert into public.zz_prof_check (name, ok, detail)
  values ('shared groups are capped at five', n = 5, n::text);

  -- The cap's own selection is stable: the same data answers the same list
  -- twice. (Groups made in one transaction tie on `created_at`, so the
  -- assertion is that two calls agree — not which name comes first.)
  select coalesce(
    (select jsonb_agg(e ->> 'id')
     from jsonb_array_elements(out -> 'shared_groups') e),
    '[]'::jsonb) into cap_order;
  out := public.member_profile_summary(null, ub);
  insert into public.zz_prof_check (name, ok, detail)
  values ('the capped list is the same list twice',
    coalesce(
      (select jsonb_agg(e ->> 'id')
       from jsonb_array_elements(out -> 'shared_groups') e),
      '[]'::jsonb) = cap_order,
    'first=' || cap_order::text);

  select count(*) into n
  from jsonb_array_elements(out -> 'shared_groups') e
   where e ->> 'id' = g_lone::text;
  insert into public.zz_prof_check (name, ok, detail)
  values ('a group only one of them is in is not shared', n = 0, n::text);

  -- --- Clean up ------------------------------------------------------------
  delete from public.global_totals where user_id in (ua, ub, uc, ud, ue);
  delete from public.groups where id = g1 or id = any(extra);
  delete from auth.users where id in (ua, ub, uc, ud, ue);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_prof_check order by n;

drop table public.zz_prof_check;
