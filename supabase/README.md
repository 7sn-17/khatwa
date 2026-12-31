# Backend (Supabase)

Project `khatwa` — ref `nauuumdjpdqnqgcdtwkb`, region `eu-central-1`.
Supabase is the only source of truth (PRD §4). Firebase is FCM/Analytics/
Crashlytics only; never Firestore, never Firebase Auth.

## Layout

- `migrations/` — the authoritative schema, applied to the remote project.
  Files are named `<remote-version>_<name>.sql`; keep them in sync with what is
  deployed.
  > **Environment reality (checked 2026-12-11).** Migrations are applied as SQL
  > through the MCP `execute_sql` tool, which does **not** write the project's
  > `supabase_migrations.schema_migrations` history table. That table therefore
  > stops at `20261210141340` while the schema itself is current — every object
  > the newer files create is present (columns, functions, grants, policies). The
  > repo's files are the source of truth and a fresh install runs them all in
  > order; the history table is a CLI artifact, not the record of truth here.
- `functions/delete-account/` — the Edge Function that deletes a user's account
  (transfers admin first) — or, for an app admin, one named account: the data
  through `admin_delete_account`, the auth user with the service role. Deployed
  to Supabase (v3).
- `functions/send-notifications/` — the only thing that talks to Firebase: it
  drains the `notifications_log` queue over FCM HTTP v1. Deployed to Supabase.
  Its Arabic `render` switch is covered by `render_test.mjs` (Node's built-in
  runner: `node --test supabase/functions/send-notifications/`), which also fails
  if a kind the `notifications_log` type `CHECK` allows has no render case. CI
  runs it in the `verify` job.
- `functions/imagekit-auth/` — mints a 30-minute ImageKit upload signature for a
  signed-in user (HMAC-SHA1 of `token + expire`). The app uploads straight to
  ImageKit; the private key stays in `app_secrets`. Deployed to Supabase.
- `tests/` — SQL verification scripts (`phase_1_*`) runnable with the Supabase
  MCP `execute_sql` tool or `psql`.
  > **Edge Functions are deployed through the MCP tool** (`deploy_edge_function`),
  > which versions them: `send-notifications` is at **v36** (it addresses FCM by
  > **Firebase Installation ID** — `message.fid`, not the deprecated
  > `message.token` — and delivers a row that cannot be pushed into the inbox
  > instead of losing it: no registered device, a dead FID FCM answers
  > `NOT_FOUND` for, or retries exhausted; it also renders the weekly summary,
  > the personal milestones and the app-admin warning, corrects the retry guard
  > to read `row.attempts`, and delivers a `push_enabled = false` row without
  > calling FCM; v26 added `streak_broken`/`group_broken`; v27 switches pushes
  > to the fresh `khatwa_activity_v2` MAX channel for heads-up delivery; v28
  > adds the `verification_badge` grant/change/removal text; v29 added
  > `admin_transferred`/`group_migrated`; v30 adds app-admin `report_received`
  > group/global copy, per-type `penalty` notices with amount/duration, and
  > names «إدارة التطبيق» for `app_warning`; v33 adds bid-addition wording;
  > v34 removes the retired daily-winner and weekly-summary render cases and
  > keeps the 2026-12-31 rules). The version
  > and `verify_jwt` setting are shown by `list_edge_functions`; a deployed
  > change must be made **with** the deploy, never by editing the repo file
  > alone, or the repo and the live function disagree.
  >
  > **`send-notifications` must be deployed with `verify_jwt: false`**, and
  > `supabase/config.toml` now pins that setting (the repo previously kept it
  > nowhere, which is how drift went unnoticed). The database calls it from
  > `poke_notifier()` with no `Authorization` header; with verification on, the
  > gateway answers `401 UNAUTHORIZED_NO_AUTH_HEADER` and **nothing** is
  > delivered. A v21 redeploy on 2026-12-15 00:19 turned it on by accident and
  > every push stopped until 2026-12-18 (rows `pending`, inbox empty; see the
  > incident note in the notifications section below).

## Referrals (2026-12-13)

