-- Stage B.2 — bidding and freezes, verified against the live project.
--
-- What this proves (19 checks, all true on the live project):
--   * a bid extends the member's own portion and the whole group can see it
--     while it is still unfinished — the «مزايد ولم يُنهِ» state that the
--     leaderboard (completed bids only) cannot express;
--   * it **stays uncounted** until the member confirms the extra pages:
--     finishing the wird does not claim them, and `complete_bid` refuses before
--     the wird is finished (`finish_wird_first`);
--   * confirming it scores `(pages + bid pages) × 10`, pushes the member's own
--     pointer past the bid pages, and agrees with the leaderboard's `bid_pages`;
--   * a bid that counts can no longer be cancelled (`undo_wird_first`) —
--     undoing the wird first releases it, and that is the pre-existing
--     `on_completion_deleted` trigger doing it, which is why `undo_wird` was
--     deliberately left alone;
--   * the read is members-only, and a group with bidding switched off refuses a
--     bid (the switch the sheet has to explain);
--   * `my_freeze` reports the real price, and buying without points or using a
--     freeze you do not own are both refused.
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
  ua uuid := gen_random_uuid();   -- the admin
  ub uuid := gen_random_uuid();   -- the bidder
  uc uuid := gen_random_uuid();   -- an outsider
  g uuid := gen_random_uuid();
  ab uuid;                        -- b's assignment
  b public.bids;
  d date := (now() at time zone 'Asia/Damascus')::date;
  n int; ptr int; msg text; st text; fa timestamptz; pts int; nm text; mine boolean;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, last_sign_in_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at)
  values
    (ua,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
     'sb-bid-a@khatwa.test','x',now(),now(),
     jsonb_build_object('provider','google'),jsonb_build_object('full_name','أ'),
     now(),now()),
    (ub,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
     'sb-bid-b@khatwa.test','x',now(),now(),
     jsonb_build_object('provider','google'),jsonb_build_object('full_name','ب'),
     now(),now()),
    (uc,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',
     'sb-bid-c@khatwa.test','x',now(),now(),
     jsonb_build_object('provider','google'),jsonb_build_object('full_name','ج'),
     now(),now());

  insert into public.groups
    (id,name,type,join_policy,invite_code,pages_per_day,admin_id,bidding_on,freeze_on)
  values (g,'SB bids','private','approval','930001',5,ua,true,true);
  insert into public.group_members (group_id,user_id,role)
  values (g,ua,'admin'),(g,ub,'member');
  insert into public.daily_assignments
    (group_id,user_id,assignment_date,start_page,end_page,status)
  values (g,ub,d,1,5,'pending') returning id into ab;

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);

  -- ---- placing a bid ----------------------------------------------------
  b := public.place_bid(ab, 3);
  insert into t_check (name, ok, detail) values
    ('a bid extends the member''s own portion',
     b.extra_pages = 3 and b.status = 'active'
       and b.bid_start_page = 6 and b.bid_end_page = 8,
     'pages=' || b.extra_pages || ' range=' || b.bid_start_page
       || '-' || b.bid_end_page);

  select count(*) into n from public.group_bids(g);
  insert into t_check (name, ok, detail)
  values ('the group sees the pending bid', n = 1, 'rows=' || n);

  select gb.display_name, gb.is_me, gb.bid_status into nm, mine, st
  from public.group_bids(g) gb limit 1;
  insert into t_check (name, ok, detail) values
    ('the bid names its bidder and marks the caller',
     mine and nm = 'ب' and st = 'active',
     'name=' || coalesce(nm,'-') || ' mine=' || mine::text
       || ' status=' || coalesce(st,'-'));

  select coalesce(bid_pages, -1) into n
  from public.group_leaderboard(g, 'day', d) l where l.is_me;
  insert into t_check (name, ok, detail) values
    ('a pending bid is not in the ranking', n = 0, 'leaderboard bid_pages=' || n);

  -- ---- it counts only when the member confirms it ------------------------
  begin
    perform public.complete_bid(b.id);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('confirming a bid before the wird is refused', msg = 'finish_wird_first',
     'raised=' || msg);

  perform public.complete_wird(ab, 'sb-bid-key-0001', now());
  select b2.status into st from public.bids b2 where b2.id = b.id;
  insert into t_check (name, ok, detail) values
    ('finishing the wird does not claim the bid pages', st = 'active',
     'bid status=' || coalesce(st,'-'));

  perform public.complete_bid(b.id);
  select b3.status, b3.completed_at into st, fa
  from public.bids b3 where b3.id = b.id;
  insert into t_check (name, ok, detail) values
    ('confirming the bid completes it',
     st = 'completed' and fa is not null,
     'status=' || coalesce(st,'-') || ' at=' || coalesce(fa::text,'-'));

  select coalesce(sum(pages_points),0) into pts from public.points_ledger
  where group_id = g and user_id = ub and day = d and source = 'daily';
  insert into t_check (name, ok, detail) values
    ('a counted bid is scored with its pages (least(5,20) + 3 = 8)',
     pts = 8, 'pages_points=' || pts || ' (wird capped 10, bid 3 paid in full)');

  select personal_page_pointer into ptr
  from public.group_members where group_id = g and user_id = ub;
  insert into t_check (name, ok, detail)
  values ('the pointer advances past the bid pages', ptr = 8, 'pointer=' || ptr);

  select coalesce(bid_pages, -1) into n
  from public.group_leaderboard(g, 'day', d) l where l.is_me;
  insert into t_check (name, ok, detail) values
    ('a counted bid appears in the ranking', n = 3, 'bid_pages=' || n);

  -- ---- a counted bid cannot simply be cancelled --------------------------
  begin
    perform public.cancel_bid(b.id);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('cancelling a counted bid is refused', msg = 'undo_wird_first',
     'raised=' || msg);

  -- ---- undo releases it (the trigger, not undo_wird) ---------------------
  perform public.undo_wird(ab);
  select b4.status, b4.completed_at into st, fa
  from public.bids b4 where b4.id = b.id;
  insert into t_check (name, ok, detail) values
    ('undoing the wird releases the bid',
     st = 'active' and fa is null,
     'status=' || coalesce(st,'-') || ' at=' || coalesce(fa::text,'null'));

  select personal_page_pointer into ptr
  from public.group_members where group_id = g and user_id = ub;
  insert into t_check (name, ok, detail) values
    ('undo restores the pointer to before the portion', ptr = 0,
     'pointer=' || ptr);

  select count(*) into n from public.points_ledger
  where group_id = g and user_id = ub and day = d and source = 'daily';
  insert into t_check (name, ok, detail)
  values ('the released bid leaves the ledger', n = 0, 'rows=' || n);

  -- ---- who may read it, and the feature switch ---------------------------
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',uc,'role','authenticated')::text, true);
  begin
    perform public.group_bids(g);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a non-member cannot read the bids', msg = 'not_a_member',
     'raised=' || msg);

  perform set_config(
    'request.jwt.claims',
    json_build_object('sub',ub,'role','authenticated')::text, true);
  update public.groups set bidding_on = false where id = g;
  begin
    b := public.place_bid(ab, 2);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('a group with bidding off refuses a bid', msg = 'bidding_off',
     'raised=' || msg);
  update public.groups set bidding_on = true where id = g;

  -- ---- freezes -----------------------------------------------------------
  declare
    fb int; price int; cnt int; usedm boolean; canb boolean;
  begin
    select f.balance, f.price, f.active_freezes, f.used_this_month, f.can_buy
      into fb, price, cnt, usedm, canb
    from public.my_freeze() f;
    insert into t_check (name, ok, detail) values
      ('my_freeze answers the balance and the price',
       price = public.freeze_price() and price = 100 and cnt = 0 and not canb,
       'balance=' || fb || ' price=' || price || ' active=' || cnt
         || ' can_buy=' || canb::text);
  end;

  begin
    perform public.buy_freeze();
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('buying without points is refused', msg = 'not_enough_points',
     'raised=' || msg);

  begin
    perform public.use_freeze(g);
    msg := 'allowed';
  exception when others then msg := sqlerrm; end;
  insert into t_check (name, ok, detail) values
    ('using a freeze you do not own is refused', msg = 'no_freeze',
     'raised=' || msg);

  delete from public.groups where id = g;
  delete from auth.users where id in (ua, ub, uc);
end;
$test$;

select n, name, ok, detail from t_check order by n;
