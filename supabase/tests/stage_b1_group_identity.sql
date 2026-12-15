-- Stage B.1 — a group's chosen look (icon, cover, picture). Verified against
-- the live project.
--
-- 11 checks, all true live:
--   * a group created before identity existed has a null icon, cover and
--     picture (the app keeps its id-derived fallback for exactly that case);
--   * the admin stores the icon and cover with one `update_group` call and
--     nothing else moves;
--   * a later save that omits them leaves them in place (null = unchanged);
--   * a non-admin is refused by the same guard as every group admin write;
--   * the constraints hold: a cover outside the palette, a non-https picture,
--     an over-long icon and an over-long picture are all refused;
--   * a valid https picture is stored and read back;
--   * an app user can call `update_group` and `anon` cannot;
--   * only one overload exists — the older signatures were dropped as the RPC
--     changed (Stage B added the three identity parameters, Stage C removed the
--     two reminder switches), so PostgREST has nothing ambiguous to resolve.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

create temp table t_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the group admin
  ub uuid := gen_random_uuid();   -- a plain member, never the admin
  g uuid := gen_random_uuid();
  nm text; pg int; ic text; cv int; pu text; msg text; n int; ok_flag boolean;
begin
  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values
    (ua, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-identity-a@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"أحمد"}', now(), now()),
    (ub, '00000000-0000-0000-0000-000000000000', 'authenticated',
     'authenticated', 'sb-identity-b@khatwa.test', 'x', now(), now(),
     '{"provider":"google"}', '{"full_name":"بشار"}', now(), now());

  insert into public.groups
    (id, name, type, join_policy, invite_code, pages_per_day, admin_id)
  values (g, 'SB identity', 'private', 'code', 'A201', 5, ua);

  insert into public.group_members (group_id, user_id, role)
  values (g, ua, 'admin'), (g, ub, 'member');

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  -- -------------------------------------------------------------------
  -- (a) a group created before identity existed has no stored look.
  -- -------------------------------------------------------------------
  select gr.icon_name, gr.cover, gr.picture_url into ic, cv, pu
  from public.groups gr where gr.id = g;
  insert into t_check (name, ok, detail) values
    ('a group created before identity has a null look',
     ic is null and cv is null and pu is null,
     'icon=' || coalesce(ic, '-') || ' cover=' || coalesce(cv::text, '-')
       || ' picture=' || coalesce(pu, '-'));

  -- -------------------------------------------------------------------
  -- (b) the admin stores the icon and cover; name and pages do not move.
  -- -------------------------------------------------------------------
  perform public.update_group(g, p_icon_name := 'book', p_cover := 2);
  select gr.name, gr.pages_per_day, gr.icon_name, gr.cover into nm, pg, ic, cv
  from public.groups gr where gr.id = g;
  insert into t_check (name, ok, detail) values
    ('the admin stores the icon and cover, nothing else moves',
     ic = 'book' and cv = 2 and nm = 'SB identity' and pg = 5,
     'icon=' || ic || ' cover=' || cv || ' name=' || nm || ' pages=' || pg);

  -- -------------------------------------------------------------------
  -- (c) a later save that passes only the name leaves the look in place.
  -- -------------------------------------------------------------------
  perform public.update_group(g, p_name := 'SB renamed');
  select gr.name, gr.icon_name, gr.cover into nm, ic, cv
  from public.groups gr where gr.id = g;
  insert into t_check (name, ok, detail) values
    ('a later save that omits the look leaves it in place',
     nm = 'SB renamed' and ic = 'book' and cv = 2,
     'name=' || nm || ' icon=' || ic || ' cover=' || cv);

  -- -------------------------------------------------------------------
  -- (d) only the admin may save; a plain member is refused by the guard.
  -- -------------------------------------------------------------------
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  begin
    perform public.update_group(g, p_name := 'hijack');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a non-admin cannot save the settings or the look',
     msg = 'not_admin', 'raised=' || msg);

  -- -------------------------------------------------------------------
  -- (e) the constraints hold. The group admin is back to send the writes;
  --     the table refuses each bad value and the row is left as it was.
  -- -------------------------------------------------------------------
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  begin
    perform public.update_group(g, p_cover := 99);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a cover outside the palette range is refused',
     msg like '%groups_cover_check%', 'raised=' || msg);

  begin
    perform public.update_group(g, p_picture_url := 'http://x/y.jpg');
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a non-https picture is refused',
     msg like '%groups_picture_url_check%', 'raised=' || msg);

  begin
    perform public.update_group(g, p_icon_name := repeat('a', 41));
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('an over-long icon name is refused',
     msg like '%groups_icon_name_check%', 'raised=' || msg);

  begin
    perform public.update_group(
      g, p_picture_url := 'https://' || repeat('a', 500));
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('an over-long picture url is refused',
     msg like '%groups_picture_url_check%', 'raised=' || msg);

  -- The refused writes left the icon and cover from (b) untouched; a valid
  -- https picture is then stored and read back.
  perform public.update_group(
    g, p_picture_url := 'https://ik.imagekit.io/HASAN/g/pic.jpg');
  select gr.icon_name, gr.cover, gr.picture_url into ic, cv, pu
  from public.groups gr where gr.id = g;
  insert into t_check (name, ok, detail) values
    ('a valid https picture is stored, the refused writes changed nothing',
     pu = 'https://ik.imagekit.io/HASAN/g/pic.jpg' and ic = 'book' and cv = 2,
     'picture=' || coalesce(pu, '-') || ' icon=' || ic || ' cover=' || cv);

  -- -------------------------------------------------------------------
  -- (f) the grants: a signed-in user may call it, anon never.
  -- -------------------------------------------------------------------
  select
    has_function_privilege('authenticated',
      'public.update_group(uuid,text,integer,text,integer,boolean,boolean,'
      || 'boolean,boolean,text,integer,text,integer)', 'EXECUTE')
    and not has_function_privilege('anon',
      'public.update_group(uuid,text,integer,text,integer,boolean,boolean,'
      || 'boolean,boolean,text,integer,text,integer)', 'EXECUTE')
  into ok_flag;
  insert into t_check (name, ok, detail) values
    ('a signed-in user can call update_group, anon cannot',
     ok_flag, 'authenticated=yes anon=no');

  -- -------------------------------------------------------------------
  -- (g) the signature change left exactly one overload behind.
  -- -------------------------------------------------------------------
  select count(*) into n
  from pg_proc p
  join pg_namespace nn on nn.oid = p.pronamespace
  where nn.nspname = 'public' and p.proname = 'update_group';
  insert into t_check (name, ok, detail) values
    ('exactly one update_group overload remains',
     n = 1, 'overloads=' || n);

  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub);
end;
$test$;

select n, name, ok, detail from t_check order by n;
