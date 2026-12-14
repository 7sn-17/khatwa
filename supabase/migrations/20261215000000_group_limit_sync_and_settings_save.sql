-- Group administration: a granted limit must be keepable, the caps must agree
-- with the product ceiling, and a settled request must never block a new one.
--
-- Reported by the owner, 2026-12-15:
--
-- 1. **A granted member limit could not be kept.** `update_group` refused any
--    `p_max_members` above 10, so once the app admin granted a group 25, every
--    later save of the settings form (which posts the whole form) failed with
--    `limit_requires_request` — even when the admin only changed
--    `pages_per_day`. That is also why a wird range could not be corrected: the
--    save that would have fixed it was refused for an unrelated field. The
--    check now allows keeping or lowering the limit the group already has; only
--    raising it above `max(10, current)` still needs a request.
-- 2. **The caps disagreed.** `request_member_limit` accepted 11..300 but the
--    table CHECK capped at 50, so a request above 50 died on a raw constraint
--    error, and the app admin could never grant above 50 even though the
--    product ceiling is 300. Both sides are now 11..300 / 2..300.
-- 3. **Repeatable requests.** The database was already right — the unique index
--    is *partial*, on `status = 'pending'` — and this migration states it as the
--    rule so it cannot regress: at most one pending request per group, and a new
--    one is allowed the moment the previous one is settled.
--
-- `groups.max_members` stays the single source of truth: `join_group_core`,
-- `public_groups_list.is_full`, `unban_member` and the admin overview all read
-- that column, so a granted limit is real on the very next read.

-- 1. Align the caps with the documented ceiling (300).
alter table public.member_limit_requests
  drop constraint if exists member_limit_requests_requested_limit_check;
alter table public.member_limit_requests
  add constraint member_limit_requests_requested_limit_check
  check (requested_limit between 11 and 300);

alter table public.member_limit_requests
  drop constraint if exists member_limit_requests_approved_limit_check;
alter table public.member_limit_requests
  add constraint member_limit_requests_approved_limit_check
  check (approved_limit between 2 and 300);

-- 2. At most one *pending* request per group; settled ones never block a new one.
drop index if exists public.member_limit_requests_one_pending;
create unique index member_limit_requests_one_pending
  on public.member_limit_requests (group_id)
  where status = 'pending';

-- 3. `update_group`: keep a granted limit, refuse only a *raise* past self-serve.
create or replace function public.update_group(
  p_group uuid,
  p_name text default null,
  p_pages integer default null,
  p_join_policy text default null,
  p_max_members integer default null,
  p_encourage boolean default null,
  p_bidding boolean default null,
  p_freeze boolean default null,
  p_ranking boolean default null,
  p_icon_name text default null,
  p_cover integer default null,
  p_picture_url text default null,
  p_start_page integer default null
)
returns public.groups
language plpgsql
security definer
set search_path to ''
as $function$
declare
  updated public.groups;
  clean_name text := nullif(btrim(coalesce(p_name, '')), '');
  cur public.groups;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into cur from public.groups where id = p_group;
  if cur.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  if p_name is not null
     and (clean_name is null or char_length(clean_name) not between 2 and 40) then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages is not null and p_pages not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;
  if p_start_page is not null and p_start_page not between 1 and 604 then
    raise exception 'invalid_start_page' using errcode = '22023';
  end if;
  if p_join_policy is not null
     and p_join_policy not in ('open', 'code', 'approval') then
    raise exception 'invalid_policy' using errcode = '22023';
  end if;

  -- A group admin self-serves up to 10. Above that is the app admin's decision
  -- (through a member-limit request), but a limit already granted must be
  -- keepable: refusing it here made every later settings save fail.
  if p_max_members is not null
     and p_max_members not between 2 and greatest(10, cur.max_members) then
    raise exception 'limit_requires_request' using errcode = 'P0001';
  end if;

  update public.groups g
    set name = coalesce(clean_name, g.name),
        pages_per_day = coalesce(p_pages, g.pages_per_day),
        -- `current_group_page` is the last page already handed out, so a
        -- "start from page N" is stored as N - 1. It is never 0 here because
        -- the parameter is validated above.
        current_group_page = case
          when p_start_page is null then g.current_group_page
          else p_start_page - 1
        end,
        join_policy = coalesce(p_join_policy, g.join_policy),
        type = case
                 when p_join_policy is null then g.type
                 when p_join_policy = 'open' then 'public'
                 else 'private'
               end,
        max_members = coalesce(p_max_members, g.max_members),
        encourage_on = coalesce(p_encourage, g.encourage_on),
        bidding_on = coalesce(p_bidding, g.bidding_on),
        freeze_on = coalesce(p_freeze, g.freeze_on),
        ranking_on = coalesce(p_ranking, g.ranking_on),
        icon_name = coalesce(p_icon_name, g.icon_name),
        cover = coalesce(p_cover, g.cover),
        picture_url = coalesce(p_picture_url, g.picture_url)
    where g.id = p_group and g.status = 'active'
    returning * into updated;

  if updated.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;

  -- The wird changed: today's unread range follows in the same transaction, so
  -- Today can never show the range the old settings produced.
  if p_pages is not null or p_start_page is not null then
    perform public.refresh_today_assignments(updated.id);
  end if;

  return updated;