`profiles.referral_code` (four characters, unique, assigned by a trigger, with the
column's `CHECK` as the rule),
`referrals` (keyed by `invitee_id`, so a member is referred once by construction;
`inviter_id` is `on delete set null`, so a deleted inviter never takes the
invitee's history with it), and two client RPCs: `my_referral_stats()` answers the
caller's code, how many friends joined and how many became readers;
`enter_referral_code(code)` links, pays **both** sides `referral_points()` (5)
through a `points_ledger` row of source `referral` (recomputed from the table, so
a replay pays once) and tells both members — all in one transaction. It refuses
`invalid_code`, `own_code` and `already_referred`.

A referral is confirmed by the invitee's **first finished wird** (a trigger on
`completions`), and only confirmed referrals move `global_totals.invitations`:
the invitations board ranks readers, not codes. `streak` (best current personal
streak across the member's groups) and `invitations` are indexed columns on
`global_totals`, so `get_global_leaderboard` and `my_global_rank` take all five
sorts and every row carries both numbers.

**One invitation, and the app can see it** (2026-12-13):
`profiles.has_redeemed_invite` is the anti-cheat flag — true once, monotonic,
written by `enter_referral_code` in the same transaction as the link, and
reported by `my_referral_stats()` so the Settings gift draws as a checkmark
instead of a form the server would refuse. It is not the only guard: the RPC
asks the flag **and** the `referrals` row (and the primary key is the third), so
no path can pay a member twice. A `before update of has_redeemed_invite` trigger
(`protect_redeemed_invite_flag`, SECURITY INVOKER, like `is_app_admin`'s) refuses
a client that tries to clear it — on top of the table's own grants.

`20261213012000_referrals.sql`, `20261213014000_referral_counter_guards.sql`,
`20261213015000_referral_trigger_privileges.sql`,
`20261213016000_invite_redemption.sql`,
`20261213017000_referral_code_4.sql` (the code became **four** characters, like a
group's: the generator, the column's CHECK, a one-pass re-mint of the codes
already handed out, and the RPC's validation — a previously shared code stops
working, which is the price of the shorter shape); proven live by
`tests/referrals.sql` and
`tests/stage_e_invite_redeem.sql` (a valid code, a second code refused, a
self-redeem refused, an unknown code refused, and the flag un-writable from a
client).

## Group invite codes are four characters (2026-12-13)

`generate_invite_code()` mints **four** uppercase letters/digits — the one
generator `create_group`, `regenerate_invite_code` and the admin restore paths
all call — the column's CHECK is the rule, the six-digit codes that already
existed were re-minted once, and `join_group_by_code` trims and uppercases what
it is given. `20261213013000_group_codes_4.sql`.

## The reading position (2026-12-13)

`reading_positions` (one row per account: `page`, the moment the member turned
to it, and when the server heard) is **private** — RLS on, revoked from `anon`
and `authenticated` — and two RPCs are the only way in:
`my_reading_position()` answers the caller's page (or no row), and
`set_reading_position(page, when)` keeps a navigation only when it is newer than
what is stored, capping the claimed moment at the server's `now()` so a fast
clock cannot claim the future, and always answers the row that won so a device
that had fallen behind can adopt it. It does not live on `profiles` on purpose:
that row is readable by everyone who shares a group, and a reading position is
nobody else's business.
`20261213010000_reading_position.sql` and
`20261213011000_reading_position_clock_clamp.sql`; proven live by
`tests/reading_position.sql` (11 checks).

## Mazayada sessions (2026-12-13)

`bids` is the session store: one row per session, several a day.
`20261213000000_mazayada_sessions.sql` drops `bids_one_per_assignment`, adds
`started_at` and a partial-unique `idempotency_key`, and reworks
`place_bid`, `group_bids` (one row per bidder, plus `counted_pages`),
`undo_wird`/`on_completion_deleted` and `recompute_day_points` (the day's
sessions summed, still capped at ten).
`20261213001000_mazayada_complete_and_pledge_follow.sql` adds
`record_mazayada_session` (what the reader really showed, filtered to what is
new, idempotent per key) and `complete_mazayada` (every open session at once),
and makes a measured session shrink an open pledge past what was read.
`complete_bid(uuid)` is untouched: the released app calls it.
`20261213003000_mazayada_uncapped_points.sql` then removed the mazayada's
daily cap (owner, 2026-12-13): `pages_points` is `least(the wird's own pages,
20) + bid_pages`, every session page paid, and the migration recomputes the
groups that have an assignment today so the rule in force scores the day.
`20261213004000_wird_cap_20.sql` raised the *wird's* own cap from 10 to 20 the
same day, so a usual portion (a page a point) is paid in full and only a very
heavy one is clamped. Finished days are never re-scored by either.
Proven by `tests/mazayada_sessions.sql` (21 checks) and the updated
`tests/phase_4_points_bids_freeze.sql`; see `docs/mazayada-sessions.md`.

## Applying changes

With the Supabase CLI on a machine that has it:

```bash
supabase link --project-ref nauuumdjpdqnqgcdtwkb
supabase db push                     # apply migrations/
supabase functions deploy delete-account
```

Or use the Supabase MCP tools (`apply_migration`, `deploy_edge_function`) from
an agent session — that is how the Phase 1.1 migrations were applied.

## App secrets (`app_secrets`)

Server-only values (currently the ImageKit key pair and URL endpoint). RLS is
on with **no policies** and every privilege is revoked from `anon` and
`authenticated`, so only the service role — used inside Edge Functions — can
read it. Rows are inserted out-of-band (dashboard SQL editor or MCP
`execute_sql`), never by a migration and never from the app. See
`docs/SETUP.md` §9.

## Stage B — the Today screen reads real data (`my_week_summary`)

`my_week_summary(group)` returns the caller's last seven `Asia/Damascus` days in
one group as `(day, status, pages_read, points)`, oldest first — the Today
screen's week strip and today's points. It exists because `points_ledger` is
private (no grants to `authenticated`) and `daily_assignments` has one row per
day but no week view. It is `SECURITY DEFINER` and filters by `auth.uid()`, so a
caller can only ever read their own rows. `status` is the `daily_assignments`
value (`completed`, `pending`, `missed`, `frozen`) or `none` for a day with no
row (before the 06:00 distribution, or before the member joined); `pages_read`
and `points` come from the ledger, so both stay 0 until the day is scored. The
rest of Stage B reuses the existing RPCs (`my_today_assignment`,
`group_day_view`, `my_points_balance`, `group_leaderboard`).

`my_groups_today()` is the same idea for the groups card: one row per group the
caller belongs to, with `member_count` and `done_count` for the Damascus day, so
the "5/8 أنهوا" tag on every tile comes from a single small call. Reading it with
`group_day_view` would be one request per group, which the free-plan rules
forbid.

Both were checked against the live project by impersonating a real member (the
JWT claim set in a transaction): `my_week_summary` returned exactly seven rows,
oldest first, with the member's own history — a completed two-page day showing
`pages_read = 2, points = 80` (2 × 10 + 40 speed + 20 before noon, the PRD §10.4
rule), and today correctly `pending` — and `my_groups_today` returned that
member's group with the same picture (`member_count = 1, done_count = 0`).

### The members tab's «أنهى HH:MM» is a server fact

`group_day_view(group)` gained one output column, `finished_at` — the
assignment's `completed_at` formatted in the `Asia/Damascus` zone as `HH24:MI`,
null while the member has not finished. The members list and the ranking show it
beside a finished member, so that label is the server's clock and never the
device's (AGENTS.md: the server's Damascus time is the only time authority). It
rides the row the screen already reads: no extra call and no extra row. Pinned by
`supabase/tests/stage_b1_group_day_view.sql` (7 checks).

### The roster read is a gate, not a window

`group_day_view` now also answers "how many times have I nudged this member
today" (`nudges_today`). Those rows belong to the *recipient*, whose RLS a member
may not read, so the function became `SECURITY DEFINER` and took over the
boundary RLS used to give it: its `where` clause carries
`public.is_group_member(p_group)`, so a caller sees a roster only for a group they
are in — and a privileged caller with no JWT identity sees nothing, which the
suite now pins. `search_path` stays pinned to `''`, and the grants are re-issued
explicitly. The column rides the read the screen already makes (no extra call),
which is what lets «شجّعه» show «شجّعته» at the 2-a-day limit before the tap
rather than after a refusal.

### `my_stats` — the member's own run of days

The Statistics screen charts the member's own history: a week, four weeks or six
months of pages and points, a 28-day heatmap, and a consistency figure.
`my_stats(days)` returns one row per Damascus day, oldest first, `days` clamped
to 1..366 (default 180), carrying that day's status, `pages_read`, `points`,
whether a freeze protected it, and — since 2026-12-13 — the day's **breakdown**:
`wird_points`, `speed_points`, `bid_points` and `bonus_points`, which is what
the Statistics screen's «تفصيل نقاط اليوم» card shows. It is a breakdown of what
was *paid*: the ledger's `pages_points` holds the whole page part (the wird's own
+ the mazayada's), so `bid_points` is stored on the row
(`20261213005000_points_breakdown.sql`) and the wird's own part is
`pages_points - bid_points`; rows written before the mazayada lost its cap were
backfilled with what they really paid (`least(bid_pages, 10)`). The shape grows,
so the function is dropped and recreated — a client that reads it by name is
unaffected. It carries the same rows for **every** group the caller belongs to,
since Statistics is personal (`my_week_summary(group)` is the per-group one). It is
`SECURITY DEFINER` and filters on `auth.uid()` because `points_ledger` is
private, and it excludes `source = 'freeze_purchase'` rows: a purchase is not
reading. A day with no assignment reads `none / 0 / 0 / false`, never a gap.

**Cost:** one read of ≤ 366 rows, the caller's own rows only, once per Statistics
open. No polling, no per-series call. Verified live:
`supabase/tests/stage_b1_my_stats.sql`, 12 checks.

### A group's look has real columns

`groups` gains `icon_name`, `cover` and `picture_url`, and `update_group` accepts
all three — each null meaning "leave unchanged". Before this, `uiGroup()` derived
the tile from the group id's hash, so the look a member picked in Create Group
died on the next server read. `uiGroup()` now prefers the stored values and keeps
the hash only as a fallback, so a group created before this migration keeps a
stable look. The columns are constrained: a 40-character icon name, a `cover`
index inside the app's palette, and an `https://` picture URL of at most 500
characters. `update_group`'s argument list changed, so the old signature is
dropped first — two same-named overloads would make PostgREST ambiguous (a bug
that already bit this project once). The grants are re-issued explicitly
(`revoke … from public, anon`, `grant … to authenticated`) because a recreated
function starts closed under Stage B's default privilege. Verified live:
`supabase/tests/stage_b1_group_identity.sql`, 11 checks.

### The group streak has one home (`groups.group_streak`)

`streaks` used to carry **both** streaks on one row per member, so the
group-level number was copied onto every member's row and rewritten for all of
them on every recompute. Two consequences: a member who joined after the last
recompute kept the column default `0` (so reading "the group streak" from that
table needed `max()` to stay honest), and `group_day_view` joined `streaks` once
per member to read a single group-wide value.

It now lives on the group row — `groups.group_streak`, with
`last_group_success_date` (which was written and never read) — and only
`recompute_streaks` writes it. `streaks` keeps personal data only.

- **Write:** the group's member rows are written once per recompute instead of
  twice, plus one group row — fewer row versions, not more.
- **Read:** `group_day_view` lost its per-member `streaks` join.
- **Read, in the app:** the Today card reads the streak from the `groups` row it
  already fetches with the group list, so the card costs exactly what it did
  before. `my_groups_today` is untouched.
- **One writer, one value:** the card and the group screen cannot disagree, and
  there is no stale per-member copy left to be honest about.

Verification: `tests/stage_b_group_streak.sql` — the four outcomes plus the trap
the old design had. Run against the live project on 2026-12-10, all ten checks
`ok = true`: a new group reads a real `0` · three successes read `3` · a frozen
day stays `3` · a break returns `0` · only days after the break count (`2`) · a
member who joined after the recompute reads `2`, not a stale `0` · the card and
the group screen read one number · `streaks.group_streak` is gone ·
`groups.group_streak` exists.

## Stage B — the Groups tab discovers real public groups

The Groups tab (المجموعات) is discovery, not "my groups" (those are on Today).
It reads `public_groups_list`, which Phase 5 already defined and nothing used.

- **One small paged call for the whole page** (`p_limit` default 30, clamped to
  50 server-side), never one call per card: `member_count`, `is_member` and
  `is_full` ride along on each row, so nothing grows with the number of cards.
- **The group's own look rides along too** (`cover`, `icon_name`,
  `picture_url`), so a card in Discover draws exactly the tile Today and My
  Groups draw for the same group: the uploaded picture first, then the chosen
  gradient + icon. Without those columns discovery had to invent a gradient and
  a glyph from the id, and the same group looked different on different tabs
  (migration `20261212230000_group_look_consistency.sql`).
- **The invite code never leaves the server** — the function's result has no
  such column, and neither does `join_public_group`.
- **`is_member` / `is_full` are the server's answers**, so the card does not
  re-derive a rule it does not own. The prototype's list was static seed data
  and had no "already a member" state; a real one needs it, because showing
  «انضم» on a group you are in is a lie. So the same pill carries the real
  state: «انضم» (tap joins through `join_public_group`, and the pill counts
  while the server answers), «عضو» (tap opens the real group screen), and
  «ممتلئة» for a group that is already full — where the tap says the server's
  own sentence instead of sending a request that is certain to be refused.
- **Joining is a real server call** from both places that offer it (the Groups
  tab and Today's empty state), through `MyGroups.joinPublic` / `join`, and the
  created/joined group becomes the shown one. A join invalidates the discovery
  page, so the card the caller just joined flips to «عضو».
- **Create is real too.** The create screen collects name, pages and privacy;
  the screen behind it owns the server call (`MyGroups.create` with the type and
  join policy the three privacy chips map to), so a refusal ends in one honest
  sentence instead of a group that does not exist. The create screen's own
  polish (preview, picture/icon, showing the generated code, moving its success
  popup behind the server answer) is the Create Group task.

Verification: `tests/stage_b_public_groups.sql` — run against the live project on
2026-12-10, all fifteen checks `ok = true`: a public active group is
discoverable · a private one is not · an ended one is not · a caller the group
banned does not see it · `member_count` is the real count · a non-member reads
`is_member = false` and a member reads `true` · ten members make a group full
and two do not · a banned row neither counts towards `member_count` nor towards
the limit · no public-group function returns the invite code · a private group
cannot be joined through the public door (`not_public`) · joining twice leaves
one membership · after joining, the same row says member · `p_limit` is
honoured.

## Stage B — the group's feature switches are real (PRD §6.4)

`groups` now carries four switches — `encourage_on`, `bidding_on`, `freeze_on`,
`ranking_on` — all defaulting to `true`. The owner asked for them because a group
may simply not want a feature, and because a disabled feature is also the
cheapest way to keep the free tier free: no notification, no leaderboard, no
write.

- **The server enforces it, not the app.** Guard triggers refuse the write the
  feature would have produced: an **active** bid (`bidding_off`), an
  encouragement notification (`encourage_off`), a freeze **used** on that group
  (`freeze_off`). A bid placed before the switch was turned off can still be
  completed or cancelled, so switching bidding off never strands anyone.
- **Buying a freeze stays personal.** It is the member's own resource (one a
  month, one stored); the switch only refuses *using* it on that group.
- **`set_group_settings(group, encourage, bidding, freeze, ranking)`** is the
  admin's write — admin only, `not_admin` otherwise. A null argument leaves a
  switch as it is. The app reads the four columns off the group row it already
  fetches, so a disabled feature is hidden without another call, and the admin
  settings screen sends one small call per flip (never a list refetch).
- **The menu entry is admin-only:** "Group Settings" appears in the group
  screen's three-dots menu only for the group's admin, against the group row's
  `admin_id` (it used to read the prototype's store, so a real group could never
  reach its own settings).

Verification: `tests/stage_b_group_feature_switches.sql` — run against the live
project on 2026-12-10, every check `ok = true`: a new group has all four on · a
member cannot flip them (`not_admin`) · the admin can · a bid while bidding is
off (`bidding_off`) · an encouragement while it is off (`encourage_off`) · using
a freeze while it is off (`freeze_off`) · a bid placed earlier is never stranded
· switched back on, the same writes pass again.

## Stage B.2 — bidding: two steps, and the read behind it

Bidding was already written server-side — `place_bid`, `complete_bid`,
`cancel_bid`, the feature guard, and `recompute_day_points` counting only
`status = 'completed'` bids — and it is a **two-step on purpose**:

- finishing the wird marks the member's own portion done; the bid pages are pages
  they still have to read, so `complete_bid` refuses until the wird is finished
  (`finish_wird_first`);
- the bid's `completed_at` is therefore a **later** moment, which is exactly what
  `recompute_day_points` anticipates when it takes
  `greatest(a.completed_at, coalesce(b.completed_at, a.completed_at))` as
  `finished_at`: the speed rank belongs to whoever finished the *whole* reading,
  bid pages included;
- confirming the bid is what pushes the member's own `personal_page_pointer` past
  the bid pages, and what makes those pages count.

The design already has both steps (the done box's own «أنهيت المزايدة» button with
its gold overlay), so nothing server-side needed changing. An earlier draft of
this work made `complete_wird` complete the bid; that would have claimed pages the
member had not read yet, and made the `greatest` above pointless. The live checks —
and that `greatest` — are what caught it.

**What was missing is the read.** `group_leaderboard` answers `bid_pages` for
*completed* bids over a period, so it cannot express «مزايد ولم يُنهِ» — the state
the bidders row and the dashed badge exist for — and it carries no bid id, so a
member could not change or cancel their own bid. `group_bids(group)` returns
**today's** bids in both states, with the bidder's name, the bid's own range and
`is_me`, members only: the bidders row, every badge and the member's own bid in
one tiny read (one row per bidder today, on `bids (group_id, day)`).

**Undo already handled it.** `undo_wird` deletes the completion, and the
pre-existing `on_completion_deleted` trigger returns a counted bid to `active`,
pulls the pointer back to `start_page - 1`, and recomputes streaks and day points.
A second release inside `undo_wird` would only fight that trigger.

## Batch 3/4 — bidding after the wird, the roster's switch, and the late dispatcher

Migration `*_batch_3_4_server_fixes.sql`, applied and proven live
(`supabase/tests/batch_3_4_server_fixes.sql`, 14 checks). Four small corrections,
each a real bug the app could reach:

- **`place_bid` no longer refuses a finished wird.** The old guard raised
  `already_finished` when the day's assignment was `completed`, which is
  backwards: bidding is *extra* reading and the user still reads daily, so a
  member who has already read today's pages may perfectly well commit to more of
  them — and the app's fourth wird state (wird done, bid pending) needs the
  server to accept it. What stays refused is unchanged: the assignment must be
  the caller's (`not_your_assignment`), today's (`not_today`), and not past page
  604 (`khatmah_complete`). `complete_bid` keeps its own `finish_wird_first`: a
  bid is *placed* after the wird, but only *completed* once the wird is done.
- **`group_day_view` answers `can_nudge` again.** The Stage D rewrite (owner →
  admins → members ordering) dropped the column Stage C had added, so the nudge
  button lost the recipient's own «التشجيعات» state. It is back as
  `public.notification_allowed(m.user_id, 'nudge')` — one boolean per row, no new
  join, the same ordering as the rest of the roster.
- **The wird is announced only to members who still owe it.**
  `enqueue_wird_notifications` gained `and a.status = 'pending'`, so a late
  catch-up run (the 06:00 run was missed and this is the 09:00 one) no longer
  tells a member who finished hours ago «وردك جاهز».
- **The dispatcher prunes again after it enqueues.** `dispatch_notifications`
  runs `prune_notifications` a second time, immediately after the enqueues: the
  first prune can only judge rows that already exist, and the enqueues create the
  day's rows *after* it — so without the second pass a fresh `wird` row for a
  member who finished in between would sit `pending` and go out. The enqueue
  filter above is the first line of defence; the second prune is the belt.
  Both passes also take their ten-day retention batch, which is what keeps the
  window cheap to hold (*Notification retention*, below).

One edge-function fix travels with it: `send-notifications` read a `attempts`
that does not exist (the row field is `row.attempts`), so the retry branch could
never see the attempt count. It is corrected in the repo and **redeployed as
v14** (which also carries the `app_warning` render below and the app-admin
warning's copy).

A second migration in the same batch, `*_batch_3_4_app_admin_warning.sql`, adds
the app admin's **written warning** to one user — the panel could ban but not
speak:

- `warnings.group_id` becomes **nullable**: an app-admin warning belongs to no
  group, and every group read filters on `group_id`, so a null only ever means
  "the platform told this member something".
- `admin_warn_user(p_member, p_body)` joins the app-admin surface: the `forbidden`
  guard first, then `cannot_warn_self` / `cannot_warn_app_admin` / `user_not_found`
  and the body rules (`body_required`, `body_too_long`, sanitised to 1–300
  characters). It writes one insert-only `warnings` row, appends one
  `app_admin_actions` row (`warning_sent`) and queues one `app_warning`
  notification (`send-notifications` renders «تحذير من إدارة التطبيق» + the
  admin's words, verbatim). `notification_pref_kind`
  maps `app_warning` to `null`, so no switch owns it and it is always delivered.
- Both check constraints widened: `notifications_log_type_check` accepts
  `app_warning`, `app_admin_actions_action_check` accepts `warning_sent`.
- Applied and verified live by `supabase/tests/batch_3_4_app_admin_warning.sql`
  (**9 checks**, see the suite table); `send-notifications` v14 carries the
  `app_warning` copy.

## Pre-launch audit — the closed-day guard and the delete-path indexes (2026-12-12)

Migrations `*_audit_launch_hardening.sql` and `*_audit_launch_indexes.sql`,
applied and proven live (`supabase/tests/audit_launch.sql`, **25 checks**).

- **A closed day cannot be reopened.** `complete_wird` trusted any
  `p_client_time` that fell on the assignment's own day, so a client could send
  a backdated time for an assignment from days ago and take that day's points
  and streak. It now refuses an assignment older than **yesterday** (Damascus)
  with `wrong_day` — the sentence the app already shows for a day that has
  ended. Yesterday stays reachable because the offline queue legitimately syncs
  a finish claimed before midnight (PRD §16.15); the app's `_sync` drops an
  entry the server refuses, so a stale queue item is discarded, never retried
  forever.
- **The nightly prune can use an index.** `prune_group_events` deletes
  `order by created_at limit 5000`, but the log's only index led with
  `group_id`, so every run seq-scanned and sorted the whole table.
  `group_events_created_idx` fixes it; `group_log` keeps using the existing
  `(group_id, created_at desc, id desc)` index.
- **Three cascade deletes were unindexed.** `group_events.actor_id` (set null),
  `leaderboard_days.user_id` and `suggestion_likes.user_id` (cascade) each
  seq-scanned their child table when an account was deleted. All three now have
  a leading index. The remaining unindexed foreign keys point from tables that
  hold a handful of rows per group (warnings, announcements, freezes,
  member-limit requests), where an index costs more in writes than it saves.

## Batch 7 — «رأيك مسموع»: the suggestions board

Migration `*_batch_7_suggestions.sql`, applied and proven live
(`supabase/tests/batch_7_suggestions.sql`, 29 checks).

- **Two tables and one counter.** `suggestions` holds the text, the category,
  the state and a **denormalised** `likes_count`; `suggestion_likes` holds one
  row per member per suggestion, and a trigger moves the counter. Three partial
  indexes cover the four reads the board makes.
- **No sender anywhere.** There is no `author_id`, `user_id`,
  `created_by`, `sender_id` or `is_anonymous` column, and no read returns a
  name, a photo or a date: `created_at`/`completed_at` are for ordering only.
- **RPC-only, so the server is the guard.** Both tables are revoked from
  `anon`/`authenticated` with RLS on. `list_suggestions`, `get_suggestion_stats`,
  `create_suggestion` and `toggle_suggestion_like` are for any signed-in member;
  `admin_set_suggestion_status`, `admin_delete_suggestion` and
  `admin_restore_suggestion` open with the `forbidden` guard.
- **Delete is soft and undoable.** `deleted_at`/`deleted_by` hide the row from
  every public read while the undo still has its state and its likes; the delete
  and the undo each append a row to the insert-only `app_admin_actions`.
- **The creation limit stores no identity.** `suggestion_sends` is keyed by
  `md5(member || Damascus day)`, pruned on every create, and ten a day is the
  cap — no row names a person and an old key cannot be matched to a new one.

## Batch 6 — the wird settings reach the wird

Migration `*_batch_6_wird_settings.sql`, applied and proven live
(`supabase/tests/batch_6_wird_settings.sql`, 8 checks).

- **`update_group(start_page)` is real now.** It had no parameter for the
  group's "start page", so the settings screen's stepper was a control that
  wrote nothing. The page is stored as the group's pointer
  (`current_group_page = p_start_page - 1`), which is what the 06:00 pass and
  the winner settlement already use.
- **A change to `pages_per_day` or the start page recomputes today's pending
  assignment in the same transaction** (`refresh_today_assignments`), so Today
  cannot keep showing the range the old settings produced. Completed, missed
  and frozen rows are the day's history and are never rewritten.
- **`refresh_today_assignments(g)` is internal**: it writes other members' rows
  for any group, so it is granted to no client role; `update_group` runs it
  under its own `is_group_admin` guard.
- **`group_wird_effect(g)`** answers the one question the screen must not
  guess: today's page count, the page the next wird starts from, how many of
  today's rows are still pending, and `applied_today` (a pending row existed,
  so the change is live today — otherwise it applies from tomorrow). Guarded by
  `is_group_admin`.
- **`finalize_group_day` lands the pointer on the day's own `due_end_page`**
  instead of `pointer + pages_per_day`. The two agree while the settings were
  unchanged all day; they differ exactly when an admin raises the count after
  the day settled, and there the old arithmetic skipped every page in between.

## Batch 5 — the app admin can delete an account

Migration `*_batch_5_admin_delete_account.sql`, applied and proven live
(`supabase/tests/batch_5_admin_delete_account.sql`, 12 checks).

- **`admin_delete_account(target)`** joins the app-admin surface: the
  `forbidden` guard first, then `cannot_delete_self`,
  `cannot_delete_app_admin` and `user_not_found`. It appends one
  `app_admin_actions` row (`user_deleted`) **before** removing anything, then
  leaves every group the target was in exactly the way `leave_group` leaves
  one — today's pending assignment dropped (so the removal is not a miss), the
  membership and streak removed, a group left with nobody deleted, and a group
  the target owned **handed to its oldest remaining member** before the pointer
  moves. That hand-over is explicit because the owner-succession trigger only
  runs when the *group* row changes; a membership delete alone would leave a
  group whose `admin_id` names nobody. The profile delete then cascades the
  rest.
- **The auth user is a second step, by design.** The RPC cannot touch
  `auth.users` (only the service role may), so the `delete-account` Edge
  Function gained an app-admin branch: with `{ "user_id": "…" }` in the body it
  calls the RPC **as the caller** (the guard still lives server-side, never in
  the function) and then removes the auth user with the service role. The self
  path is unchanged, and an empty body still means "delete me".
  `delete-account` is now at **v3**.
- **One refusal of note:** the panel offers the action for anyone but the caller
  and another app admin — and the server refuses both regardless. A deleted
  account's group is never left ownerless, because a group with no members is
  removed rather than inherited.

## Stage D.3 — the push tiers, the balanced formula, and the global board

Migration `*_stage_d3_tiers_ranking_global.sql`, applied and proven live
(`supabase/tests/stage_d3_tiers_ranking.sql`, 33 checks).

| Piece | What it is |
| --- | --- |
| `groups.max_members` | The ceiling is **300** (was 50). The check, `admin_set_group_limit`, `request_member_limit` and `review_member_limit_request` all moved together; self-service (`update_group`) stays 2–10. |
| `push_tier(members)` | The one place the tiers live: 1 → 1–10, 2 → 11–30, 3 → 31–100, 4 → 101–300. |
| `enqueue_friend_finished` | Tiers 1–2: the day's first three finishers push. Tiers 3–4: nobody is pushed, every row is still written in-app. |
| `place_bid` | Tier 1: every bid pushes the whole group. Tiers 2–4: the day's first three bids push, the fourth on pushes nobody. The ordinal is counted before the notice is written, and the dedupe key still gives one notice per bidder per day. |
| `recompute_day_points` | **Historical Stage D3 formula** (superseded by Ranking V2/V3 above): `(billable + bid pages) × 10`, +30 before noon in Damascus, +50 for a completed bid. Backlog pages now count like the rest of the completed assignment. `finish_rank` is stored and shown, never scored. |
| `global_points_days` | One precomputed row per member per day (points and pages across **every** group), written by the same statement as the ledger, so it can never disagree with it. |
| `global_totals` | One row per member: all-time points, pages and **khatmahs**, reconciled nightly by `refresh_global_totals()` (00:25 Damascus) and moved at once for the khatmah count by a trigger on `khatmah_members`. |
| `get_global_leaderboard(sort_by, period, limit, offset)` | Three sorts: `total_points`, `khatmahs`, `periodic_points` (with `day`/`week`/`month`). The first two are one indexed read; the third aggregates `global_points_days`. `place` is the true global place even for one page (the window runs before LIMIT). `my_global_rank` answers the same three for the caller's own line. |
| `khatmah_members` | Who was in the group when a round was archived, filled by an `AFTER INSERT` trigger on `khatmahs` so every path that closes a round is covered. `user_completed_khatmahs(user)` counts it, allowed for the member, a group-mate, and the app admin. |

## Stage D.2 — the app-admin dashboard, and the cost guards it needed

Migration `*_stage_d2_admin_dashboard.sql`, applied and proven live
(`supabase/tests/stage_d2_admin_dashboard.sql`, 29 checks).

| Guard | What it is |
| --- | --- |
| `groups.member_count` | A cached count, maintained by an `AFTER` trigger on memberships, so a group list — the dashboard's and any future one — never runs a count per row. |
| `admin_stats` | **One row** of headline numbers. Users, groups and completed khatmahs are cheap counters moved by triggers on `profiles`, `groups` and `khatmahs`; pages are recomputed by `refresh_admin_stats()`, which the nightly `khatwa_admin_stats` job runs at 00:15 Damascus. The dashboard reads that row and no history. |
| `recompute_day_points` | Rewritten to write **only what changed** (`on conflict … do update … where … is distinct from`) and to prune what no longer belongs, instead of deleting and re-inserting a whole group-day. |
| `leaderboard_days` | One row per member per day — the precomputed ranking. Written by the same statement as the ledger, so today's board is right without a per-request compute; `group_leaderboard` reads it for day, week and month. |
| `user_ip_addresses` | One row per member per address they were seen at, written when the device registers. Never returned, never displayed. |

The dashboard's RPCs, each opening with the `forbidden` guard and each audited in
`app_admin_actions` where it is a decision:

- `admin_stats_get()` — the one stats row.
- `admin_groups_list(search, limit, offset)` — one page, server-side search,
  reading `member_count`.
- `admin_group_members(group)` — one group's roster, read only when it is opened.
- `admin_users_list(search, limit, offset)` — one page; the email is administration
  data and is read here and nowhere else. Ordered by application join date
  (`auth.users.created_at`, fallback `profiles.created_at`) descending, never
  last sign-in.
- `admin_set_group_limit(group, limit)` — 2–50, never below the member count, never
  removed; returns the settled numbers (`limit_below_members`, `invalid_limit`).
- `admin_delete_group(group)` — notifies the members, **detaches** the group's
  `points_ledger` rows first (so the cascade cannot take someone's reading with
  it), then deletes and audits.
- `admin_ban_phone_ip(user, reason)` / `admin_unban_phone_ip(user)` — the account
  and the addresses it was seen at, together; refuses the caller's own account and
  another app admin (`cannot_ban_self`, `cannot_ban_app_admin`), and never bans an
  address an app admin sits behind.
- `admin_broadcast(channel, title, body)` — one `insert … select` for the whole
  audience, on one channel: `app_announcement` (in-app, `status = 'sent'`) or
  `app_broadcast_push` (`status = 'pending'`, `push_enabled`). Users who register
  after the send are not included.
- `my_popup_notifications()` — the unread in-app announcements for the caller
  (`member_limit_approved`, `member_limit_request_rejected`, `app_announcement`),
  oldest first, at most five. `mark_notifications_read` is what makes one "seen".

Two supporting changes: a `BEFORE INSERT` trigger writes the decision copy
(«تمت زيادة عدد أعضاء مجموعتك» / «تم رفض طلب زيادة الأعضاء») onto the row as it is
created, so the popup and the inbox have the server's own words immediately; and
`admin_member_limit_requests` now carries the group's cached `member_count` so a
request card can say «الأعضاء N من الحد M» without counting.

> **ملاحظة تشغيل (owner step).** `send-notifications` gained the render
> case for `app_broadcast_push` (the admin's own title and body, verbatim) and for
> `group_deleted`. The function is **not** redeployed by CI — until it is, an
> in-app broadcast works fully (it never goes near FCM) while a **push** broadcast
> would arrive with the sender's generic fallback instead of the written text.
> Redeploy it before the first push broadcast is sent.

## Stage D — group roles: an owner, admins, and members

Migration `*_stage_d_group_roles.sql` makes `group_members.role` the truth. It
used to be `'admin' | 'member'`, with `groups.admin_id` naming the one admin —
which is why «تعيين مشرف» was really a transfer and a second supervisor was
impossible. Now:

| role | what it is |
| --- | --- |
| `owner` | exactly one per group; the only role that may promote, demote, hand the group over, or delete it |
| `admin` | a supervisor the owner appoints: the owner's day-to-day powers (settings, joins, reports, warnings, announcements) plus removing plain members |
| `member` | everyone else |

`supabase/tests/stage_d_group_roles.sql` holds the live proof — 26 checks, all
true against this project. What the server enforces:

- **Exactly one owner.** A partial unique index (`group_members_one_owner_idx`)
  caps it at one, and a trigger hands a group that loses its owner to its
  oldest member — the rule `leave_group` has always used for a departure.
- **The pointer and the role are one fact.** `groups.admin_id` stays, because
  several reads already treat it as "the group's person" (the public card, the
  join-request notification), and two triggers keep it equal to the
  `role = 'owner'` row: write either, the other follows. `transfer_ownership`
  only moves the pointer; the trigger settles both roles, demoting before
  promoting so the index never sees two owners.
- `is_group_admin(gid)` is now `role in ('owner','admin')`, and the new
  `is_group_owner(gid)` is `role = 'owner'`. Everything already gated on the
  first therefore works for an owner with no further change.
- **Removals.** `kick_member` and `ban_member` share `assert_member_removable`:
  an admin may remove a plain member, only the owner may remove an admin, and
  the owner is never removable (`cannot_remove_owner`) — the owner hands the
  group over, or leaves (`leave_group` passes ownership on).
- **The leadership is the owner's alone.** `promote_admin(member)`,
  `demote_admin(admin)`, `transfer_ownership(member)` and `delete_group` all
  require the owner (`not_owner`). `transfer_admin` remains as an alias for
  `transfer_ownership`, so a build that predates the owner role keeps working —
  and it now requires the owner like the rest. `end_group` (closing the khatmah
  round) stays an admin power: it is the normal end of a round.
- `warn_member` refuses an admin as well as the owner (`cannot_warn_owner`), and
  `create_group` counts *owned* groups against the three-group ceiling — the
  count used to look for the literal `'admin'`, which would have let an owner
  hold unlimited groups.
- The rosters (`group_day_view`, `group_members_list`) lead with the owner and
  return the real `role`; the group log records a promotion or a hand-over as
  `admin_transfer` with the member it happened to as the subject.

Roles are still not writable by a client: RLS on `groups` and `group_members`
is SELECT-only (`*_phase_1_8_trust_surface.sql`), so every write above is a
server path and these guards are the only guards there are.
## Stage D — admin settings, the member cap, and the app admin

### The member cap is 10, and above it is an app-admin decision

`groups.max_members` is the hard cap `join_group_core` enforces (the old
hardcoded `>= 10` now reads the column, so every join path compares against the
value the app admin set — no cache in between). The group admin self-serves
**2–10** through `update_group`; asking for `11` returns `limit_requires_request`
and no write happens. The column itself allows up to 50 because only an app admin
can raise a group above the self-serve ceiling. **Every** cap read uses the
column — `join_group_core`, `public_groups_list.is_full`, `unban_member` and
the overview — so an approved raise is visible on the very next read.

A group admin asks for more with `request_member_limit(group, limit, reason)`:
the number must be 11–50 and the reason is **required** (at least 5 characters,
at most 500) — the server refuses a bare number. One pending request per group is
enforced by a partial unique index.

### The app admin answers it, in the app

The app admin is any profile with `profiles.is_app_admin = true`, which
`my_app_admin()` / `is_app_admin()` read. The in-app panel
(`lib/ui/screens/app_admin/`) is reachable **only** when the server says so: the
profile screen draws its row from `my_app_admin`, never from local state.

- `admin_member_limit_requests(status, group, exclude)` is the queue — group,
  requester, the current limit, the requested limit, the reason, the outcome once
  there is one, and the server's «how long ago». Passing `group` + `exclude`
  answers one group's history without the card that is already open, so the panel
  never filters a list on the client;
- `review_member_limit_request(request, status, final_limit, message)` settles
  it. The app admin types the **exact** number to grant (it may differ from the
  number requested) and may add one short plain note. Each decision also appends
  one row to `app_admin_actions`.

The decision is real, not cosmetic: approving writes `groups.max_members`
immediately, so the very next `join_group_core` compares against the new value
and new members can join up to it right away. The granted number and the note are
frozen on the request (`approved_limit`, `message`) and never change afterwards.

**Both outcomes notify the group's admins only.** A rejection is an answer too, so
the server requires a reason for it (`reason_required`); that reason is what the
group's admins read, verbatim. Members are never notified of either outcome — they
do not know a request was made, and simply see the limit (unchanged or raised).
The audience is resolved in exactly one place, `group_admin_ids(group)`, used by
both paths.

Notification kinds (queued into `notifications_log`, rendered by
`send-notifications`, shown on the bell):

| Type | Audience | Body |
|---|---|---|
| `member_limit_approved` | the group's admins | the app admin's note, or «تمت زيادة حد أعضاء المجموعة» |
| `member_limit_request_rejected` | the group's admins | the rejection reason, verbatim |

The group admin reads the outcome back from `my_member_limit_request(group)`
(«قيد المراجعة» / «تمت الموافقة» with the granted number / «تم الرفض» with the
reason), and the same fields ride on `group_admin_overview(group)`. Both answer
with the **group's** latest request, not the caller's own row, and both are gated
on the group's admin — a group with two admins reads the same request from either
of them, while a plain member (and another group's admin) gets `forbidden` and no
data at all. After a refusal the admin can ask again.

### The flag, the guards, and the trail

`profiles.is_app_admin` is a server fact and nothing else:

- `authenticated` holds `SELECT` on the column and `UPDATE` only on
  `display_name` / `avatar_url`, so a client cannot name it at all;
- a `BEFORE UPDATE OF is_app_admin` trigger (`profiles_protect_app_admin`)
  refuses the change unless the statement runs as a privileged role — so a future
  grant mistake still cannot hand the panel away;
- the flag is set only from the platform console (service role), never by a
  migration or a client. The exact statement is in `docs/SETUP.md` §10.

**Every app-admin RPC refuses a non-admin on its first line**, with `forbidden`
(SQLSTATE 42501): `admin_member_limit_requests`, `review_member_limit_request`,
`admin_ban_user`, `admin_unban_user`, `admin_ban_ip`, `admin_unban_ip`.
`my_app_admin` is the one exception — it is the "am I the admin?" read, so it
answers `false` instead of raising.

`app_admin_actions` is the trail: one row per decision (`limit_approved` /
`limit_rejected`), carrying the admin, the request it settled and a JSON detail
of the numbers and note. It is **insert-only**: no client holds a grant on it,
RLS is on with no policy (a client sees nothing), and a trigger refuses any
UPDATE/DELETE that ever reaches it.

### Two messages a group admin can send

Both are insert-only, both reuse the notification channel that already exists,
and neither adds a job, a poll or a Realtime subscription:

| RPC | Who may call | Body | Audience | Limit |
|---|---|---|---|---|
| `warn_member(group, member, body)` | that group's admin | required, ≤300 (sanitised) | **exactly the warned member** | none per day |
| `send_group_announcement(group, body)` | that group's admin | required, ≤500 (sanitised) | every current member (admin included) | **2 per Damascus day per group** |

A warning has one field only — the text the member reads — so there is no hidden
internal reason; the server refuses an empty body (`body_required`), refuses to
warn the group's owner/admin (`cannot_warn_owner`), refuses a non-member target,
and refuses anyone who is not that group's admin (`forbidden`). An announcement
is not reversible, and the third of the day is refused with
`announcement_limit`. Both are stored in their own small table (`warnings`,
`announcements`) — the announcement row is what the daily cap counts, so nothing
is duplicated into `group_events`.

Notification kinds (queued into `notifications_log`, rendered by
`send-notifications`, shown on the bell):

| Type | Audience | Title | Body |
|---|---|---|---|
| `member_warning` | the warned member only | «تحذير من مجموعة «<group>»» | the admin's text, verbatim |
| `group_announcement` | every current member | «إعلان من مجموعة «<group>»» | the announcement, verbatim |

### What the admin surface costs

| Call | When | Rows touched | Calls per action |
|---|---|---|---|
| `group_admin_overview(group)` | the screen opens | one row + four scalar counts + the group's latest request (one lateral read) | 1 |
| `group_members_list(group)` | the Members tab | ≤50 rows, one join; banned rows only for an admin | 1 |
| `group_join_requests(group)` | the Members tab | ≤50 rows + two indexed counts each | 1 |
| `group_reports(group, status)` | the Supervision tab | ≤100 rows, two joins | 1 |
| `update_group(...)` | the save bar | one update; only the fields passed are written | 1 |
| `request_member_limit(...)` | the request sheet | one insert (one pending per group) | 1 |
| `my_app_admin()` | the profile row | one boolean | 1 per screen open |
| `admin_member_limit_requests(status, group, exclude)` | the app-admin queue, and one read per expanded card | ≤100 rows, two joins; the history read is one group's rows through `member_limit_requests_group_idx` | 1 + 1 per opened card |
| `review_member_limit_request(...)` | one decision | one update + one insert into `app_admin_actions` + one `notifications_log` insert per group admin (1–2) | 1 |
| `warn_member(group, member, body)` | one warning | one `warnings` insert + one `notifications_log` insert | 1 |
| `send_group_announcement(group, body)` | one announcement | one indexed count + one `announcements` insert + one `notifications_log` insert per current member (≤50) | 1 |

Storage added by this slice:

| Object | Size | Why |
|---|---|---|
| `app_admin_actions` | one row per decision | the trail: who decided what, and when |
| `warnings` | one row per warning (≤300 chars of body) | the admin's own words, kept with their author |
| `announcements` | one row per announcement (≤500 chars of body) | the daily cap counts these rows |
| `member_limit_requests_group_idx` | one entry per request | turns the per-card history into a small indexed read instead of a scan of a table that only grows |
| `announcements_group_created_idx` | one entry per announcement | makes the two-a-day check an indexed range read |
| `warnings` index | **none** | nothing reads warnings by member or date — the member learns of it through the bell — so an index would be write-only cost |
| `app_admin_actions` index | **none** | nothing reads the trail by admin or date yet; add one when a screen does |

No Realtime, no polling, and no list refetch after a write: the app-admin panel
invalidates its one queue read after a decision, which is what drops the answered
card, and a card's history is read once, when it is opened.

`group_join_requests`, `group_reports` and `admin_member_limit_requests` also
return `minutes_ago` / `day_offset`, computed from the server's Damascus clock — a
row says «قبل ساعتين» without reading the phone's clock, exactly like the group log
and the notification inbox.

### Reminders are the device's now, and the switches are the server's

There is no "wird send time": the wird is fixed at 06:00 Damascus, and its
notification is **not** a reminder — it is the day being handed out, the one thing
a member cannot get from their own device. The afternoon (16:00) and last-warning
(22:00) reminders were removed in Stage C, along with `groups.remind_afternoon` /
`remind_evening` and `enqueue_reminder_notifications`: the member picks three
Damascus times per group and the phone schedules them locally, with no round trip,
no push quota and no dependence on a dispatcher that runs every fifteen minutes.
The dispatcher therefore queues one thing less every day.

What the member can silence lives in `notification_prefs` — one row per member per
switch they changed, `(user_id, kind)` primary key, RLS own-rows-only, read by
`my_notification_prefs` and written only by `set_notification_pref` (which pins
`user_id` to `auth.uid()` and validates the kind). **A missing row means on**, so a
member who never touched a switch gets the product default.

`notification_pref_kind(type)` is the single mapping:

| Kind | Switch | Notes |
| --- | --- | --- |
| `nudge` | `encouragement` | the «شجّعه» nudge |
| `friend_bid`, `winner` | `bidding` | the competitive corner: bids and the day's leaderboard |
| `friend_finished` | `friend_finished` | a groupmate finishing their wird |
| `khatmah_approaching`, `khatmah_finished` | `khatmah` | the round's heads-up and its finish |
| `group_frozen`, `freeze_available`, `achievement`, `weekly_summary` | `streak` | streaks, freezes and the member's own progress |
| everything else | **null — no switch** | administrative and core: `wird`, `usage_alert`, the join/leave/kick/ban kinds, `report_received`, `member_limit_*`, `member_warning`, `group_announcement` |

`notification_allowed(user, type)` is the one question the enqueue path asks: true
when no switch owns the kind, otherwise the member's value (missing row = on). It
is asked **before the insert**, in `enqueue_notification` for single-row enqueues
and as a predicate on the five bulk recipient selects (`enqueue_friend_finished`,
`settle_khatmah`, `finalize_group_day`, `place_bid`), so a kind the member turned
off writes **no row at all** — nothing to filter later, no push to "skip".

Both helpers are internal: no client role holds `EXECUTE`, because every caller is
`SECURITY DEFINER` and runs as its owner. The Phase 1.5 suite enforces that.

### Three refusals, and a nudge a day

`nudge_member` answers with its own name for each way it can refuse:
`recipient_muted` (the recipient turned «التشجيعات» off), `already_nudged_today`
(one per sender per recipient per Damascus day) and `recipient_daily_limit` (five
received per recipient per group per day). `group_day_view` carries the recipient's
switch as `can_nudge`, read in the same pass as `nudges_today`, so the button can
show that a member is not taking encouragement before it is tapped — and the tap
still answers with the sentence, because that sentence is what the member reads.

### Only the first three finishers of a day are pushed

`friend_finished` is queued once per other member, so one person finishing a
fifty-member group wrote forty-nine rows and pushed every one. `notifications_log`
now carries `push_enabled` (default true, so every other kind is untouched): the
day's first three finishers in a group are pushed, everyone after them is written
with `push_enabled = false`, and `send-notifications` **renders those rows and
marks them sent without calling FCM**. They still arrive in the inbox and still
count towards the bell, so nothing is hidden — only the interruption is gone. That
path runs before the Firebase secret is read, so an in-app notice lands even when
the push channel does not.

### The weekly summary is in-app, and the milestones are personal

`notify_weekly_summaries(week_end)` queues **one** row per member per week — never
one per group: a member in three groups reads one notice listing each group's week
and then the total — and it rides the in-app path, which is what lets the text be a
week long and costs no push quota at all. A week with nothing read queues nothing.
`notify_streak_milestones(day)` queues a personal milestone (7, 30 or 100 days)
once per member per milestone, ever, told at the **highest** milestone reached and
not yet told, so a jump past several is congratulated once and nobody at thirty days
is told about seven the next night. Both are governed by the `streak` switch and
both ride the existing 00:00 Damascus job — no new schedule, no new job.

### What Stage C costs

| Object | Size | Why |
| --- | --- | --- |
| `notification_prefs` | one row per member per switch they changed (≤5) | the primary key is the lookup; no second index is read |
| `my_notification_prefs()` | ≤5 rows | one indexed read when the screen opens (auto-dispose: per open, not cached) |
| `set_notification_pref(kind, enabled)` | one upsert | one write per toggle |
| the enforcement check | one primary-key lookup per queued notification, and only for a kind that has a switch | asked before the insert, on the bulk paths once per recipient row |
| `push_enabled` | one boolean per queued row | read from the same pending-index scan the drain already makes; **no new index** |
| weekly summary | ≤1 row per member per week | cheaper than the per-group version it replaces; in-app, so no FCM and no egress |
| achievements | ≤3 rows per member, ever | one per milestone |

What it removes: two boolean columns from every `groups` row, two `insert ... select`
sweeps per day (the afternoon and evening reminders), and the pushes for every
friend-finished notice after the third. Overall: **less** than before.

### Reports are application-administration only (updated 2026-12-28)

Earlier stages kept reports inside their group (`report_member` →
`group_reports` → `review_report` with no escalation). The owner's device-test
round (2026-12-28) moved the whole reports desk to the app administration:
`admin_report_list` / `admin_report_resolve` / `admin_report_delete` require
`is_app_admin`, every new group or global report notifies all app admins
(`report_received`), and group admins have no report queue or notices. The
legacy `group_reports` / `review_report` functions remain for older clients and
their SQL suites. See `docs/reports-penalties.md` → 2026-12-28.

### Support was removed

The support inbox (`support_tickets` / `support_replies` and its eight functions)
was deleted outright, along with report escalation. **Nothing from a group reaches
the app admin except a member-limit request.** The nightly job is back to the single
bounded group-event prune it has always been.

Verification, all on the live project: `tests/stage_d_admin_settings.sql` (21
checks, including the rejection path), `tests/phase_5_public_groups_reports_bans.sql`
(escalation refused) and `tests/stage_d_app_admin_security.sql` (50 checks: the
flag is protected, all six app-admin RPCs answer `forbidden` to a non-admin, the
group's own admins read their group's request while a member is refused, the
trail survives a client delete, the two new messages reach exactly the right
audience, and the announcement cap holds) — plus the end-to-end member-limit run:
a full group refuses a join, the app admin approves a chosen number, the same join
then succeeds and the group reads 11/15, and the group's admins are the only ones
told either way.

## Stage C — the notification inbox (in-app)

The notification *list* was the last demo a member could still see on the Today
screen: four invented cards and an invented unread count. The rows themselves
already existed — `notifications_log` is the outbox behind FCM, one row per user
per notification — and the `send-notifications` function writes the rendered
Arabic `title` and `body` back onto the row when it delivers the push. So the
inbox needed exposing, not building:

- **Only what was really sent appears.** `my_notifications(limit)` lists the
  caller's own rows with `status = 'sent'` and a title. A pending row (not sent
  yet), a skipped row (stale day, already completed, paused) or a failed one
  never appears as if it had arrived.
- **The clock is the server's.** Every row carries `minutes_ago`, `day_offset`
  and the Damascus `clock`, computed inside the function, so «قبل ساعتين» and
  «أمس» stay right on a phone with a wrong clock or another timezone.
- **Read state is real.** The table grants `authenticated` SELECT only (with an
  own-rows policy), so marking read goes through
  `mark_notifications_read(ids)` — `security definer`, filtered on
  `auth.uid()`, idempotent, and all rows when `ids` is null.
  `my_unread_notifications()` is the number behind the bell badge.
- **Bounded on purpose.** `limit` is clamped to 1–100 (default 30), the read is
  covered by `notifications_log (user_id, sent_at desc, id desc) where status =
  'sent'`, and the retention job still prunes older than ten days.

Verification: `tests/stage_c_notifications.sql` — 16 checks, all true on the
live project: only sent rows · pending and skipped stay out · every row has a
title · newest first · the limit · the server's «how long ago» · the Damascus
day and clock · the unread count · marking one · marking all · idempotence ·
another member's inbox is not mine · a signed-out caller can neither read nor
mark · the grants.
## Stage B.2 — the member's own totals (`my_totals`)

The Profile card showed the prototype's numbers to every member (486 pages
read, 2460 points, 0 freezes). `my_freeze()` already gave the freezes; the
points and the pages had no read at all — `my_points_balance()` answers the
points only, and nothing exposed the pages.

`my_totals()` returns both in one row, filtered on `auth.uid()`. The ledger is
private (RLS on, no grant), so this is the only way a member reads their own
numbers. The points include the negative `freeze_purchase` rows, so they are the
same balance a freeze is bought from; the pages include pages that were owed and
earned no points (PRD §6.1), so the figure never flatters a backlog.

The **streak** on that card is per group (PRD §5), so it reads the shown group's
personal streak from the day view rather than pretending to be global.

Verification: `tests/stage_b2_my_totals.sql` — 5 checks, all true on the live
project: my points minus the freeze I bought · my pages · nobody else's rows ·
a signed-out caller reads nothing · `authenticated` may call it.
Verification: `tests/stage_b2_bids.sql` — 19 checks, all true on the live project:
a bid extends the member's own portion · the group sees it pending · it names its
bidder and marks the caller · a pending bid is **not** in the ranking · confirming
before the wird is refused (`finish_wird_first`) · finishing the wird does **not**
claim the bid pages · confirming completes it · a counted bid is scored
`(pages + bid) × 10` · the pointer advances past the bid pages · it then appears in
the ranking · cancelling it is refused (`undo_wird_first`) · undoing the wird
releases it · the pointer goes back to before the portion · the released bid leaves
the ledger · a non-member is refused · bidding-off refuses a bid · `my_freeze`
answers the real price · buying without points is refused · using a freeze you do
not own is refused.

## Stage B — the group log (`group_events`)

The Group Log sheet read a demo store; there was no table behind it. It now has
`group_events`, and everything is recorded **by triggers**, not by hand — so no
write path can forget an event, and the log keeps working as the RPCs change.
Cost is one small insert per real change.

- **Recorded:** members (join, leave, removal, ban, unban, admin hand-over), the
  group itself (rename, pages, privacy/join policy, invite code, admin, the four
  feature switches, ending), the features (freeze used, bid placed/cancelled), a
  broken group streak, and join requests (request/approve/reject). Each row
  carries the actor and a small `data` object with old → new, so the sheet
  renders its sentence without a join.
- **Deliberately not recorded:** the day's wird, the page pointer and the streak
  counter — they move on their own and are not events a member reads; logging
  them would be the expensive mistake.
- **A leave vs a removal** cannot be told apart from the row, so the actor
  decides: your own row going is a leave, someone else's from an admin is a
  removal. A ban is an update, so it is always its own event.
- **The log never blocks a delete.** A group delete cascades to its members, and
  the trigger skips logging when the group is already gone — the first version
  raised a foreign-key error and made a group impossible to delete, which the
  suite caught.
- **Reads:** `group_log(group, before, limit, kind)` — members only, newest
  first, paged by time, filtered by kind, at most 50 rows. It returns the actor's
  name **and the subject's** (`subject_name`, resolved from `data.user_id`), so a
  row about someone who has since left the group can still say who — an id is not
  a name. It also returns the **Damascus day, how many days ago that was and the
  wall clock**, resolved server-side: the device clock is never the time
  authority, so a phone in another timezone still groups a late-night join under
  the day it really happened. The table itself is revoked from
  `anon`/`authenticated` and has RLS on with no policy — it is reachable only
  through that RPC.

Verification: `tests/stage_b_group_log.sql` — 13 checks, all true on the live
project: a join is logged · a rename and a switch flip are logged · an event names
its subject · the event carries its Damascus day · a fresh event is offset 0 · the
wall clock is `HH:MM` · a leave is a leave · a removal is a kick · a ban and an
unban are logged · `group_log` answers newest first · a non-member is refused ·
the kind filter returns only that kind · deleting a group still works and takes
its log with it.

### The log's cost is bounded on purpose

A log is exactly the kind of feature that quietly eats a free tier, so its budget
is designed rather than hoped for:

- **Recording** is one small insert per real change, written by triggers — never
  per member per day, and never for something that moves on its own (the wird,
  the page pointer, the streak counter).
- **Reading** is one paged call of at most 50 rows over the single index
  `(group_id, created_at desc, id desc)`; the sheet filters and searches what it
  already holds, and asks the server again only when the reader presses «تحميل
  المزيد». There is no polling and no realtime subscription on the table, so an
  insert costs **no** broadcast.
- **Retention** is a nightly job: `prune_group_events(180)` at 21:20 UTC (00:20
  Damascus, just after the midnight job has written the day's events), deleting
  in **bounded batches** of 5000 so a neglected table can never produce one
  enormous transaction. The function is executable by the cron owner only — an
  app user must never be able to delete another group's history.

The **sheet** reads it now: every row is a real trigger, with the actor, the
subject and the Damascus time, grouped under «اليوم» / «أمس» / a date.

## Phase 6b — the daily backlog

A member's wird ends where the group's portion for that day ends:
`end = least(greatest(personal_page_pointer, current_group_page) +
pages_per_day, 604)`. Behind → backlog + today in one range; up to date →
the portion; ahead (after a bid) → their own next pages. `daily_assignments`
carries `due_start_page`/`due_end_page` for the app to label the three states.
A khatmah at page 604 hands out nothing until it is restarted.

`recompute_day_points` bills the due portion plus a completed bid's extra
pages; pages owed from earlier days are recorded in `pages_read` but earn
nothing, so missing can never pay. See `docs/phase-6b-daily-backlog.md`.

## Phase 6 — the khatmah archive

`groups.khatmah_number` says which khatmah a group is on. The night
`current_group_page` reaches 604, `settle_khatmah` (called at the end of
`finalize_group_day`) writes a `khatmahs` row — group, number, day, member
count, and a `certificate` jsonb (the Hijri-convertible date range, the pages
per day, and every reader with the pages they read) — and queues
`khatmah_finished` to every member; ten pages before the end it queues one
`khatmah_approaching` per khatmah. `restart_khatmah` (admin, only when the
khatmah has finished) puts the group and every member back on page 1 and
increments the number; `group_khatmahs` reads the archive for members.
`settle_khatmah` is server-only.

`notifications_log` keeps **ten days** (owner, 2026-12-13):
`notification_retention_days()` is where the number lives (the way
`freeze_price()` holds the freeze's), and `prune_notifications` deletes older
rows in **bounded batches** — at most `p_limit` (5000) a call, oldest first —
with every dispatch instead of once a day behind a marker. A window that shrinks
therefore drains over the next few runs instead of in one statement, an empty one
is an index probe, and `notifications_log_day_idx` keeps it cheap.
`20261213006000_notification_retention_10.sql`; the boundary is the same as
before (a row goes when its day is older than ten days). See
`docs/phase-6-khatmah-archive.md`.

## Phase 5b — join by approval

`groups.join_policy` (`open` / `approval` / `code`) is one switch that also
keeps `type` in step (`open` ⇔ `public`) through a check constraint.
`join_requests` holds one live request per person per group (partial unique
index), and the RPCs are `group_join_requests`, `approve_join_request`,
`reject_join_request`, `cancel_join_request`, `my_join_requests` and the
replacement `set_join_policy` (which retired `set_group_type`).
`join_group_core(group, user)` now takes the person being added, because the
moderator — not the joiner — calls the approval RPC.

The daily wird batch is guarded by `job_state(job = 'wird_notifications')`
instead of "does any wird row exist today", so a missing or pruned row can
never re-broadcast the reminder to every member. The suites simulate a missed
06:00 run by clearing that marker, never by deleting real rows.

## Phase 5 schema

`reports` (a member flagging another, with reason and details),
`code_attempts` (wrong invite codes, for the ten-an-hour pause),
`blocked_users` (an app-wide account ban) and `blocked_ips` (an IP ban
record; the Edge Functions enforce it through `is_ip_blocked`). Who is the
app admin stays `profiles.is_app_admin`, added back in Phase 1.5.

Nothing here is directly writable by a client. The RPCs are
`public_groups_list`, `join_public_group`, `join_group_by_code` (returns
`{ok, error}` and never raises for a wrong code — an exception would roll
back the attempt row the pause depends on), `create_group`, `set_group_type`,
`report_member`, `group_reports`, `review_report`,
`kick_member`, `ban_member`, `unban_member`, `admin_ban_user`,
`admin_unban_user`, `admin_ban_ip`, `admin_unban_ip` and `my_app_admin`.

A group ban keeps the `group_members` row as a tombstone (`is_banned`), and
`is_group_member`/`is_group_admin` exclude banned rows, so a banned member is
out of the reads, the daily job and the ranking but still cannot rejoin with
any code. A kick deletes the row instead — the member may come back. See
`docs/phase-5-public-groups-reports-bans.md`.

## Phase 4 schema

`bids` (one live row per member per day), `points_ledger` (the ranking source +
the freeze balance) and `freezes` (70 points, one per Damascus month, one stored
at a time). All three are RLS-on, policy-free and revoked from
`anon`/`authenticated`; the client reaches them only through the RPCs
`place_bid`, `complete_bid`, `cancel_bid`, `buy_freeze`, `use_freeze`,
`my_freeze`, `my_points_balance`, `nudge_member` and `group_leaderboard`.

`recompute_day_points(group, day)` rebuilds that day from the assignments,
completions and bids — the formula is `pages × 10 + speed (40/30/20/10) + 20
before noon` — so a late offline finish or an undo always produces the same
numbers. `finalize_group_day` fails leftover bids, settles the points, treats a
freeze day as neither a success nor a break, and queues the winner and freeze
announcements. See `docs/phase-4-points-bids-freeze.md`.

## Update catalogs (`app_catalogs`)

`public.app_catalogs` is the **last tier** of the in-app update fallback: one
row per catalog (`kind` = `update` | `patch`) holding the same few-KB JSON that
CI publishes with each release (`update.json`) and each hotfix (`patch.json`).
The app reads jsDelivr → Statically → raw GitHub → GitHub Releases first and
only queries this table when none of them answers: the free mirrors lead because
`github.com` is blocked on some networks (Syria among them), so this row is what
is left when every CDN path fails.

- Public read (`anon`, `authenticated`); **no** insert/update policy — only the
  service role (used by CI via the optional `SUPABASE_SERVICE_ROLE_KEY` secret)
  can write, on conflict of `kind`.
- **Never put a binary here.** The APK (~30 MB) and `.fptc` patches stay on
  GitHub Releases: the free tier allows 5 GB/month egress, which a handful of
  installs would exhaust. This table exists to point at those URLs, nothing more.
- A row that is older than the installed build is harmless — an older catalog
  simply never looks newer.

## Phase 1.1 schema

Tables (PRD §14): `profiles`, `groups`, `group_members`, `daily_assignments`,
`completions`, `streaks`, `daily_stats`. All have RLS enabled: a user reads only
their own groups and co-members, and writes only their own rows. Group creation,
joining and leaving go through `SECURITY DEFINER` RPCs added in later phases, so
those tables intentionally have no direct `INSERT` policy.

The `profiles` row is created automatically from the Google identity by the
`on_auth_user_created` trigger; the app also upserts it as a safety net.

## Phase 1.3 — daily wird

Migration `*_phase_1_3_daily_wird.sql` adds the daily wird and completion:

- `distribute_daily_wird()` — one batch insert for every active member of every
  active group; each member's `start_page = personal_page_pointer + 1` and
  `end_page = start_page + pages_per_day - 1` (capped at 604). Scheduled with
  **pg_cron** as `khatwa_distribute_daily_wird` at `0 3 * * *` UTC
  (= 06:00 `Asia/Damascus`; Syria is permanently UTC+3 and Supabase pg_cron has
  no per-job timezone, so the function derives the Damascus date itself).
- `my_today_assignment(group)` — the caller's assignment for the server's
  "today", so the device clock is never trusted.
- `complete_wird(assignment, key, client_time)` — idempotent finish. The server
  decides the day; an offline sync carries the real finish time and is rejected
  if that instant is not on the assignment's day.
- `undo_wird(assignment)` — same day only (before midnight).
- `update_group_pages(group, pages)` — admin only; applies from tomorrow because
  today's assignments already exist.
- Triggers on `completions` mark the assignment done and advance the reader's
  personal pointer; deleting a completion (undo) reverses both.

Writes to `completions` go through the RPCs only (the direct insert/delete
policies were dropped in this phase).

## Phase 1.4 — streaks and the midnight job

Migration `*_phase_1_4_streaks.sql` adds:

- `group_day_results` — one row per group per finalized day (members, misses,
  succeeded/froze/broken). It is the job's idempotency guard and the freeze
  history the UI reads (PRD §8.3).
- `job_state` — a watermark so a missed run is caught up day by day and a whole
  day is never lost (PRD §16.16). Internal only.
- `finalize_group_day(group, day, advance_pointer)` — marks leftover `pending`
  as `missed` (no grace period), decides the outcome (PRD §8.2: succeed / freeze
  on one miss / break on two misses or the same person twice in a row), advances
  the group pointer by `pages_per_day` once, and records the day. Re-runnable to
  recompute.
- `recompute_streaks(group)` — recomputes both streaks from history so the
  counters can never drift.
- `run_midnight_job()` — finalizes every day since the watermark up to yesterday,
  then recomputes the streaks. Scheduled with **pg_cron** as `khatwa_midnight_job`
  at `0 21 * * *` UTC (= 00:00 `Asia/Damascus`).
- `group_day_view(group)` — what members see (PRD §8.3): everyone's name,
  picture, personal streak, today's status, plus the group streak and the last
  freeze day. Since Stage B it also carries `finished_at`: the member's finish
  time as the server's Damascus clock (`HH24:MI`, null until they finish), so
  «أنهى HH:MM» is a server fact and never the phone's clock.
- `complete_wird` now folds a late offline finish back into an already-finalized
  day (PRD §7.4, §16.15): the real finish time still decides, and the streak and
  the day's outcome are recomputed.

The completion triggers also refresh the streaks, so a personal streak reacts at
once; the midnight job remains the authority.

## Phase 1.5 — notifications, Realtime, free-tier monitoring

Migrations `*_phase_1_5_notifications.sql` and
`*_phase_1_5_function_privileges.sql` add the notification queue, the free-plan
monitor, Realtime, and the hardening of the function surface:

- `notifications_log` — one queued row per notification (`wird`, `afternoon`,
  `warning`, `friend_finished`, `usage_alert`), keyed by a `dedupe_key` so each
  is sent once, carrying the Damascus `day` so nothing goes out after midnight
  (PRD §12.5).
- `device_tokens` — the device registrations (Firebase Installation ids).
  Private: writable only through `register_device` / `unregister_device`.
- `usage_daily`, `usage_limits`, `usage_alerts`, `feature_flags`, `notify_state`
  — the free-plan monitor: a snapshot a day, an alert at 70%, and an automatic
  pause of the non-essential notifications at 90%
  (`feature_flags.notifications_paused`, PRD §3.2.9).
- Queue writers (`enqueue_wird_notifications`, `enqueue_reminder_notifications`,
  `enqueue_friend_finished`, `enqueue_usage_alert`) are cheap single statements.
  The only thing that sends is the `send-notifications` Edge Function, drained by
  one async `poke_notifier()` per completion, by every **interactive** enqueue
  (an encouragement, a bid, a join decision, a warning, an announcement, a kick
  — `enqueue_notification` pokes, so they are not held for the dispatcher) and by
  the dispatcher below:
  `claim_notifier_slot` keeps exactly one drain running at a time: the slot is
  **held for the drain's lifetime** and released when it ends (a 3-second window
  was shorter than a real drain, so a second drain could join mid-flight and send
  the same rows twice), and a poke that lands while another drain holds the slot
  waits a few seconds, then answers `already_draining` — a success, because the
  drain it deferred to is sending that queue. A burst of completions is therefore
  coalesced without leaving a "a friend finished" row for the 15-minute
  dispatcher.
- `dispatch_notifications()` — the recurring job `khatwa_notify_dispatch`
  (`5,20,35,50 * * * *`) queues the 06:00 wird, the 16:00 afternoon reminder and
  the 22:00 last warning, and catches up a missed run later the same day
  (PRD §16.16).
- Realtime: `daily_assignments` joins the `supabase_realtime` publication with
  `replica identity full`, so one channel per group (`group:{group_id}`) receives
  an event when a member finishes or undoes — never a poll (PRD §15.3).
- `phase_1_5_function_privileges` makes the `public` function surface private by
  default and grants EXECUTE to `authenticated` only for the API the app calls
  (PRD §15.5). **That default only covered the functions that existed then:**
  PostgreSQL hands every *new* function EXECUTE to PUBLIC, so a later migration
  that forgot its `revoke` leaked the function to `anon`. Stage B's pass made the
  convention real — `alter default privileges in schema public revoke execute on
  functions from public, anon`, so a migrated function now starts closed and must
  be granted to `authenticated` on purpose — and closed the three RPCs
  (`update_group`, `my_groups_today`, `my_week_summary`) and the three
  `assert_*` trigger guards (fired by triggers, checked at creation, not at fire
  time) that had slipped through. `anon` can now execute nothing in `public`, and
  the Phase 1.5 suite asserts exactly that.

The `send-notifications` Edge Function implements FCM HTTP v1 and leaves the
queue untouched (`not_configured`) until the `FIREBASE_SERVICE_ACCOUNT` secret
is configured, so nothing is lost while it is being set up. One run drains the
whole pending queue (never one call per member), retries a transient FCM failure
a couple of times, and deletes a token FCM reports as unregistered.

It addresses a device by its **FID** (`message.fid`). The `device_tokens.token`
column keeps its historical name but holds that FID — the value the app uploads
through `register_device`, re-sent on **every** `onRegistered` callback rather
than cached, because a locally cached id that is never re-uploaded cannot heal a
server-side loss (a restore, a wipe, a prune). And a member with **no** registered
device is not skipped: the row is rendered and marked `sent` (with
`error = 'no_device'` kept for diagnosis) so it still reaches the inbox — the
inbox reads only `sent` rows, and a `skipped` notification used to disappear
from the app entirely.

### The three-day silence (2026-12-15 → 2026-12-18)

`send-notifications` was redeployed as **v21 on 2026-12-15 00:19 UTC with
`verify_jwt: true`**. `poke_notifier()` calls it from `pg_net` with **no
Authorization header**, so the gateway refused every invocation
(`401 UNAUTHORIZED_NO_AUTH_HEADER`) *before the function ran*: no push left the
server, 173 rows sat `pending`, and because the inbox reads `sent` rows the
in-app inbox went empty too. FCM, the devices and the preferences were all fine —
76 registered devices, every one of them valid where FCM was concerned.

Everything was repaired on **2026-12-18**, in this order: the current code was
redeployed with **`verify_jwt: false`** (v22/v23), the setting was pinned in
`supabase/config.toml` (it had lived only in the deployed state — audit F6), the
queue was drained (125 pushes and 18 inbox rows went out at once, which is the
burst members were apologised to for), and the repaired drain now writes a push
that cannot be delivered into the **inbox** instead of `failed` — a member whose
reinstalled app still had a dead FID in the table (`NOT_FOUND`) reads the
notification instead of losing it. Same-day `failed` rows were recovered into the
inbox; older ones became `skipped / stale_day`, exactly what the drain would
have done. **Zero `failed` rows** is the standing state.

An apology broadcast went to every member the same day through
`admin_broadcast('push', …)` — the app's own reviewed path, recorded in
`app_admin_actions` — and was verified row by row: **82/82 delivered** (52
pushed, 30 into the inbox), 0 failures and 0 left pending.

The diagnosis, next time: `select * from net._http_response order by id desc
limit 5;` — a `401` there is this gateway setting, never FCM.

### Verification

- `supabase/tests/phase_1_5_notifications.sql` — the queue, the dispatcher, the
  usage thresholds and the access rules (all rows must be `ok = true`).
- `supabase/tests/phase_1_5_backup_roundtrip.sql` — a restore smoke test: it
  copies every core table into a scratch schema and back, proving the data is
  self-contained.

### Backups (PRD §3.3, §18.13)

- `tool/backup_db.sh` — a weekly plain `pg_dump` of the `public` schema, gzipped,
  keeping the last 4 copies (outside the repo).
- `tool/restore_check.sh` — restores the newest dump into a scratch Postgres and
  prints the row counts of the core tables.

See `docs/SETUP.md` §4 for how to run them.

## Phase 1.6 — real group deletion

Migrations `*_phase_1_6_group_delete.sql` and `*_phase_1_6_account_cleanup.sql`:

- `delete_group(group)` — admin-only **hard delete**: the `groups` row is removed
  and the `on delete cascade` foreign keys clear its members, assignments,
  completions, streaks, day results and queued notifications in one statement, so
  a dead group stops using free-plan storage (PRD §6.5, §3.2).
- `leave_group(group, successor)` now **deletes** the group when the last member
  leaves (instead of setting `status = 'deleted'` and leaving orphan rows), and
  otherwise transfers admin to the successor or the oldest member as before.
- `delete_my_account()` now also **deletes** the groups the user admins and is the
  last member of (instead of leaving a `deleted` husk), and transfers the rest to
  the oldest member as before, so deleting an account leaves no husk either
  (PRD §5.3, §6.5).

The app exposes it as **Delete group** (admin) in the group screen, and
`MyGroups` is `keepAlive` so leaving/ending from the group screen can no longer
race the notifier's own disposal.

## Phase 1.7 — robustness and hardening

Migration `*_phase_1_7_robustness.sql` closes the gaps found while auditing
Phases 0–1 before Phase 2:

- `distribute_daily_wird` records a `distribute` watermark in `job_state`, and
  `dispatch_notifications` re-runs it when the day's run was missed (PRD §16.16).
  A failed 06:00 job no longer loses the whole day: without assignments the
  midnight job had nothing to settle.
- `finalize_group_day` advances the group pointer only on a day that actually
  had participants; a day with no assignments no longer skips pages (PRD §7.1).
- The admin (3) and member (5) limits count only `active` groups: a `finished`
  group is history and no longer consumes a slot, so ending groups cannot lock a
  user out of creating or joining (PRD §6.1).
- `dispatch_notifications` applies the 90% pause **after** queueing, so a paused
  afternoon reminder can never slip out (PRD §3.2.9).
- `generate_invite_code` and `set_updated_at` pin `search_path` (Supabase lint
  0011), and the flagged foreign keys get covering indexes (lint 0001).
- The client write surface is column-scoped (PRD §15.5): `profiles` is editable
  only for `display_name` / `avatar_url` (never `is_app_admin` or
  `total_points_lifetime`), and `groups`, `group_members`, `daily_assignments`,
  `completions`, `streaks` and `daily_stats` lose their direct write grants —
  every group write goes through the RPCs.

The app's `Group` model treats `admin_id` as nullable (the FK is
`on delete set null`), so a profile removed without a hand-over can no longer
crash decoding.

### Verification

- `supabase/tests/phase_1_7_robustness.sql` — the limit counts, the empty-day
  pointer, the distribution watermark and dispatcher catch-up, the post-queue
  pause, the pinned search paths and the column-scoped write surface (all rows
  must be `ok = true`).

## Phase 1.8 — client trust surface

Migration `*_phase_1_8_trust_surface.sql` pins the exact grants the client may
hold (PRD §15.5). Supabase's default privileges had granted `ALL` on every new
`public` table to `anon` and `authenticated` — including `TRUNCATE` (which
ignores RLS because it is not row-level) and direct `INSERT`/`DELETE` on
`groups`/`group_members` — and the Phase 1.7 revokes left those in place:

- `anon` holds **no** table privilege (the app has no anonymous access path);
  every request follows a Google sign-in.
- `authenticated` holds `SELECT` on `profiles`, `groups`, `group_members`,
  `daily_assignments`, `completions`, `streaks`, `group_day_results` and
  `notifications_log`, plus `INSERT`/`UPDATE` of only `display_name`/`avatar_url`
  on `profiles`. Everything else is reached through `SECURITY DEFINER` RPCs.
- New `public` tables start private (the `postgres`-role default privileges are
  revoked for `anon` and `authenticated`).
- The `groups_update_admin`, `groups_delete_admin`,
  `group_members_update_admin` and `group_members_delete_admin` policies, dead
  since the write revokes, are dropped.

### Verification suites

Run each against the linked project (Supabase MCP `execute_sql` or `psql`) and
require every row to have `ok = true`:

**Every suite cleans up after itself.** Each creates its own throwaway accounts
under a distinct `sb-…@khatwa.test` prefix and deletes them, with their rows, in
the same transaction, so a full run against the live project leaves no fixtures
behind. Keep that true when adding one: an account created inside a loop must be
in the `delete from auth.users` list — a leaking suite leaves synthetic accounts
in a production database.

| Script | Covers |
|---|---|
| `tests/phase_1_core_mvp.sql` | sub-phases 1.1–1.4 and 1.6: the auth trigger and RLS, group create/join/regenerate/transfer/leave/delete, the wird complete/undo/day rule, and the personal + group streak freeze/break model |
| `tests/phase_1_5_notifications.sql` | the notification queue, the dispatcher and its catch-up, the 70%/90% usage alerts and pause, device registration, and the RPC access rules |
| `tests/phase_1_5_backup_roundtrip.sql` | a restore smoke test of the core tables |
| `tests/phase_1_7_robustness.sql` | the limit counts, the empty-day pointer, the distribution watermark, the post-queue pause and the pinned search paths |
| `tests/phase_1_8_trust_surface.sql` | the grants, the default privileges, the dropped policies, and a real member/non-member RLS check run as `authenticated` |
| `tests/stage_b_group_streak.sql` | the group streak: a new group, a building streak, a frozen day, a break, only-days-after-the-break, the new-member trap and the schema split (`groups.group_streak` only) |
| `tests/stage_b_public_groups.sql` | public-group discovery: only active public groups, a ban staying gone, the real member count, `is_member` / `is_full` from the server, the invite code never returned, and joining (`not_public`, idempotent, `p_limit`) |
| `tests/stage_b_group_feature_switches.sql` | the four per-group switches: on by default, admin-only, and refused on the server when off (bid, encouragement notification, freeze use) with an earlier bid never stranded |
| `tests/stage_b_group_log.sql` | the group log: recorded by trigger, leave vs removal, ban/unban, members-only reads, kind filter, the Damascus day/clock, and a group delete still working |
| `tests/stage_b2_bids.sql` | bidding and freezes: the two-step (a pending bid is not counted, finishing the wird does not claim it, confirming it does), the pointer and the ledger, members-only reads, the bidding switch, and the freeze limits |
| `tests/stage_d_admin_settings.sql` | the member cap (2–10 self-serve, `limit_requires_request` above), one-save `update_group`, `group_full` at the cap, the per-group reminder switches, the reason-required request queue, the app-admin read, approve and reject (a refusal needs a reason), the overview counts, and the roster hiding banned members |
| `tests/stage_d_admin_lists_time.sql` | the join-request and report lists carry the server's «how long ago» (a fresh row reads as today, a two-day-old row as two days back) and stay admin-only — a member, an outsider and an app admin who does not administer the group are each refused |
| `tests/stage_d_app_admin_security.sql` | the app-admin surface: the flag is untouchable from a client, all six app-admin RPCs answer `forbidden`, the group's own admins read their group's request while a member is refused, the decision trail survives a client delete, the two group messages reach exactly the right audience, and the announcement cap holds |
| `tests/stage_c_notifications.sql` | the in-app inbox: only sent rows, the skipped/pending exclusions, newest first, the limit, the server clock and Damascus day, the unread count, mark-one/mark-all/idempotence, members-only, the signed-out caller, and the grants |
| `tests/stage_b2_my_totals.sql` | the member's own lifetime totals: points minus freeze purchases, pages read, nobody else's rows, a signed-out caller, and the grant |
| `tests/stage_b1_group_day_view.sql` | the day view's finish time: null until a member finishes, then the server's Damascus `HH24:MI` from `completed_at`, the role column, and every member listed; plus `nudges_today` (0, then 1 after a real nudge, per sender→recipient) and a non-member reading zero rows |
| `tests/stage_b1_my_stats.sql` | `my_stats`: the clamped, contiguous, oldest-first day span; a no-assignment day as `none/0/0/false`; a real completion carrying its real pages and points; a frozen day; another user's rows invisible; a signed-out caller with no rows; and the grant |
| `tests/stage_b4_khatmah_heads_up.sql` | the ten-pages-left heads-up: nothing at eleven pages, one per member at ten (nothing archived), one per member per round, the payload carries the real pages left and the group's name, one page left is still a heads-up, and page 604 closes and archives the round |
| `tests/stage_c_notification_prefs.sql` | the switches: the default is on, the mapping over every real kind, one switch off silencing exactly that kind, a muted nudge writing nothing, a warning/announcement/wird still arriving, turning it back on, the guarded writes, and RLS keeping each member to their own |
| `tests/stage_c_notification_enforcement.sql` | the enforcement, driven through the real functions: a muted recipient refused with nothing queued, the same sender refused twice, a sixth encouragement refused, the roster marking the muted member, and a member with every switch off receiving nothing from any of the five bulk paths while the others still received theirs — plus the six predicates asserted present in the live functions |
| `tests/stage_c_friend_finished_cap.sql` | the cap: all five finishers announced, exactly the first three pushed, the fourth and fifth in-app only, a finisher still reaching every other member, and an untouched kind still pushed |
| `tests/stage_c_weekly_summary_achievements.sql` | one summary for the member in two groups with the week's real totals, the muted member and the unreadable week silent, a second run queueing nothing; and for the milestones, 7 announced, 30 announced once across two groups, 6 silent, muted silent, pushed, announced once ever |
| `tests/stage_b1_group_identity.sql` | a group's look: null before it is set, an admin's `update_group` writing icon/cover, a later call leaving them alone (null means unchanged), a non-admin refused, the constraints, and `anon` unable to execute `update_group` |
| `tests/batch_3_4_server_fixes.sql` | bidding after the wird: `place_bid` accepting a bid once the day's portion is finished (and still refusing someone else's assignment), `complete_bid` keeping `finish_wird_first`, `can_nudge` true by default then false once the member mutes encouragement, the wird enqueue skipping a finished member and keeping the other, the prune marking a stale wird row skipped once its member finishes, and the dispatcher's two structural guarantees read from `pg_proc` (its second prune sits *after* the enqueues, and the enqueue only reaches `pending` assignments). The dispatcher is deliberately not run: it would distribute the day for every real group |
| `tests/batch_3_4_app_admin_warning.sql` | the app admin's written warning: a non-admin refused (`forbidden`), the admin unable to warn themselves or another app admin, an empty body refused, the warning stored sanitised with **no group**, the `warning_sent` trail row, exactly one `app_warning` reaching that member with the verbatim text, and no switch owning the kind |
| `tests/batch_5_admin_delete_account.sql` | the app-admin account deletion: a non-admin refused (`forbidden`), self and another app admin refused, an unknown id refused, **no** trail row on a refusal, an owner's group handed to its oldest remaining member (`role = owner` and `groups.admin_id`), the deleted owner gone from the roster, the profile gone while the auth row stays for the function, a group owned alone removed, and exactly one `user_deleted` row per deletion |
| `tests/batch_6_wird_settings.sql` | the group’s wird settings: a new page count rewrites today’s **pending** range in the same call, the effect read says it is live today, the start page moves the pointer and the due range, a **completed** day keeps its range and the effect says "from tomorrow", finalizing lands on the day’s own due end (no skipped pages), and an out-of-range start page / a non-admin are refused |
| `tests/batch_7_suggestions.sql` | the suggestions board: a created suggestion carries no sender and no date, the four text refusals hold, the eleventh suggestion of the day is refused (`rate_limited`) and the counter holds only a daily hash, a like moves the server's counter and the caller's own flag and the second tap removes it, the active list orders by likes with the newest tie-break (and by newest), a member is refused on all three admin calls (`forbidden`) and a signed-out caller on the reads (`not_authenticated`), «قيد التنفيذ» keeps the card active and the stats count it, «تم تنفيذها» moves it to its own scope and re-opening empties it, and a delete vanishes from every read, cannot be liked, and the undo restores it with its likes — with both decisions in the trail |
| `tests/referrals.sql` | the invitation link: a generated four-character code, case/space-insensitive matching, both sides paid five points exactly once, both told, a retry and a second code and a self-referral refused with nothing paid again, the board counting only a referral the invitee read into being, and a deleted inviter leaving the invitee whole |
| `tests/stage_e_invite_redeem.sql` | redeeming an invitation: a valid code links and pays +5/+5 while setting `has_redeemed_invite` (and only the invitee's), a **second** code refused `already_referred` with nothing more paid, a self-redeem `own_code`, an unknown code `invalid_code` leaving the member unredeemed, and the flag un-writable from a client (trigger + grants) |
| `tests/audit_launch.sql` | the pre-launch guarantees: `join_group_core` deciding the cap under a row lock (the source assertion, a full-group refusal, a discovery join refused, and a raised cap working on the very next call); the rollover (`complete_wird` refusing yesterday on the server clock, still accepting a pre-midnight offline claim, **refusing a finish backdated to an old day**, and clamping a future claim so the day scores on the server clock); the bid guards (someone else's assignment, the khatmah clamp at 599 and at 1, a day that is not today, cancelling another member's bid); the private tables refusing direct writes (ledger, bids, completions, lifetime points, the app-admin flag); and the client role's own view (anon refused on profiles, a member blind to another group, a non-member reading no day-view rows, a non-admin refused `forbidden` on an app-admin RPC) |
| `tests/batch_8_member_resets.sql` | resetting points and pages: an app admin anywhere, a group admin only for a plain member of their own group (never global, another group, another admin or the owner), a member never; the persisted marker plus the ledger/leaderboard guards so a recompute cannot bring points back; the audit rows; and no client role able to read the markers |
| `tests/batch_8_suggestion_reply_notice.sql` | a reply reaches the suggestion's author: the first reply pushes once and lands in the inbox, an edit neither pushes again nor re-opens a read card, the author's own admin reply and a legacy author-less suggestion notify nobody, and no switch owns the kind |
| `tests/batch_8_reports_penalties.sql` | reports and penalties: a member refused the queue and every decision, a group admin refused the report queue and not notified while an app admin reads the reporter's identity, a reason required, a mute really silencing, a points deduction that survives a recompute, a group ban and its lift, the tell-the-target `penalty` notice, and every decision in the trail — with the penalties table unreadable from a client |
| `tests/batch_8_member_profile_summary.sql` | `member_profile_summary`: group-scoped role/streak/joined/week only for a member of that group, the public-safe app-wide totals otherwise, `capabilities`, and ≤5 `shared_groups` that are never about oneself — with no email, phone, FID, IP or token in the shape |
| `tests/batch_9_reading_and_undo.sql` | the reading pointer's memory: a new assignment records `start_pointer`, completing raises the pointer and undoing restores exactly it, a bid read beyond the wird is not rewound, yesterday's offline completion still counts after today is undone, undo after midnight refused, a repeat delete changes nothing, the pointer never moves forward, and `recompute_day_points` leaves no residual |
| `tests/batch_11_report_category_and_history.sql` | batch 11 — the report's category stored **exactly** (`'spam'` in, `'spam'` out, and in the app-admin queue), `'other'` only when the caller omitted it, an unknown category refused; the sanctions history reaching the member, an app admin, or the group's admin and **nobody else**; and an elapsed mute no longer restricting while still recorded as expired |
| `tests/reports_admin_redesign.sql` | 2026-12-28 reports desk: every group/global report notifies all app admins only with push-enabled pending rows (global retry deduped); group admins refused queue/settle/delete; app admin can settle and delete a report (audited `report_deleted`, penalty unlink, notices removed); partial `points_deduction` via durable adjustment, legacy reset, `pages_reset` pointer reset leaving points, `streak_reset`; penalty can settle a global report and its notice carries type/amount/preset/ends_at; warning/broadcast rows; `member_group` app-admin-only visibility (withheld from the member's own profile); `admin_users_list` join-date order not last sign-in |
| `tests/batch_12_sanction_ladder.sql` | batch 12 — a preset becomes a server-computed window and a client `ends_at` is refused by name; a suspension stops every listed write (finishing, bidding, nudging, reporting, suggestions, redeeming, creating/joining, a profile edit) with `account_suspended` and **nothing written**, while the wird view, the group day view and the boards still answer; overlapping mutes/bans are separate rows and lifting one never lifts another; an expired suspension stops restricting but stays recorded with the server's `expired` verdict; the role boundaries are unchanged; and every sanction read carries the server clock (48 checks) |
| `tests/batch_13_wird_pointer_integrity.sql` | batch 13 — both production reports (the creator's **1→26** instead of 22→26, and an edit to page 20 that changed nothing and called the member «متقدم»), then the whole pointer surface: creation at 1 / 100 / 604 / past the mushaf, joiners, forward and backward edits, page-count edits, a settled day never rewritten, multi-group isolation, undo / bid / khatmah wrap, the role boundary, the shipped two-argument `create_group`, and the repair lifting a parked pointer while never pulling one back that has reading behind it (39 checks) |

The scripts are self-cleaning: they create throwaway users/groups, exercise the
paths, and remove everything they made.

### Running the suites in isolation

The suites are integration tests (they write real rows and `set local role`), so
they run against a **disposable** database, never production. `tool/sql_tests_isolated.sh`
builds a fresh local Postgres cluster — unix socket only, `wal_level = logical`,
no credentials — from `supabase/migrations/` plus
`supabase/tests/harness/supabase_shim.sql` (the `auth` schema/roles and no-op
`cron`/`net`, so a notification poke can never reach FCM), then runs each suite
against its own fresh copy. See `supabase/tests/harness/README.md`.

Two suites are **known stale** and fail for pre-existing reasons (a reworked
day-advance and a removed `bids` unique constraint) — `phase_6_khatmah.sql` and
`stage_d3_tiers_ranking.sql`; they are recorded, not skipped.




## The periodic boards roll (2026-12-14)

`group_leaderboard`, `get_global_leaderboard` and `my_global_rank` used
`date_trunc('week' | 'month', today)`, i.e. a **calendar** window. Every Monday
morning (and on the 1st) the range collapsed to "today only", so the weekly board
read as empty until somebody finished a wird — reported by the owner as "the
weekly ranking shows nothing". The three functions now compute `today`, `today -
6` and `today - 29`: today stays today, the week is the **last seven days**, the
month the **last thirty**. `20261214000000_rolling_period_boards.sql` rewrites all
three (the app-wide board and the caller's own rank must agree, or «ترتيبك»
contradicts the list above it), and the client's labels say «آخر ٧ أيام» /
«آخر ٣٠ يوماً».

## 2026-12-15 — limits, referrals, suggestions

| Migration | What it changes |
| --- | --- |
| `20261215000000_group_limit_sync_and_settings_save.sql` | `update_group` keeps a granted member limit (only a raise past `max(10,current)` needs a request); request/grant caps aligned to 300; the one-pending index restated |
| `20261215010000_suggestions_admin_author_reply_and_notices.sql` | `suggestions.author_id` (admin-only), `admin_reply`, `admin_reply_suggestion`, `admin_list_suggestions`, `admin_new_suggestion` push, in-app-only `suggestion_like` notice |
| `20261215020000_referral_redeem_idempotent_and_confirm.sql` | `enter_referral_code` returns the same success on a replay and confirms at once for an invitee who already reads; backfills pending rows |
| `20261215030000_member_resets_and_admin_reset_rpcs.sql` | «تصفير النقاط/الصفحات»: `member_resets` (the persisted marker), `admin_reset_user_points` / `admin_reset_user_pages`, and the guard that makes the ledger refuse a row dated at or before the marker |
| `20261215040000_suggestion_reply_notifies_author.sql` | a reply to a suggestion reaches its author: `suggestion_admin_reply` inbox row + one push on the first reply, none on an edit |
| `20261215050000_reports_penalties.sql` | «التقارير والعقوبات»: `reports.category`/`resolution`, the `penalties` table (scope, type, params, reason, window, lift), `admin_report_list` / `admin_report_resolve` / `admin_penalty_apply` / `admin_penalty_list` / `admin_penalty_lift`, the `is_muted` question, the `penalty` notice and the new audit actions |
| `20261215060000_nudge_respects_mute.sql` | a muted member cannot nudge: `nudge_member` asks `is_muted` about the **sender**, refused with `you_are_muted` |
| `20261215070000_member_profile_summary.sql` | `member_profile_summary(p_group_id, p_user_id)`: one public-safe shape for the member sheet — group-scoped role/streak/joined/week when the caller is in that group, the all-time totals, `capabilities`, and the ≤5 `shared_groups` |
| `20261215080000_assignment_start_pointer.sql` | the pointer a wird was issued from: `daily_assignments.start_pointer` + a BEFORE INSERT trigger that records it for every insert path, and `on_completion_deleted` restoring it instead of `start_page - 1` |
| `20261215090000_reports_penalties_ui.sql` | the reports/penalties screens' server half: `report_member` gains the reporter's **`p_category`** (fifth argument, default `'other'` so an older client still files; anything outside the five is refused `invalid_category`), and `member_profile_summary` carries the member's `penalties` history — newest first, with the server's own `expired` verdict — only to the member themselves, an app admin, or the admin of the named group the target is in |
| `20261215100000_sanction_ladder.sql` | the sanction ladder: `sanction_preset_interval` (the one preset table: `mute` 24h/7d, `group_ban` 7d/30d, `app_ban`/`suspend` 7d/30d) with `admin_penalty_apply` computing `ends_at` itself and **refusing** a client-supplied `p_ends_at` (`preset_required`); `is_suspended`/`assert_not_suspended` and one BEFORE trigger `refuse_suspended` on `completions`, `bids`, `reports`, `suggestions`, `suggestion_likes`, `referrals`, `groups`, `group_members`, `join_requests` plus an UPDATE guard on `profiles` (and the nudge branch of `assert_encourage_on`), all raising the stable `account_suspended` while reads stay open; `my_sanction_state()`; and `server_now` on `member_profile_summary` and `admin_penalty_list` |
| `20261215110000_wird_pointer_integrity.sql` | the wird pointer's integrity: `groups.khatmah_start_page` (where a khatmah *begins*, backfilled from the earliest `due_start_page` of the current one), `repair_khatmah_start_pointers()` (one-time, idempotent, and it only ever lifts a pointer below the khatmah or parks one with no completed wird/bid/reset behind it), `create_group` gains a **defaulted** `p_start_page`, `update_group` re-bases every parked pointer in the same transaction and locks the group row, `refresh_today_assignments` also rewrites `start_pointer`, `distribute_daily_wird` floors `start_page` at the khatmah's first page, and `restart_khatmah` returns the start to 1 |

### Resetting points and pages

A reset must survive a **recompute**: `recompute_day_points` rebuilds a day's
rows from the completions that still exist, and `credit_referral_points`
rebuilds the invitation row from the `referrals` row, so deleting ledger rows is
undone on the next run. So the reset is a **persisted marker**
(`member_resets`, one row per member per kind per scope; `group_id is null` is
the global scope) **plus a guard**: BEFORE INSERT triggers on `points_ledger`
and `leaderboard_days` call `points_reset_at(group, user)` and return NULL for
any row whose event — a finished wird's own `finished_at`, or the Damascus
midnight of a group-less bonus — is at or before the marker. The long bodies of
the recompute functions are deliberately untouched: *the table is the rule*, so
it holds for every writer, including ones added later.

`admin_reset_user_points(p_group, p_user, p_scope, p_reason)` clears the
member's rows for the scope, rebuilds the days' global rollups and the lifetime
total, writes the marker, and audits the call (`user_points_reset`, with
`points_before` / `points_after`).
`admin_reset_user_pages(...)` moves `personal_page_pointer` to the group's
`current_group_page` — the documented rule
`least(greatest(pointer, group_page) + pages_per_day, 604)` — so the next wird
starts from the group's own page with no backlog, and audits
`user_pages_reset` with each pointer's before/after.

Who may: an **app admin** anywhere (any group, or global); a **group admin** only
for a plain member of their own group — refused for `global`, for another group,
for another admin and for the owner; a **regular member** never. `assert_may_reset`
is the one gate; `has_table_privilege` proves no client role can read the markers.
Suite: `supabase/tests/batch_8_member_resets.sql` (18 checks, all green live).

### A reply reaches the suggestion's author

`admin_reply_suggestion` already stored the reply; a trigger on
`suggestions` (`after update of admin_reply`) now queues the notice, so the rule
lives with the table rather than in one caller. The **first** reply is one push
row that also renders into the inbox; an **edit** never pushes again — it only
refreshes the card while it is still unread (`on conflict … where read_at is
null`), and is silent once the member has read it. The author's own admin reply
notifies nobody, a legacy suggestion with no author notifies nobody, and the
message never names the admin: it is «الإدارة». No switch owns the kind
(`notification_pref_kind` returns null), which is what makes a direct answer
unsilenceable. The push carries `suggestion_id` in its data so a tap can open
that one idea. Suite: `supabase/tests/batch_8_suggestion_reply_notice.sql`
(12 checks, green live).

Verified live with the probes in this session's report: the settings save, the
repeatable request, the idempotent redeem, the backfill, and the two new
notification kinds.

## Reports & penalties (`20261215050000_reports_penalties.sql`)

A report **never leaves its group**: `report_member` files it, `group_reports`
and `admin_report_list` read it, and it is settled with `admin_report_resolve`
(`reviewed` / `actioned` / `dismissed`, plus the admin's own `resolution`). The
**reporter's identity** is returned to that group's own admins — they are who
acts on it — and to app admins; it is never shown to the target, and a regular
member cannot call the queue at all.

`penalties` is one row per decision, and the row **is** the record: `scope`,
`group_id`, `target_id`, `issued_by`, `type`, `params`, a required `reason`,
`starts_at`/`ends_at`, `active`, the originating `report_id`, and the lift
(`lifted_by`/`lifted_at`/`lift_reason`). Nothing is deleted; a lift is a later
state of the same row.

| Actor | Reach |
| --- | --- |
| App admin | any member, any group, or app-wide |
| Group admin | plain members of **their own** group only — never another group, another admin, the owner, or app-wide |
| Regular member | nothing |

Every RPC opens with `assert_may_reset` — the same matrix the reset RPCs use, so
the rules are stated once — and every decision appends one
`app_admin_actions` row (`report_resolved` / `penalty_applied` /
`penalty_lifted`). The target is told with a `penalty` inbox notice, a kind **no
switch owns**, so it cannot be silenced.

`admin_penalty_apply` writes the row **and** applies the effect in one
transaction:

* `warning` — the notice only, no state change;
* `mute` — the row, and `is_muted(group, user)` is what refuses the nudge;
* `points_deduction` / `pages_reset` — delegated to the reset RPCs, so the
  marker-and-guard rules apply and a recompute cannot undo the decision;
* `streak_reset` — the member's own `personal_streak` is zeroed;
* `group_ban` / `app_ban` — `ban_member` / the app-wide block, and a lift un-does
  exactly that;
* `suspend` — recorded; the app-wide sequence stays the app admin's to order.

A lift never restores points or a streak silently: the record says what
happened, and a compensating reset is a separate, audited decision.

The first real effect is wired: `20261215060000_nudge_respects_mute.sql` makes
`nudge_member` ask `is_muted` about the **sender**, refused with
`you_are_muted` — a mute is no longer a record with no teeth.

Suite: `supabase/tests/batch_8_reports_penalties.sql` (27 checks, green live).

## The member profile summary (`20261215070000`)

One read for the one sheet every screen draws (ranking, roster, admin lists):
`member_profile_summary(p_group_id default null, p_user_id default null)`.
Two reaches, mirroring the rest of the batch:

* **a named group must be one the caller is in** — that check is what makes the
  group-scoped facts (role, personal streak, joined date, the seven-day week)
  safe to include, and a stranger hits a real wall rather than reading a group
  they never joined;
* **no group named** — public-safe: a name, a photo, and the all-time totals.

The shape carries `capabilities` (`is_self`, `can_nudge`, `can_report` — false
without a group, false about oneself, and off in both directions while either
member is banned) and `shared_groups`: the ≤ five groups **both** are in, with
`cover`/`icon_name`/`picture_url`/`member_count` so a tile draws the same face it
does everywhere else. It is never returned about oneself, and never includes a
group only one of them belongs to.

**It carries no private key at all** — no email, phone, Firebase installation
id, IP or token — and the tables behind it have no client grant; the read is
`SECURITY DEFINER` and the test asserts the absent keys.

Suite: `supabase/tests/batch_8_member_profile_summary.sql` (16 checks, green
live).

## The reading pointer's memory (`20261215080000`)

Two reported defects had one cause. `on_completion_deleted` rolled the pointer
back with a **formula** — `start_page - 1` — guarded only by `pointer >=
end_page`, so undoing a wird threw away everything read beyond it, and because
`complete_wird` accepts a **yesterday** completion from the offline queue,
undoing today could land the pointer below yesterday's end and make the next
wird re-issue pages already read.

The fix records the fact instead of recomputing it:

* `daily_assignments.start_pointer` — the `personal_page_pointer` the wird was
  **issued from**, backfilled as `greatest(start_page - 1, 0)` (the meaning that
  formula always had);
* a `BEFORE INSERT` trigger, `daily_assignments_set_start_pointer`, so **every**
  insert path records it — the 06:00 distribution, the join paths, the backlog
  path — instead of editing ten call sites that a future one could forget;
* `on_completion_deleted` restores that value with a strict `>` guard, so an undo
  can only ever move the pointer **back**, never forward.

Nothing else changed: no new clock, no job, nothing in `recompute_day_points` or
the ledger, and `my_today_assignment` returns `setof daily_assignments`, so the
column reaches the client without a signature change.

**Applied to production on 2026-12-15, with its suite:**
`supabase/tests/batch_9_reading_and_undo.sql` — **13 checks, all green live**.
The decisive pair is the last two: a wird issued *ahead* of the pointer (a
mid-day join, where the group's page is 300 and the member's own pointer is 0)
records `start_pointer = 0`, and undo restores **0** — where the old formula
would have credited 299 pages nobody read.

A hand-run rollback lives in `supabase/rollbacks/`, deliberately outside
`supabase/migrations/` so no replay can ever pick it up.

## Ranking V2 — points, pages, adhkar, badges, seasons and profile (`2026-12-25`)

Four additive migrations (no old migration edited), plus the V3 completion-credit repair:

| Migration | What it adds |
| --- | --- |
| `20261225010000_ranking_v2_points_pages_adhkar.sql` | `page_reads` (credited-page ledger) + legacy `record_page_display`; `adhkar_item_completions` + `record_adhkar_item` (item completion, `too_fast`, idempotent); new score columns on `global_points_days`/`points_ledger` (`wird_points`, `extra_pages`, `adhkar_points`, `streak_points`, `reward_points`, `referral_points`); `weekly_bonuses`/`khatmah_bonuses`; `recompute_user_day` and the new per-member day ceiling; `my_points_sources`, updated `my_stats`/`my_totals`; Damascus solar Fajr/Asr helpers; invitations confirm on the invitee's **first completed wird** via `referral_qualifies` (raised 2026-12-26); future khatmah +100 trigger; old-day breakdown backfill only (never rescores) |
| `20261225020000_ranking_v2_badges_seasons_ranking.sql` | `badge_awards`, `badge_celebrations`, `badge_leaders`, `season_closures`, `ranking_places`; 16-badge `award_badge`/`evaluate_user_badges`/`evaluate_leader_badge`; fixed `season_bounds` (Sat–Fri week / calendar month / all-time); `close_season` (full-week +15 (lowered 2026-12-26), perfect week, champions/top3/top10, counters/celebrations); `ranking_values`, `get_ranking_board`, `my_ranking_position`, `ranking_season_clock`, `snapshot_ranking_places`; real-history badge/season backfill; `run_midnight_job` closes seasons and snapshots places |
| `20261225030000_ranking_v2_profile_badges_reads.sql` | `member_earned_badges`, `member_week_strip`; V2 `member_profile_summary` (general streak + join date, no role on general, earned badges only; existing penalty/capability shape kept for admin/security contracts); `my_badge_stats` (all 16 with locked/progress); celebration reads/mark-shown RPCs; tie-break update on legacy leaderboard RPC |
| `20261225040000_ranking_v2_device_fixes.sql` | `my_points_sources_today()` reads the caller's authoritative `global_points_days` row for the current Asia/Damascus day (five sources, `total` = exact sum; no row returns zeroes); `admin_users_list` orders by `coalesce(auth.users.last_sign_in_at, profiles.created_at)` descending (newest activity first), preserving search, signature and grants |
| `20261226010000_ranking_v3_completion_pages.sql` | **Ranking V3 completion credit:** finishing/marking the wird and completing a bid credit pages immediately (no 30-second display rule); `record_page_display` becomes a legacy no-op; `credit_assignment_pages`/`credit_bid_pages`; `on_completion_inserted`, `complete_wird` (frozen day refused), `complete_bid`, `record_mazayada_session` (exact pages), `complete_mazayada` credit pages; `recompute_user_day` counts only completed assignments/bids, distinct across groups, cap 60/day, and syncs streak counters live; `recompute_streaks` syncs `global_totals`; `record_adhkar_item` uses canonical category totals and bounds start time; `ranking_backfill_log`, `reconcile_season_badges`, `backfill_completion_pages()` repair past 30s-blocked completions from 2026-12-25 onward (recompute, badges/leader, snapshots, closed-season reconciliation) and log counts. Tests: `ranking_v2.sql`, `ranking_v3_completion_pages.sql` |
| `20261226020000_streak_break_notifications.sql` | `notifications_log` gains `streak_broken` and `group_broken`; `notification_pref_kind` maps both to the `streak` switch; `finalize_group_day` queues `group_broken` (with old streak length and group name) beside `group_frozen` and rebuilds pending rows on re-finalize; `notify_streak_breaks(p_day)` queues one `streak_broken` per member/group with a broken live streak; `run_midnight_job` calls it after `notify_streak_milestones`. Tests: `streak_break_notifications.sql`, updated notification pref/enforcement suites |
| `20261226030000_adhkar_profile_stats.sql` | `my_adhkar_stats()` returns the caller's morning/evening adhkar streak and total completed Damascus days from real `adhkar_item_completions`, checking every canonical item (`adhkar_category_total`) per day; today-incomplete keeps a live streak through yesterday, a missed yesterday resets to zero; security definer, auth-only execute. Test: `adhkar_profile_stats.sql` |
| `20261226040000_backlog_pages_and_ranking_movement.sql` | Backlog pages count when the catch-up wird completes: `credit_assignment_pages` and `recompute_user_day` use the full completed assignment range (backlog + due), with the existing 20-page wird points cap and 60-page daily cap; `backfill_completion_pages` repairs past completions from 2026-12-25 and snapshots affected days; `get_ranking_board` always computes movement against the previous day's `ranking_places` snapshot (season boundaries no longer force 0); `complete_wird`/`record_adhkar_item` refresh yesterday's snapshot on late writes; `ranking_values` computes historical all-time values for past-day snapshots. Repair run at the end of the migration. Test: `backlog_pages_and_ranking_movement.sql` |
| `20261226050000_backlog_pages_no_extra_points.sql` | Backlog pages count on the pages board only (0 points; billable points use today's due range); extra-reading cap 30/day; unlimited sublinear streak `ceil(sqrt(streak days))`; full-week bonus 15; invitations confirm on the invitee's first completed wird (existing pending referrals re-evaluated); repairs launch days and refreshes snapshots |
| `20261226060000_adhkar_stats_all_dhikr.sql` | `my_adhkar_stats()` returns streaks and total completed Damascus days for every dhikr category except du'a: morning, evening, sleep, after_prayer and waking. Test: `adhkar_profile_stats.sql` |
| `20261226070000_remove_wird_completion_bonus.sql` | Removes the +10 daily-wird completion bonus: `recompute_user_day` pays only 2 points per due page (up to 20 = 40), base daily cap 95, and recomputes existing rows from 2026-12-25. Test: `ranking_v2.sql` |
| `20261226080000_live_reading_progress.sql` | Adds `page_reads.is_live` and `record_reading_page(assignment, page)` for the reader; live pages count on the pages board and earn due-page points before completion while undo keeps live pages. Test: `live_reading_progress.sql` |
| `20261226100000_admin_adjust_user_totals.sql` | Adds `member_adjustments`, `adjusted_global_points_days`, `member_points_pages()`, `remove_latest_credited_pages()` and app-admin-only `admin_adjust_user_totals(user, reason, pages_target, points_target, auto_points)`; pages reductions delete newest credited pages and recompute, additions/points-only changes are durable adjustments included in totals, rankings, balance and points sources; global reset clears them. Test: `admin_adjust_user_totals.sql` |
| `20261226110000_verified_owner_badge.sql` | Adds protected `profiles.is_verified_owner`, marks the owner email (`hasantaha5689@gmail.com`) and keeps `handle_new_user()` assigning it; `verified_owner()` returns only the verified member id/name/avatar to authenticated clients. Test: `verified_owner_badge.sql` |
| `20261226120000_ranking_period_movement.sql` | `get_ranking_board` weekly/monthly movement compares the live place with the current season's start-day snapshot (never the previous week/month); all-time compares with yesterday. Test: `backlog_pages_and_ranking_movement.sql`, `ranking_v2.sql` |
| `20261226130000_reader_live_dwell.sql` | `record_reading_page` accepts live pages outside today's assignment as extra pages (pages board/ranking, cap 60/day); `recompute_user_day` unions completed-bid pages and live extra pages; the reader waits five seconds before recording. Test: `live_reading_progress.sql` |
| `20261227010000_feedback_round.sql` | Lazy `my_today_assignment` creates the caller's backlog+due row when the 06:00 batch has not yet run; `remove_latest_credited_pages`/`admin_adjust_user_totals` carry residual historical pages as a durable negative adjustment instead of raising `insufficient_pages` (auto-points follows page points); `admin_users_list` orders by account creation; `get_ranking_board` uses earliest all-time snapshot and earliest in-season snapshot fallback for weekly/monthly movement. Test: `admin_adjust_user_totals.sql` + full harness |
| `20261227020000_verification_badges.sql` | Adds protected `profiles.verification_badge` (`none`/`gray`/`blue`, trigger-protected), `verified_badges()` effective tier map (owner gold takes precedence), app-admin-only `admin_set_verification_badge` audited as `verification_badge_set`, and `admin_users_list` returning `is_verified_owner` + raw `verification_badge`. Gold stays owner-only and `verified_owner()` remains for older builds. Test: `verification_badges.sql` |
| `20261227030000_round3_dense_ranking_and_badge_notice.sql` | Dense ranking (`dense_rank()`) in `get_ranking_board`, `my_ranking_position`, `snapshot_ranking_places` so three tied at 1st are followed by 2nd (1,1,1,2); adds `verification_badge` to `notifications_log` types and makes `admin_set_verification_badge` enqueue an inbox+push notification on grant/change/removal (owner gold excluded). Tests: `verification_badges.sql`, `round3_dense_ranking.sql` |
| `20261228010000_one_group_schema.sql` | One-group schema: `user_progress` (personal pointer/streak/cycle), `page_credits` and cycle-keyed `page_reads` (`cycle_id`), group-deletion FKs set null to preserve `points_ledger`/`daily_assignments`/`bids`/`khatmahs`, personal streak in global totals; group membership mirrors personal progress by trigger |
| `20261228020000_one_group_functions.sql` | One-group server logic: one active membership gate for create/join/code/approval, ahead-of-group refusal with bidder exception (`join_block_pages`, `ahead_of_group`), atomic leave with admin transfer/oldest notification or sole-member deletion, `group_preview_by_code`, full-backlog join, live pointer/backlog start (superseded by `20261228040000`: `current_page` both ways and backlog pages earn no points), cycle-aware credits, personal streak across history, fresh khatmah cycle on restart, `admin_transferred`/`group_migrated` notification types, idempotent `migrate_to_one_group()` report, unique partial index `group_members_one_active_per_user_idx`. Tests: `one_group_system.sql`, `one_group_migration.sql` |
| `20261228030000_transfer_advance_bids.sql` | `transfer_advances` + `group_bids` `is_transfer` column: a joiner's already-read pages ahead of the new group appear as completed bidding in the bidders card with no points or page-credit changes; `join_group_core` records them. Tests: `one_group_system.sql` |
| `20261228040000_pointer_live_and_backlog_points.sql` | Device-test fixes: `daily_assignments.current_page`/`current_page_at` (backfilled from live `shown_at`), `record_reading_page(assignment, page, seen_at)` claims `page_credits` before `page_reads` (no double credit), updates current page both ways by newest `shown_at` and advances the personal pointer monotonically; due-only `recompute_user_day` (backlog/late pages count in pages total but earn no points); `update_group` never lowers a pointer; `admin_reset_user_pages` mirrors into `user_progress`; migration reconciles pointers to the furthest stored page. Tests: `device_test_fixes.sql`, `live_reading_progress.sql` |
| `20261228050000_reports_admin_redesign.sql` | Reports & penalties owner round: app-admin-only report queue/resolve/delete (`admin_report_delete`, `report_deleted` audit), `report_received` notices to every app admin for group + global reports, penalty fixes (`pages_reset` resets pages, partial `points_deduction` amount via `admin_adjust_user_totals`, `streak_reset` all streak tables, `penalties.report_id` FK dropped), richer `penalty` notice payload. Test: `reports_admin_redesign.sql` + updated batch 8/11/14 |
| `20261228060000_admin_profile_group_and_join_order.sql` | `member_profile_summary` returns `member_group` to self/app admin (superseded for self by `20261228070000`); `admin_users_list` returns/orders by auth account creation (join date) with final `order by`, never last sign-in. Test: `reports_admin_redesign.sql` |
| `20261228070000_report_push_and_admin_group_row.sql` | Follow-up: report notifications explicitly set `push_enabled = true` for every app admin only (phone push alongside inbox; phone tap opens reports desk); `member_profile_summary` returns `member_group` only to app admins, never the member's own profile. Test: `reports_admin_redesign.sql` |
| `20261229090000_reader_backlog_carry.sql` | Reader backlog carry (2026-12-29): `member_progress_base` + `distribute_daily_wird`/`my_today_assignment`/`join_group_core`/`refresh_today_assignments` start from the last stopped page (`current_page` → `start_page - 1` → trusted pointer for completed days) so an opened far page cannot erase the backlog; one-time `repair_reader_backlog_carry()` fixes today's stale rows/pointers and lowers only stale pointers. Trusted `complete_wird` unchanged. Test: `reader_backlog_carry.sql` |
| `20261229130000_verification_badge_config_auto_blue.sql` | Verification badge settings + automatic leader blue (2026-12-29): `profiles.verification_badge_auto` protected with the manual badge; `verified_badges()` returns multiple effective rows per member (gold, manual gray/blue, additive automatic blue); `verification_badge_config` single row holds `auto_blue_enabled` and editable names/descriptions; `get_verification_badge_config()` authenticated read; app-admin `admin_update_verification_badge_config(...)` audited as `verification_badge_config_updated`; `sync_leader_verification_badge()` and `evaluate_leader_badge()`/`badge_leaders` trigger keep automatic blue on `khatwa_leader` and move it on leader change, while manual flags survive toggling off. Test: `verification_badge_config.sql` |
| `20261229140000_group_streak_70_percent.sql` | Group streak 70% threshold (owner, 2026-12-29): `finalize_group_day` marks a day succeeded when `completed * 100 >= participants * 70` and broken below; removes the old single-miss freeze/2-miss rules and group_frozen emission from new days. Test: `group_streak_threshold.sql` |
| `20261229150000_new_freeze_system.sql` | New streak freeze system (owner, 2026-12-29): `user_progress` freeze stock/earned/cycle/streak_frozen; commitment-day schedule `freeze_requirement_days`/`freeze_cumulative_days`; `recompute_user_streak` awards freezes and push `freeze_earned`; `finalize_group_day` calls `settle_pending_absences` which auto-consumes a freeze at midnight (`freeze_used` push) or misses; `apply_absence_penalty` deducts 10 points via durable `member_adjustments` (floor 0); `my_freeze` keeps old columns and adds new state columns; group_day_view/group_members_list/admin_group_members/member_profile_summary/get_ranking_board expose `streak_frozen`; removes the old points-based `enqueue_freeze_available` body. Test: `new_freeze_system.sql` |
| `20261229160000_admin_adjust_ranking_full_reset.sql` | Historical-day adjustment distribution (`admin_distribute_day_deltas`) with no negative days, pointer/wird reissue (`admin_apply_reading_pointer`), legacy execution-day negative repair (Wajed Shaker 45p/55pt moved before 26/12), flexible multi-day increase `admin_adjust_member_days`, global full reset `admin_reset_user_all` preserving account/membership/roles/settings/bookmarks/verification badges, historical `ranking_values` period fix, adjusted-source dense `season_standings`, `ranking_places` rebuild from 2026-12-25, and app-admin non-member group access in `member_profile_summary`. Tests: `admin_adjust_ranking_fixes.sql` |

Notes:
- All new tables have RLS enabled and no client grants; the app only uses the
  narrow RPCs above.
- `recompute_day_points(p_group, p_day)` now loops the affected members through
  `recompute_user_day`; `recompute_user_day` is the single global per-member/day
  writer (base daily cap 105 + unlimited sublinear streak + rewards, counted pages cap 60, per-page uniqueness
  across groups).
- The freeze price stays `public.freeze_price()` = 100; the documented
  recommendation is 150 pending owner approval.
- Tests: `supabase/tests/ranking_v2.sql` (points worked examples, anti-cheat,
  3-day invitations, seasons/bonuses, ranking/movement, badges/backfill,
  leader transfer, celebrations, profile, stats, today's points sources sum
  and zero-day) plus `stage_d2_admin_dashboard.sql` (newest-sign-in order) and
  the refreshed `phase_6b_backlog.sql` and `referrals.sql`; full harness green
  (274 checks).
- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-25** as
  four recorded migrations (`ranking_v2_points_pages_adhkar`,
  `ranking_v2_badges_seasons_ranking`, `ranking_v2_profile_badges_reads`,
  `ranking_v2_device_fixes`). Verified live: 7 new tables present with RLS
  enabled and zero client grants; new columns/RPCs present; existing data
  untouched (89 profiles, 116 global-point days, 121 ledger rows); 15 badge
  awards/celebrations and one historical season closure backfilled from real
  history.
- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-26**:
  `20261226070000_remove_wird_completion_bonus` and
  `20261226080000_live_reading_progress`. Verified live: `page_reads.is_live`
  exists, `record_reading_page(uuid, integer)` is executable by
  `authenticated` and not `anon`, and `recompute_user_day` no longer carries
  the +10 completion bonus. `send-notifications` v28 is already deployed with
  `verify_jwt: false`.
- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-26
  (evening)**: `20261226100000_admin_adjust_user_totals` and
  `20261226110000_verified_owner_badge`. Verified live: `member_adjustments`
  and `adjusted_global_points_days` exist, `admin_adjust_user_totals` is
  present, one profile is flagged `is_verified_owner`, and `verified_owner()`
  returns that member id.
- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-27**:
  `20261226120000_ranking_period_movement` and
  `20261226130000_reader_live_dwell`. Verified live: `get_ranking_board` uses
  the in-season start-day snapshot, `record_reading_page` accepts live pages
  outside the assignment, and `recompute_user_day` includes the live extra
  union.

- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-27**:
  `20261227010000_feedback_round`. Verified live: `my_today_assignment` is
  volatile/executable, `admin_adjust_user_totals` and `get_ranking_board` are
  updated, and `admin_users_list` orders by profile creation.

- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-27**:
  `20261227020000_verification_badges`. Verified live: `profiles.verification_badge`
  exists, `verified_badges()` and `admin_set_verification_badge(uuid,text)` are
  present with `authenticated` execute and no `anon` write; the owner profile
  resolves as `gold`.

- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-27**:
  `20261227030000_round3_dense_ranking_and_badge_notice`; verified live:
  `get_ranking_board`, `my_ranking_position` and `snapshot_ranking_places`
  contain `dense_rank()`, `notifications_log` accepts `verification_badge`,
  and `admin_set_verification_badge` enqueues the notice. `send-notifications`
  redeployed as **v28** with `verify_jwt: false`.

- **One-group system (2026-12-28):** `20261228010000_one_group_schema` and
  `20261228020000_one_group_functions` implement one active group per member,
  personal progress (`user_progress`) that survives leaving/joining/deletion,
  cycle-keyed page credits, full-backlog joins, pages-only backlog scoring,
  fresh khatmah cycles, ahead-of-group refusal/bidder exception, and the
  idempotent `migrate_to_one_group()` report. Applied to the remote project
  `nauuumdjpdqnqgcdtwkb` on 2026-12-28: report `users_migrated=13`,
  `groups_involved=8`, `memberships_removed=20`, `groups_deleted=1`,
  `admin_transfers=0`, `manual_review=[]`; verified live active memberships
  61 with 0 multi-group users, `user_progress` 93 rows, `page_reads` 204
  preserved, `daily_assignments` 954 preserved, 13 `group_migrated` notices,
  and `group_members_one_active_per_user_idx` present. `send-notifications`
  redeployed as **v29** with `verify_jwt: false` (adds `admin_transferred` and
  `group_migrated` render cases). `20261228030000_transfer_advance_bids` and
  `20261228040000_pointer_live_and_backlog_points` also applied
  (`transfer_advances` + `group_bids.is_transfer`, `daily_assignments.
  current_page/current_page_at`, new `record_reading_page` signature,
  due-only points, monotonic pointer/update_group, admin reset mirror).
  Tests: `one_group_system.sql`, `one_group_migration.sql`,
  `device_test_fixes.sql`, `live_reading_progress.sql` plus the full isolated
  harness.

- **Reports admin-only + penalty fixes + profile group (2026-12-28):**
  `20261228050000_reports_admin_redesign`,
  `20261228060000_admin_profile_group_and_join_order` and
  `20261228070000_report_push_and_admin_group_row` applied to
  `nauuumdjpdqnqgcdtwkb`. Verified live: `admin_report_delete` exists,
  `penalties_report_id_fkey` dropped, `report_deleted` is in the app-admin
  audit action check, `admin_penalty_apply` calls both
  `admin_reset_user_pages` and `admin_adjust_user_totals`,
  `report_member`/`report_user_global` set `push_enabled = true` for
  `report_received`, `member_profile_summary` returns `member_group` only to
  app admins (not the member's own profile), and `admin_users_list` ends with
  `order by pg.joined_at desc, pg.id`. `send-notifications` redeployed as
  **v30** with `verify_jwt: false` (app-admin `report_received` group/global
  copy, per-type `penalty` notices with amount/duration, `app_warning` title
  «تحذير من إدارة التطبيق»). Tests: `reports_admin_redesign.sql` (38 checks)
  plus updated `batch_8`/`batch_11`/`batch_14`, full isolated harness green
  (397 checks); `render_test.mjs` 9 tests green.

- **Reader backlog carry (2026-12-29):**
  `20261229090000_reader_backlog_carry` applied to
  `nauuumdjpdqnqgcdtwkb`. Verified live: `member_progress_base` and
  `repair_reader_backlog_carry` exist, `distribute_daily_wird`,
  `my_today_assignment`, `join_group_core` and `refresh_today_assignments`
  use the last-stopped-page carry, and the one-time repair fixed the single
  affected pending row (pointer 89→37, assignment 90–94→38–94); trusted
  `complete_wird` remains unchanged. Tests: `reader_backlog_carry.sql` (6
  checks), full isolated harness green (403 checks).

| `20261231100000_mazayada_pages_admin_audit.sql` | Uncapped mazayada points and counted pages; 25s-dwell-compatible `record_mazayada_session` (accepts live-credited pages, marks non-live, shrinks/cancels pledge, syncs both pointers); `place_bid` notices first/increase delta/new session with no decrease/cancel notice (`notice_seq` event keys); `group_bids` exposes active bid range/pages; undo keeps live pages and never moves the pointer forward; admin adjustment optional reason + explicit safe reading position (`admin_apply_safe_pointer`, legacy engine kept for old callers) with before/after result. Tests: `mazayada_audit.sql`, `admin_adjust_user_totals.sql`, `admin_adjust_ranking_fixes.sql`, full harness |
| `20261231110000_offline_sync_server.sql` | Full offline server support: `offline_client_time` (15min future guard), `complete_wird`/`undo_wird`/`place_bid`/`cancel_bid`/`complete_mazayada` optional `p_client_time` up to 7 days on the real assignment day, late frozen/missed repair (restore freeze, clear absence penalty, re-finalize group day), late page/adhkar within 7 days, pointer-driven refresh of today's assignment. Test: `offline_sync.sql` |
| `20261231120000_pointer_sync_and_session_refresh.sql` | Pointer consistency: `on_completion_inserted` and legacy `complete_bid` now advance `user_progress.page_pointer` as well as the group membership pointer; a late offline measured mazayada on a past day refreshes today's pending assignment after its pointer moved. Test: `offline_sync.sql` (1.1 pointer check). |
| `20261231140000_group_notifications_announcements.sql` | Group-size finish/bid push rules (≤10 all, 11–15 first 5, ≥16 first 1), first-bid rank + delta increases, undo dedupe; removes `winner` and `weekly_summary`; adds `season_announcement` combined weekly/monthly top-three in-app popup/inbox; nudge limits (unlimited ≤10, first 5 >10); 7-day retention; popup read includes `data`. Test: `group_notification_rules.sql`. |
| `20261231170000_reading_scope_and_adhkar_truth.sql` | Computed reading position scope (`reading_positions.scope`, scoped RPCs); adhkar 50 ms/repeat floor and 7-day online stats today + per-prayer flags; after-prayer per-prayer points (1 point each ×5, sleep 5, adhkar cap 30), recompute breakdown columns; itemized points-source RPCs (all sources + losses, exact adjusted total, legacy columns kept). Tests: `reading_position.sql`, `points_sources_complete.sql`, `adhkar_profile_stats.sql`, `ranking_v2.sql`. |
| `20261231180000_backlog_two_pages_point.sql` | Backlog pages earn one point per two completed backlog pages per day (odd page waits for the same day); due pages and uncapped mazayada stay separate; `global_points_days`/`points_ledger` store `backlog_points`, points-source RPCs show `backlog` as its own source with exact total. Tests: `backlog_points_test.sql`, `live_reading_progress.sql`, `points_sources_complete.sql`, full harness. |
| `20261231190000_points_source_details_deductions.sql` | Points-source redesign backend: `my_points_reward_details(p_period)` (achievement khatmah/legacy-speed + encouragement full-week, one row each with reason/value/date summing to rewards) and `my_points_deduction_details(p_period)` (absence/freeze/admin adjustment with reason/value/date summing to losses); `my_points_sources(_today)` adds `legacy` remainder so rows sum exactly to total; deduction notice trigger on negative `member_adjustments` queues deduped `points_deduction` (streak switch) / `points_deduction_admin` notices and removes them when the adjustment is cleared. Tests: `points_source_details_test.sql`, `send-notifications/render_test.mjs`. |
| `20270101090000_points_copy_and_season_months.sql` | Deduction notice single shape: partial report `points_deduction` suppresses the legacy `penalty` row so the `member_adjustments` trigger's `points_deduction_admin` notice is the one notice; `enqueue_season_announcements` writes dated Gregorian labels (`أوائل شهر أبريل 2027`, week range) using standard Arabic month names (يناير…ديسمبر), never «الشهر المنتهي». Helpers `arabic_gregorian_month`, `gregorian_month_year_text`, `gregorian_week_text`. Tests: `group_notification_rules.sql`, `reports_admin_redesign.sql`, `send-notifications/render_test.mjs`. |
| `20270101093000_adhkar_time_windows.sql` | Adhkar once per time window: all five Damascus prayer hours; `adhkar_window_for(category,item,completed_at)` → `(window_key, window_day, prayer_key)` with waking Fajr–09:00, morning Fajr–18:00, evening 18:00–next Fajr, sleep Isha–next Fajr, after-prayer prayer→next prayer (pre-prayer rejected, Isha→next Fajr); `adhkar_item_completions.window_key` + safe backfill; `record_adhkar_item` stores the window anchor/day, returns false outside the window, recomputes that anchor day; `recompute_user_day` morning/evening windows; `my_adhkar_stats` today flags follow the active window (night anchor yesterday before Fajr). Tests: `adhkar_windows_test.sql`, `offline_sync.sql`, `points_sources_complete.sql`. |

- **One-time Wajed Shaker production repair (2026-12-31):** applied directly to
  the remote project as temporary data-only migrations and then removed from
  the repo (the production migration history keeps the applied versions) so a
  fresh local/CI database can never edit that member repeatedly. Live state:
  reading position 120, pages total 120, today's pages 13 (108-120) with page
  120 counted, extra 8, one completed +3 bid (117-119), day points 20, total
  points 130, streak 3, next wird base 120 (starts 121).

- **Applied to the remote project `nauuumdjpdqnqgcdtwkb` on 2026-12-31**:
  `20261231100000_mazayada_pages_admin_audit.sql`,
  `20261231110000_offline_sync_server.sql`,
  `20261231120000_pointer_sync_and_session_refresh.sql`,
  `20261231140000_group_notifications_announcements.sql`. Verified live:
  `bids.notice_seq` exists, `place_bid` is 3-arg with default client time,
  `admin_adjust_user_totals` is 6-arg with reading page, `offline_client_time` exists,
  and completion/session refresh update the account pointer. Edge
  `send-notifications` v34 deployed (`verify_jwt: false`) after the notification rules migration.
  These backend changes are live for the owner's experimental APK; the source
  lives on `fix/mazayada-audit` until owner approval (nothing was released or
  merged).

- **Applied to production `nauuumdjpdqnqgcdtwkb` (2026-12-31, before OTA)**:
  `20261231170000_reading_scope_and_adhkar_truth.sql` and
  `20261231180000_backlog_two_pages_point.sql`. Verified live:
  `my_adhkar_stats` returns today and per-prayer flags,
  `record_adhkar_item` uses the 50 ms/repeat floor and recomputes per completed
  prayer set, `recompute_user_day` stores backlog/adhkar breakdown columns, and
  the itemized `my_points_sources`/`my_points_sources_today` RPCs include
  backlog and losses with legacy columns preserved for old builds.
- **One-time adhkar production repair (2026-12-31):** SQL logs showed 14
  `too_fast` rejections under the old 250 ms floor. Re-inserted the six
  provably completed items that were silently rejected: Hasan Al-Jurk's five
  missing morning items (`athkari-m-20,22,23,24,25`, day 2026-12-31) and
  Abdullah Neen's missing `athkari-m-28`; recomputed both days. Verified
  Hasan's `my_adhkar_stats` now reports morning `1/1` and evening `1/1`, morning
  items 29/29. No one-time repair SQL lives in the repo migrations.

- **Applied to production `nauuumdjpdqnqgcdtwkb` (2026-12-31, before OTA)**:
  `20261231190000_points_source_details_deductions.sql`; verified live reward and
  deduction detail RPCs, `legacy` in points-source RPCs, the deduction trigger,
  and the notification type check including `points_deduction` /
  `points_deduction_admin`. `send-notifications` deployed as version 35 with
  `verify_jwt: false` and renders both new kinds.

- **Applied to production `nauuumdjpdqnqgcdtwkb` (2027-01-01, before OTA)**:
  `20270101090000_points_copy_and_season_months.sql` and
  `20270101093000_adhkar_time_windows.sql`; verified live `adhkar_window_for`
  (sleep 23:50 and 00:10 both `sleep:2026-12-31`), five Damascus prayer-hour
  helpers, `adhkar_item_completions.window_key` (250 existing rows safely
  backfilled), and partial report penalty dedupe. `send-notifications` deployed
  as **version 36** with `verify_jwt: false` and the exact deduction copy
  «تم خصم من نقاطك» / «تم خصم <المقدار> بسبب <السبب>». No APK/.fptc was ever
  uploaded to Supabase.
