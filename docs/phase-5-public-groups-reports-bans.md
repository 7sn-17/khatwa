# Step: Phase 5 — public groups, reporting, banning, advanced admin

**Date:** 2026-12-09 · **Status:** backend complete, verified against the live
project · **PRD refs:** §2.3, §6.2–§6.5, §13.1–§13.3, §14.11, §15.5, §16.7,
§16.12, §16.13
**Migrations:** `20261209180000_phase_5_public_groups_reports_bans.sql`,
`20261209183000_phase_5_empty_day_and_app_admin.sql`
**Suite:** `supabase/tests/phase_5_public_groups_reports_bans.sql`

## What this step added

| Piece | What it does |
|---|---|
| `public_groups_list()` | The discovery list: name, admin, size, full flag, whether you are in it — never the invite code |
| `join_public_group()` | Join a public group with no code |
| `create_group(name, pages, type)` | Creation now takes the type (private/public) |
| `set_join_policy()` | Convert public↔private (keeps every member); renamed from `set_group_type` in Phase 5b |
| `reports` | A member flagging another member, with reason and details |
| `report_member` / `group_reports` / `review_report` | Reporting and the group admin's view — reports stay in their group |
| `kick_member` | Remove a member (they may rejoin with a live code) |
| `ban_member` / `unban_member` | Permanent, code-proof exclusion from one group |
| `admin_ban_user` / `admin_unban_user` | App-wide account ban |
| `admin_ban_ip` / `admin_unban_ip` + `is_ip_blocked()` | IP ban record (enforcement lives in the Edge Functions) |
| `code_attempts` + `join_group_by_code()` | Ten wrong codes in an hour pause code entry |
| `is_app_admin()` / `my_app_admin()` | The app-admin check, on the existing `profiles.is_app_admin` column |
| notification types | `member_joined`, `member_left`, `member_kicked`, `member_banned`, `report_received` |

## How it works

### Public vs private (§6.3, §16.13)
`groups.type` already existed; the list is served by a `SECURITY DEFINER` RPC
because RLS hides groups you are not in yet. The list exposes only what the
screen needs — never the invite code. Conversion only flips the column: nobody
is removed, and new members then need a code again.

### Joining, and the code-attempt limit that actually holds (§15.5)
There is one shared core, `join_group_core`, used by the code path and the
public path: it checks the active ban, the 10-member cap, the 5-member-group
cap, and the account ban, then adds the member, their streak row and today's
wird — and tells the rest of the group.

The limit around it needed care. The first implementation raised
`invalid_code` after recording the attempt, the way every other RPC reports
errors. The suite proved that this **could never work**: a PL/pgSQL exception
rolls the whole transaction back, so the attempt row vanished with it and the
counter never reached ten. `join_group_by_code` therefore returns a status
(`{ok, error}`) and records the attempt *before returning*, so the row is
committed. That is why this one function does not raise for user errors — a
comment in the migration says so, because it looks like an inconsistency.

Returned errors: `invalid_code`, `too_many_attempts`, `banned`,
`account_blocked`, `group_full`, `too_many_groups`.

### Reporting (§13.1, §14.11)
A member reports another member of the same group, once per person per day,
with a 10-a-day cap. The report never acts by itself. The group admin reads it
(`group_reports`) with the reporter's and the reported member's names, and
marks it `reviewed`, `actioned` or `dismissed`.

Statuses: `open`, `reviewed`, `actioned`, `dismissed` (PRD §14.11 named the
first three). **Escalation was removed** (2026-12-10): a report stays inside its
group, `admin_reports` is gone, and `escalated` is no longer an accepted
status. The only thing that reaches the app admin from a group is a member-limit
request.

### Kick is not a ban (§6.5, §13.2)
- **Kick** deletes the membership row: they can come back with a live code.
- **Ban** keeps the row as a tombstone with `is_banned = true`. `is_group_member`
  and `is_group_admin` now exclude banned rows, so a banned member loses read
  access to the group and is invisible to the daily job, the leaderboard and the
  finale — but the row still blocks any return, whatever the code, and even from
  the public list.

Both drop today's *pending* wird for that member, so a mid-day removal never
turns into a "miss" that would break the group streak (§16.7). Banning also
cancels an open bid.

### App admin (§2.3, §13.3)
Phase 1.5 already had `profiles.is_app_admin` (used for the usage alerts), so
Phase 5 reuses it rather than adding a second source of truth; `is_app_admin()`
reads that column. The account ban lives in `blocked_users` and the IP ban in
`blocked_ips`. A banned account cannot create or join anything
(`account_blocked`), and every membership they hold is flagged banned at once.

