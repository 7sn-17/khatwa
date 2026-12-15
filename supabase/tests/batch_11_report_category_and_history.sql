-- Batch 11 — the reports/penalties UI's server half (2026-12-15).
--
-- Proves the two things the screens now depend on, and the one thing that must
-- never change:
--
--   * `report_member` **stores the category the reporter chose** — the exact
--     one, end to end — stores 'other' only when the caller actually omitted it
--     (the backward-compatible default), and refuses a category outside the
--     five the schema allows;
--   * `member_profile_summary` carries a member's **sanctions history** to the
--     member themselves, to an app admin, and to the admin of the group the
--     member belongs to — and to **nobody else**, in the shape itself;
--   * an **expired** penalty no longer restricts (`is_muted` answers false) but
--     stays in the history, marked expired, so the record is honest.
--
-- Run with the SQL editor / MCP as a single script; it cleans up after itself.

drop table if exists public.zz_repcat_check;
create table public.zz_repcat_check (
  n serial primary key,
  name text not null,
  ok boolean not null,
  detail text
);

do $test$
declare
  ua uuid := gen_random_uuid();   -- the app admin
  uo uuid := gen_random_uuid();   -- owner of g1
  ug uuid := gen_random_uuid();   -- admin of g1
  um uuid := gen_random_uuid();   -- plain member of g1 and g2 (a reporter)
  uw uuid := gen_random_uuid();   -- the reported / target member of g1
  ux uuid := gen_random_uuid();   -- owner of g2 (not an admin of g1)
  g1 uuid;
  g2 uuid;
  got text;
  n int;
  muted boolean;
  ex boolean;
  out jsonb;
  rep uuid;
  pen_mute public.penalties;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  select x.id, '00000000-0000-0000-0000-000000000000', 'authenticated',
         'authenticated', 'sb-repcat-' || x.id || '@khatwa.test', 'x', now(),
         now(), jsonb_build_object('provider','google'),
         jsonb_build_object('full_name', x.nm), now(), now()
  from (values (ua,'مدير التطبيق'),(uo,'مالك'),(ug,'مشرف'),(um,'عضو'),
               (uw,'مُبلَّغ عنه'),(ux,'مالك٢'))
    as x(id, nm);

  update public.profiles set is_app_admin = true where id = ua;

  perform set_config('request.jwt.claims',
    json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  g1 := (public.create_group('مجموعة أ', 5, 'private')).id;

  perform set_config('request.jwt.claims',
    json_build_object('sub', ux, 'role', 'authenticated')::text, true);
  g2 := (public.create_group('مجموعة ب', 5, 'private')).id;

  insert into public.group_members (group_id, user_id, role) values
    (g1, ug, 'admin'),
    (g1, um, 'member'),
    (g1, uw, 'member'),
    (g2, um, 'member');

  -- =========================================================================
  -- 1. The category is stored exactly, and 'other' only when it is the answer
  -- =========================================================================
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);

  rep := (public.report_member(
    g1, uw, 'يرسل رسائل كثيرة', 'تفاصيل', 'spam')).id;
  select category into got from public.reports where id = rep;
  insert into public.zz_repcat_check (name, ok, detail)
  values ('a chosen category is stored exactly', got = 'spam', coalesce(got,'null'));

  -- The admin queue returns the same value, so storing and reading agree.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  select category into got from public.admin_report_list(g1, 'open') where id = rep;
  insert into public.zz_repcat_check (name, ok, detail)
  values ('the queue shows the stored category, not other',
    got = 'spam', coalesce(got,'null'));

  -- An older client that names no category keeps the 'other' default.
  delete from public.reports where id = rep;
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  rep := (public.report_member(g1, uw, 'اسم مخالف', 'تفاصيل')).id;
  select category into got from public.reports where id = rep;
  insert into public.zz_repcat_check (name, ok, detail)
  values ('no category named stores other', got = 'other', coalesce(got,'null'));
  delete from public.reports where id = rep;

  -- A category the schema does not allow is refused by name, not stored.
  begin
    perform public.report_member(g1, uw, 'سبب', null, 'hate_speech');
    got := 'allowed';
  exception when others then got := sqlstate;
  end;
  insert into public.zz_repcat_check (name, ok, detail)
  values ('a category outside the five is refused', got = '22023', got);

  -- =========================================================================
  -- 2. Sanctions history reaches the right eyes only
  -- =========================================================================
  -- A live group mute (the admin's) and a live app suspend (the app admin's).
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  pen_mute := public.admin_penalty_apply('group', g1, uw, 'mute', 'كفى إزعاجاً');

  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  perform public.admin_penalty_apply('app', null, uw, 'suspend', 'قرار تطبيق عام');

  -- A live mute restricts.
  select public.is_muted(g1, uw) into muted;
  insert into public.zz_repcat_check (name, ok, detail)
  values ('a live mute restricts the member', muted, muted::text);

  -- The group admin of the target's own group sees that group's decisions.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(g1, uw);
  insert into public.zz_repcat_check (name, ok, detail)
  values ('a group admin sees the member''s history',
    (out -> 'capabilities' ->> 'can_view_penalties')::boolean
      and jsonb_array_length(out -> 'penalties') = 1,
    coalesce(out -> 'capabilities' ->> 'can_view_penalties', 'null')
      || '/' || jsonb_array_length(out -> 'penalties')::text);

  -- A plain member of the same group sees nothing of another member's record.
  perform set_config('request.jwt.claims',
    json_build_object('sub', um, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(g1, uw);
  insert into public.zz_repcat_check (name, ok, detail)
  values ('a regular member sees no sanctions of another',
    not (out -> 'capabilities' ->> 'can_view_penalties')::boolean
      and jsonb_array_length(out -> 'penalties') = 0,
    coalesce(out -> 'capabilities' ->> 'can_view_penalties', 'null')
      || '/' || jsonb_array_length(out -> 'penalties')::text);

  -- An admin of a different group sees nothing either.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ux, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(g2, uw);
  insert into public.zz_repcat_check (name, ok, detail)
  values ('another group''s admin sees no sanctions',
    not (out -> 'capabilities' ->> 'can_view_penalties')::boolean
      and jsonb_array_length(out -> 'penalties') = 0,
    coalesce(out -> 'capabilities' ->> 'can_view_penalties', 'null')
      || '/' || jsonb_array_length(out -> 'penalties')::text);

  -- The member sees their own whole record — group and app-wide.
  perform set_config('request.jwt.claims',
    json_build_object('sub', uw, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(g1, null);
  insert into public.zz_repcat_check (name, ok, detail)
  values ('a member sees their own sanctions, app-wide included',
    (out -> 'capabilities' ->> 'can_view_penalties')::boolean
      and jsonb_array_length(out -> 'penalties') = 2,
    coalesce(out -> 'capabilities' ->> 'can_view_penalties', 'null')
      || '/' || jsonb_array_length(out -> 'penalties')::text);

  -- An app admin sees them everywhere.
  perform set_config('request.jwt.claims',
    json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(null, uw);
  insert into public.zz_repcat_check (name, ok, detail)
  values ('an app admin sees the whole history',
    (out -> 'capabilities' ->> 'can_view_penalties')::boolean
      and jsonb_array_length(out -> 'penalties') = 2,
    jsonb_array_length(out -> 'penalties')::text);

  -- =========================================================================
  -- 3. An expired sanction no longer restricts, but stays in the record
  -- =========================================================================
  update public.penalties
     set starts_at = now() - interval '3 days',
         ends_at   = now() - interval '1 day'
   where id = pen_mute.id;

  select public.is_muted(g1, uw) into muted;
  insert into public.zz_repcat_check (name, ok, detail)
  values ('an expired mute no longer restricts', not muted, muted::text);

  perform set_config('request.jwt.claims',
    json_build_object('sub', ug, 'role', 'authenticated')::text, true);
  out := public.member_profile_summary(g1, uw);
  select (p ->> 'expired')::boolean into ex
  from jsonb_array_elements(out -> 'penalties') p
  where (p ->> 'id') = pen_mute.id::text;
  insert into public.zz_repcat_check (name, ok, detail)
  values ('the expired mute still shows, marked expired',
    ex is true and jsonb_array_length(out -> 'penalties') = 1,
    coalesce(ex::text, 'missing'));

  -- --- Clean up ------------------------------------------------------------
  delete from public.notifications_log where user_id in (ua, uo, ug, um, uw, ux);
  delete from public.penalties where target_id in (ua, uo, ug, um, uw, ux);
  delete from public.reports where reporter_id in (ua, uo, ug, um, uw, ux);
  delete from public.groups where id in (g1, g2);
  delete from public.app_admin_actions
   where target in (ua, uo, ug, um, uw, ux) or admin_id in (ua, uo, ug, um, uw, ux);
  delete from auth.users where id in (ua, uo, ug, um, uw, ux);
end;
$test$;

select n, case when ok then 'PASS' else 'FAIL' end as result, name, detail
from public.zz_repcat_check order by n;

drop table public.zz_repcat_check;