end;
$function$;

revoke all on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) from public;
grant execute on function public.update_group(
  uuid, text, integer, text, integer, boolean, boolean, boolean, boolean,
  text, integer, text, integer
) to authenticated;

-- 4. The app admin may grant up to the product ceiling (300), not 50.
create or replace function public.review_member_limit_request(
  p_request uuid,
  p_status text,
  p_final_limit integer default null,
  p_message text default null
)
returns public.member_limit_requests
language plpgsql
security definer
set search_path to ''
as $function$
declare
  me uuid := auth.uid();
  req public.member_limit_requests;
  final integer;
  grp_name text;
  clean_message text := nullif(btrim(coalesce(p_message, '')), '');
  note text;
  kind text;
  payload jsonb;
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_status not in ('approved', 'rejected') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;

  select * into req
  from public.member_limit_requests
  where id = p_request
  for update;
  if req.id is null then
    raise exception 'request_not_found' using errcode = 'P0001';
  end if;
  if req.status <> 'pending' then
    raise exception 'request_not_pending' using errcode = 'P0001';
  end if;

  -- One note, collapsed and trimmed, or none.
  if clean_message is not null then
    note := nullif(btrim(regexp_replace(
      regexp_replace(clean_message, '[[:cntrl:]]+', ' ', 'g'),
      '[[:space:]]+', ' ', 'g'
    )), '');
  end if;
  if note is not null and char_length(note) > 280 then
    raise exception 'message_too_long' using errcode = '22023';
  end if;

  select name into grp_name from public.groups where id = req.group_id;

  if p_status = 'approved' then
    final := coalesce(p_final_limit, req.requested_limit);
    if final not between 2 and 300 then
      raise exception 'invalid_limit' using errcode = '22023';
    end if;

    update public.groups
      set max_members = final
      where id = req.group_id;

    kind := 'member_limit_approved';
    payload := jsonb_build_object(
      'group', coalesce(grp_name, ''),
      'limit', final,
      'message', coalesce(note, '')
    );
  else
    -- A rejection must say why.
    if note is null then
      raise exception 'reason_required' using errcode = '22023';
    end if;

    kind := 'member_limit_request_rejected';
    payload := jsonb_build_object(
      'group', coalesce(grp_name, ''),
      'message', note
    );
  end if;

  -- The group's admins only. One row per admin, deduped by the request and the
  -- admin so re-reading a decision can never queue it twice.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    a.user_id,
    req.group_id,
    kind,
    kind || ':' || req.id || ':' || a.user_id,
    (now() at time zone 'Asia/Damascus')::date,
    payload
  from public.group_admin_ids(req.group_id) a
  on conflict (dedupe_key) do nothing;

  update public.member_limit_requests
    set status = p_status,
        reviewed_at = now(),
        reviewed_by = me,
        approved_limit = case when p_status = 'approved' then final end,
        message = note
    where id = req.id
    returning * into req;

  -- The trail. One row per decision, written last so it can only exist for a
  -- decision that really happened.
  insert into public.app_admin_actions (admin_id, action, target, details)
  values (
    me,
    case
      when p_status = 'approved' then 'limit_approved'
      else 'limit_rejected'
    end,
    req.id,
    jsonb_build_object(
      'group_id', req.group_id,
      'group', coalesce(grp_name, ''),
      'current_limit', req.current_limit,
      'requested_limit', req.requested_limit,
      'granted_limit', case when p_status = 'approved' then final end,
      'message', coalesce(note, '')
    )
  );

  return req;
end;
$function$;

revoke all on function public.review_member_limit_request(
  uuid, text, integer, text
) from public;
grant execute on function public.review_member_limit_request(
  uuid, text, integer, text
) to authenticated;