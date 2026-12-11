-- Stage D — group roles: the owner, the admins, and the rules around them.
-- Verified against the live project.
--
-- The checks, all true live:
--   * creating a group makes the creator its **owner**, and the group's
--     `admin_id` pointer agrees with that row;
--   * every group has exactly one owner, and the partial unique index that
--     keeps it that way is installed;
--   * the role domain only accepts owner/admin/member;
--   * the owner promotes a member to admin, and demotes them back;
--   * a plain member cannot promote, and neither can an admin — only the owner;
--   * an admin may kick a plain member, and may not kick another admin;
--   * nobody kicks or bans the owner, and the owner may kick an admin;
--   * an admin cannot demote an admin, nor hand the group over;
--   * `transfer_admin` still answers, and now requires the owner like the rest;
--   * the owner cannot demote themselves out of ownership (handing over is how
--     that is done) ;
--   * handing the group over moves the pointer and the trigger settles both
--     roles: the member becomes the owner, the old owner becomes an admin, and
--     there is still exactly one owner;
--   * a second owner row cannot be created by hand;
--   * an owner's own groups count against the three-group ceiling (the count
--     used to look for the literal 'admin', which would have let an owner hold
--     unlimited groups);
--   * an admin or the owner is never warned, and a plain member still is;
--   * the roster leads with the owner;
--   * the owner leaving hands the group to the oldest member, who becomes the
--     owner.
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
  ua uuid := gen_random_uuid();   -- owner of the scratch group
  ub uuid := gen_random_uuid();   -- promoted to admin, later the new owner
  uc uuid := gen_random_uuid();   -- second admin
  ud uuid := gen_random_uuid();   -- plain member, kicked, re-added, warned
  ue uuid := gen_random_uuid();   -- outsider
  g uuid;                         -- the scratch group
  g2 uuid;                        -- second group (three-group ceiling)
  g3 uuid;                        -- third group (three-group ceiling)
  n int;
  role_seen text;
  admin_seen uuid;
  ok boolean;
  msg text;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-roles-' || x.id || '@khatwa.test', 'x', now(), now(),
         jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'أ'),(ub,'ب'),(uc,'ج'),(ud,'د'),(ue,'هـ')) as x(id, nm);

  -- --- A group is created, and its creator owns it -------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  g := (public.create_group('مجموعة الاختبار', 5, 'private')).id;

  select count(*) into n from public.group_members
   where group_id = g and user_id = ua and role = 'owner';
  insert into t_check (name, ok, detail)
  values ('creating a group makes the creator its owner', n = 1, 'owner_rows=' || n);

  select g0.admin_id into admin_seen from public.groups g0 where g0.id = g;
  insert into t_check (name, ok, detail)
  values ('the group pointer names the owner', admin_seen = ua,
          'admin_id=' || coalesce(admin_seen::text, 'null'));

  select count(*) into n from (
    select group_id from public.group_members
     where role = 'owner' group by group_id having count(*) <> 1
  ) x;
  insert into t_check (name, ok, detail)
  values ('every group has exactly one owner', n = 0, 'bad_groups=' || n);

  select count(*) into n from pg_indexes
   where schemaname = 'public' and indexname = 'group_members_one_owner_idx';
  insert into t_check (name, ok, detail)
  values ('the one-owner index is installed', n = 1, 'indexes=' || n);

  -- The others join directly (join approval has its own script).
  insert into public.group_members (group_id, user_id, role)
  values (g, ub, 'member'), (g, uc, 'member'), (g, ud, 'member');

  begin
    update public.group_members set role = 'nonsense'
     where group_id = g and user_id = uc;
    insert into t_check (name, ok, detail)
    values ('the role domain refuses anything but owner/admin/member', false, 'accepted');
  exception when check_violation then
    insert into t_check (name, ok, detail)
    values ('the role domain refuses anything but owner/admin/member', true, '23514');
  end;

  -- --- Promoting ------------------------------------------------------------
  perform public.promote_admin(g, uc);
  select role into role_seen from public.group_members
   where group_id = g and user_id = uc;
  insert into t_check (name, ok, detail)
  values ('the owner promotes a member to admin', role_seen = 'admin', 'role=' || role_seen);

  -- A second admin, so "an admin cannot kick another admin" is about two admins.
  perform public.promote_admin(g, ub);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ud, 'role', 'authenticated')::text, true);
  begin
    perform public.promote_admin(g, ub);
    insert into t_check (name, ok, detail)
    values ('a plain member cannot promote', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a plain member cannot promote', msg = 'not_owner', msg);
  end;

  perform set_config('request.jwt.claims',
    json_build_object('sub', uc, 'role', 'authenticated')::text, true);
  begin
    perform public.promote_admin(g, ub);
    insert into t_check (name, ok, detail)
    values ('an admin cannot promote (only the owner can)', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an admin cannot promote (only the owner can)', msg = 'not_owner', msg);
  end;

  -- --- Kicking and banning -------------------------------------------------
  perform public.kick_member(g, ud);
  select count(*) into n from public.group_members where group_id = g and user_id = ud;
  insert into t_check (name, ok, detail)
  values ('an admin may kick a plain member', n = 0, 'rows_left=' || n);

  begin
    perform public.kick_member(g, ub);
    insert into t_check (name, ok, detail)
    values ('an admin cannot kick another admin', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an admin cannot kick another admin', msg = 'cannot_remove_admin', msg);
  end;

  begin
    perform public.kick_member(g, ua);
    insert into t_check (name, ok, detail)
    values ('nobody can kick the owner', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('nobody can kick the owner', msg = 'cannot_remove_owner', msg);
  end;

  begin
    perform public.ban_member(g, ua, 'محاولة');
    insert into t_check (name, ok, detail)
    values ('nobody can ban the owner', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('nobody can ban the owner', msg = 'cannot_remove_owner', msg);
  end;

  begin
    perform public.demote_admin(g, ub);
    insert into t_check (name, ok, detail)
    values ('an admin cannot demote another admin', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an admin cannot demote another admin', msg = 'not_owner', msg);
  end;

  begin
    perform public.transfer_ownership(g, ue);
    insert into t_check (name, ok, detail)
    values ('an admin cannot hand the group over', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an admin cannot hand the group over', msg = 'not_owner', msg);
  end;

  begin
    perform public.transfer_admin(g, ue);
    insert into t_check (name, ok, detail)
    values ('transfer_admin still answers, and now requires the owner', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('transfer_admin still answers, and now requires the owner', msg = 'not_owner', msg);
  end;

  -- --- The owner's own actions ---------------------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);

  begin
    perform public.demote_admin(g, ua);
    insert into t_check (name, ok, detail)
    values ('the owner cannot demote themselves out of ownership', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('the owner cannot demote themselves out of ownership',
            msg = 'cannot_demote_owner', msg);
  end;

  perform public.kick_member(g, ub);
  select count(*) into n from public.group_members where group_id = g and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('the owner may kick an admin', n = 0, 'rows_left=' || n);

  insert into public.group_members (group_id, user_id, role) values (g, ub, 'member');
  perform public.promote_admin(g, ub);
  perform public.demote_admin(g, ub);
  select role into role_seen from public.group_members where group_id = g and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('the owner demotes an admin back to a plain member',
          role_seen = 'member', 'role=' || role_seen);

  -- --- Warnings ------------------------------------------------------------
  -- ub is an admin again; uc has been one since the first promotion.
  perform public.promote_admin(g, ub);
  begin
    perform public.warn_member(g, ub, 'تنبيه');
    insert into t_check (name, ok, detail)
    values ('an admin is never warned', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an admin is never warned', msg = 'cannot_warn_owner', msg);
  end;

  -- ud was kicked above, so bring them back as a plain member and warn them.
  insert into public.group_members (group_id, user_id, role) values (g, ud, 'member');
  perform public.warn_member(g, ud, 'تنبيه');
  select count(*) into n from public.warnings where group_id = g and member_id = ud;
  insert into t_check (name, ok, detail)
  values ('a plain member can still be warned', n = 1, 'warnings=' || n);
  delete from public.group_members where group_id = g and user_id = ud;

  -- --- The roster leads with the owner -------------------------------------
  select role into role_seen from public.group_members_list(g) x limit 1;
  insert into t_check (name, ok, detail)
  values ('the roster leads with the owner', role_seen = 'owner', 'first=' || role_seen);

  -- --- The three-group ceiling counts owned groups -------------------------
  g2 := (public.create_group('ثانية', 5, 'private')).id;
  g3 := (public.create_group('ثالثة', 5, 'private')).id;
  begin
    perform public.create_group('رابعة', 5, 'private');
    insert into t_check (name, ok, detail)
    values ('an owner is held to three administered groups', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('an owner is held to three administered groups',
            msg = 'too_many_admin_groups', msg);
  end;

  -- --- Handing the group over ---------------------------------------------
  perform public.transfer_ownership(g, ub);
  select g0.admin_id into admin_seen from public.groups g0 where g0.id = g;
  select role into role_seen from public.group_members where group_id = g and user_id = ub;
  select count(*) into n from public.group_members where group_id = g and role = 'owner';
  insert into t_check (name, ok, detail)
  values ('handing over moves the pointer and makes the member the owner',
          admin_seen = ub and role_seen = 'owner' and n = 1,
          'admin_id=' || coalesce(admin_seen::text,'null') || ' role=' || role_seen
          || ' owners=' || n);

  select role into role_seen from public.group_members where group_id = g and user_id = ua;
  insert into t_check (name, ok, detail)
  values ('the previous owner steps down to admin', role_seen = 'admin', 'role=' || role_seen);

  begin
    insert into public.group_members (group_id, user_id, role) values (g, ue, 'owner');
    insert into t_check (name, ok, detail)
    values ('a second owner row is refused', false, 'accepted');
  exception when others then
    msg := sqlerrm;
    insert into t_check (name, ok, detail)
    values ('a second owner row is refused',
            msg = 'cannot_set_owner' or msg like '%duplicate key%', msg);
  end;

  -- --- The owner leaving hands the group on --------------------------------
  perform set_config('request.jwt.claims',
    json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  perform public.leave_group(g);
  select g0.admin_id into admin_seen from public.groups g0 where g0.id = g;
  select role into role_seen from public.group_members
   where group_id = g and user_id = admin_seen;
  select count(*) into n from public.group_members where group_id = g and role = 'owner';
  insert into t_check (name, ok, detail)
  values ('the owner leaving hands the group to the oldest member',
          admin_seen is not null and role_seen = 'owner' and n = 1,
          'new_admin=' || coalesce(admin_seen::text,'null') || ' role=' || role_seen
          || ' owners=' || n);

  -- --- Clean up ------------------------------------------------------------
  delete from public.notifications_log where group_id in (g, g2, g3);
  delete from public.warnings where group_id in (g, g2, g3);
  delete from public.daily_assignments where group_id in (g, g2, g3);
  delete from public.streaks where group_id in (g, g2, g3);
  delete from public.groups where id in (g, g2, g3);
  delete from auth.users where id in (ua, ub, uc, ud, ue);
end;
$test$;

select n, name, ok, detail from t_check order by n;