IP-ban *enforcement* is not in SQL: the Edge Functions see the request IP, and
`is_ip_blocked(ip)` is the helper they call. Wiring it into a user-facing
function is left for the phase that exposes one.

### Notifications
Membership changes are announced from the RPC that performs them (join, leave,
kick, ban) — each with a per-recipient dedupe key that includes a timestamp, so
leaving and re-joining the same group announces again instead of being
swallowed by the old key. The removal notices carry `target: true` for the
person removed, which the sender uses to choose between "you were removed" and
"X was removed".

## What the client calls

```
public_groups_list(limit, offset) -> (id,name,pages_per_day,member_count,
                                       admin_name,admin_avatar_url,created_at,
                                       is_member,is_full)
join_public_group(group)          -> groups          -- raises not_public/banned/...
join_group_by_code(code)          -> {ok, error}     -- never raises for these
create_group(name, pages, type)   -> groups          -- type defaults to private
set_join_policy(group, policy)    -> groups   -- see Phase 5b
report_member(group, user, reason, details) -> reports
group_reports(group, status)      -> rows            -- group admin or app admin
review_report(report, status)     -> reports
kick_member(group, user)          -> void
ban_member(group, user, reason)   -> void
unban_member(group, user)         -> void
admin_ban_user(user, reason) / admin_unban_user(user)
admin_ban_ip(ip, reason) / admin_unban_ip(ip)
my_app_admin()                    -> boolean
```

## Verification

`supabase/tests/phase_5_public_groups_reports_bans.sql` drives the real RPCs as
six throwaway users and passes every check: a public group is discoverable and
joinable without a code while a private one is invisible and refuses; ten wrong
codes are counted and the eleventh is paused (even with the right code);
reporting is once per day, never about yourself, reaches the group admin with
the reason and stays there (escalation is refused); a group ban survives a code
change and the public list while a kick does not; the app-admin account ban stops
both creating and joining; conversion keeps the members; and leaving hands the
group to the oldest member.

The older suites were re-run as a regression net and all six pass
(`phase_1_core_mvp`, `phase_1_5_notifications`, `phase_1_7_robustness`,
`phase_1_8_trust_surface`, `phase_4_points_bids_freeze`, `phase_5_...`).

Four real problems were found and fixed on the way:

1. **The code-attempt limit could never count** (the rollback described above).
2. **`app_admins` duplicated `profiles.is_app_admin`** — the second source of
   truth was dropped again and the check now reads the existing column.
3. **Phase 4 advanced the group pointer on a day that was never distributed**
   (the 06:00 job failed): that skipped a day of the khatmah and broke PRD
   §16.16. `finalize_group_day` now needs `participants > 0`.
4. **Identity sequences kept `anon`/`authenticated` USAGE** — the Phase 1.8
   default-privilege revoke had been set for a different owner role. The
   sequences are now revoked explicitly.

Two suites also carried stale assumptions and were brought up to date: the
Phase 1.5 RPC allow-list gained the Phase 4/5 client RPCs, the Phase 1.8 anon
check allows the intentionally public `app_catalogs`, the wird-queue counts are
scoped to each suite's own group (the live project holds real groups), and the
"oldest member" fixtures stagger `joined_at` (inside one transaction every row
shares a `now()`, so the successor used to be decided by random UUID order).

## Files

- `supabase/migrations/20261209180000_phase_5_public_groups_reports_bans.sql` (new)
- `supabase/migrations/20261209183000_phase_5_empty_day_and_app_admin.sql` (new)
- `supabase/tests/phase_5_public_groups_reports_bans.sql` (new)
- `supabase/functions/send-notifications/index.ts` (five new texts, deployed v5)
- `supabase/README.md`, `tasks.md`, `PRD.md` (§14.11 as implemented)
- brought up to date: `supabase/tests/phase_1_5_notifications.sql`,
  `phase_1_8_trust_surface.sql`, `phase_1_core_mvp.sql`

## Not done in this step

- **The screens still read sample data** (`lib/logic/demo/demo_state.dart`) *(that
  file was deleted in the Stage B live-data pass; every screen now reads a real
  provider)*;
  the public-groups list, the admin panel and the report screens are wired in
  the phase-end pass, by agreement.
- **IP-ban enforcement** in an Edge Function (the table and the helper exist).
- **A global (cross-group) ranking** remains deliberately unimplemented (§11.2);
  group ranking is complete.
