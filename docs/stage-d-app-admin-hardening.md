# Stage D — the app-admin hardening, and the group's two messages

This step did three things in one batch: it made the owner the app admin, it
audited and hardened the whole privileged surface, and it shipped the two
member-facing messages that had been waiting on a deployable `send-notifications`
(`warn_member`, `send_group_announcement`).

Decision A is confirmed: the optional note on a member-limit approval stays
labelled **«رسالة لمشرفي المجموعة»** because the notification reaches the group's
admins only. Members never see it, so the label was not changed back.

## 1. The app admin (one targeted write)

The flag is `profiles.is_app_admin`, and it is a server fact. The account already
existed (`hasantaha5689@gmail.com`, signed in once with Google), so the promotion
was one UPDATE whose only filter is the unique `auth.users.email` — one row
touched, no table dump:

```sql
update public.profiles p
   set is_app_admin = true
  from auth.users u
 where u.id = p.id
   and lower(u.email) = 'hasantaha5689@gmail.com';
```

Verified with two targeted reads: the target row carries `is_app_admin = true`,
`count(*) from profiles where is_app_admin` is **1**, and **0** other accounts
carry it (out of 38 profiles). The account is never created by us — if it had not
existed, the step would have stopped and asked for a first sign-in. The path is
documented in `docs/SETUP.md` §10, with the service-role key never in the repo.

## 1b. The app admin's written warning, and «عرض الملف»

The panel could ban a phone+IP but had no way to *tell* a user anything, so a
later pass added the other half of a moderation decision: a written warning to
**one** user, plus a read-only look at that user's row.

- **«عرض الملف»** opens a sheet built from the row the list already has — photo,
  name, email, groups, pages read, join date (Damascus), and the app-admin/banned
  badges. Nothing is fetched: the profile is the card's own facts, so opening it
  costs zero calls.
- Both actions sit on the card as **named** buttons beside the ban, in a `Wrap`
  so a narrow grid card wraps the labels onto their own line instead of clipping
  them. The app admin's own tooling reads like the rest of the panel, not like
  glyphs to be guessed at.
- **«حذف الحساب»** deletes an account, permanently, behind the strongest
  confirmation the panel has (it names the person and says that a group they own
  passes to its oldest member). The card goes quiet while the server answers, the
  row is dropped from the list on success, and a refusal says one clean sentence
  and leaves the card usable. The server path is two steps on purpose:
  `admin_delete_account` (migration `*_batch_5_admin_delete_account.sql`) removes
  the data and appends the `user_deleted` trail row, and the `delete-account`
  Edge Function (v3) removes the auth user with the service role — the only
  holder of it. The RPC refuses self (`cannot_delete_self`) and another app
  admin (`cannot_delete_app_admin`), and leaves every group the way `leave_group`
  does, so no group is ever left without an owner.
- **«إرسال تحذير»** opens a one-field sheet. The sheet owns the write, so while
  the server answers the field and button are dead and the button shows
  `KhatwaSpinner` with «جارٍ الإرسال…»; a refusal re-enables both and says one
  clean sentence **in place**, keeping the text the admin wrote.
- The server side is `admin_warn_user(member, body)` (migration
  `*_batch_3_4_app_admin_warning.sql`): the `forbidden` guard is its first
  statement, it refuses the admin themselves (`cannot_warn_self`) and another app
  admin (`cannot_warn_app_admin`), sanitises the body (1–300 chars, control
  characters and whitespace runs collapsed), writes the insert-only `warnings`
  row — with `group_id` now **nullable**, because an app-admin warning belongs to
  no group — appends one `app_admin_actions` row (`warning_sent`), and queues one
  `app_warning` notification. Neither an app-admin ban nor a warning is ever
  offered against another app admin: the control is not drawn, and the server
  refuses it anyway.
- **Delivery**: `app_warning` is a kind no switch owns
  (`notification_pref_kind` → `null`), so it is always delivered — a warning is
  not the member's to silence, exactly like a group warning. `send-notifications`
  renders «تحذير من إدارة خطوة» + the admin's own words, verbatim.
- **Live, verified**: the migration is applied and
  `supabase/tests/batch_3_4_app_admin_warning.sql` is **9 checks, all true** —
  a non-admin refused, self and another app admin refused, an empty body
  refused, the stored record sanitised with `group_id` null, the `warning_sent`
  trail row, exactly one `app_warning` for that member carrying the words
  verbatim, and the kind mapping `null`. The panel itself is exercised on the
  device (see the patch checklist).

## 2. The audit, item by item

| Check | Finding | Action |
|---|---|---|
| 1. `is_app_admin` protection | The column grant already excluded it (`authenticated` has `SELECT` only; `UPDATE` on `display_name`/`avatar_url` alone), but nothing stopped a future grant mistake | Added the `BEFORE UPDATE OF is_app_admin` trigger `protect_app_admin_flag` (SECURITY **INVOKER** on purpose: inside a definer function `current_user` is `postgres` and the guard would always pass). It refuses any change unless the statement runs as a privileged role |
| 2. Every app-admin RPC checks `is_app_admin` | All six already guarded, but raised `not_app_admin` | All six now raise **`forbidden`** (SQLSTATE 42501), and the guard is literally the **first statement** of each body — a signed-out caller and a signed-in non-admin are both simply "not the app admin". `my_app_admin` is the documented exception (it answers `false`) |
| 3. RLS on `member_limit_requests` | RLS on, no client policy, no client grant — a direct read returns nothing for every role | **Found a real bug:** the group's admins read only the *caller's own* row, so a second admin saw nothing while the server refused their request as `request_pending`. `my_member_limit_request` and `group_admin_overview` now answer with the **group's** latest request, gated on the group admin |
| 4. No client-side-only enforcement | The panel's rules were already server-side | Verified one call per rule: reasonless rejection → `reason_required`; out-of-range limit → `invalid_limit`; non-admin → `forbidden` |
| 5. `service_role` key | Not in the repo (see the grep in the verification) | Only the anon key ships; documented path for the rest |
| 6. RLS on every table | **No table has RLS off** | Nothing to enable; the three new tables ship with RLS on and no client grant |
| 7. Realtime exposure | `member_limit_requests` is **not** in `supabase_realtime` (only the pre-existing `daily_assignments` is) | Nothing to remove; new tables are not added either |
| 8. Audit trail | None existed | Added `app_admin_actions` (id, admin_id, action, target, details, created_at), insert-only: no client grant, RLS on with no policy, and a trigger that refuses UPDATE/DELETE. `review_member_limit_request` writes exactly one row per decision |
| 9. Cost documentation | — | The cost table below, and the storage table in `supabase/README.md` |

**A second real bug surfaced while applying the SQL.** `create or replace` cannot
change an argument list, so adding a parameter to `admin_member_limit_requests`
left the old one-argument form behind as an **overload** — and a call passing only
`p_status` then became ambiguous (`function … is not unique`). The migration now
drops each older signature explicitly before creating the new one, and the test
suite catches it.

**One tightening.** `group_reports` allowed an app admin who does **not**
administer the group to read its reports. That contradicted the documented
invariant (the only thing reaching the app admin from a group is a member-limit
request), so the bypass was removed; the group's own admin still reads them
normally. Flag it if the app admin should keep that read.

## 3. The two group messages

| | «تحذير» | «إعلان المجموعة» |
|---|---|---|
| RPC | `warn_member(group, member, body)` | `send_group_announcement(group, body)` |
| Where | Admin Settings → Members, per row | Admin Settings → General |
| Body | required, ≤300, sanitised, **one field only** | required, ≤500, sanitised |
| Audience | the warned member **only** | every current member (admin included) |
| Refused | empty body, the owner/admin, a non-member, anyone but that group's admin | empty body, anyone but that group's admin |
| Cap | none per day (it targets one member) | **2 per Damascus day per group** |
| Stored | `warnings` (id, group_id, member_id, warned_by, body, created_at) | `announcements` (id, group_id, sent_by, body, created_at) |
| Notification | `member_warning` → «تحذير من مجموعة «<group>»» + the text | `group_announcement` → «إعلان من مجموعة «<group>»» + the text |

Design choices worth stating:

- **The warning has no separate "internal reason".** The admin writes one text and
  the member reads exactly that; there is nothing hidden, so nothing can be
  misrepresented.
- **`warn_member` takes the group**, not just the member id. The server can then
  resolve the group unambiguously (a user may share several groups with an admin),
  and the check is one indexed read of `group_members`.
- **The announcement is its own small table, not a `group_events` row.**
  `group_events` is the member-lifecycle log (join/leave/ban) whose readers expect
  that shape; an announcement is a message with a body and a daily cap. Storing it
  once, in one place, keeps the cap a one-table count and duplicates nothing.
- **No index on `warnings`.** Nothing reads it by member or date — the member
  learns of the warning through the bell — so an index would be write-only cost.
- **The bell shows both distinctly:** the warning on the alert tile with a shield
  and the kind «تحذير», the announcement on the gold tile with the kind «إعلان»,
  so neither reads as a routine update.

## 4. What each query costs

| Query | What it reads | Rows touched | Why this is the cheapest full-featured form |
|---|---|---|---|
| `my_app_admin()` | one boolean from `profiles` by primary key | 1 | the profile row is one lookup; the panel must be gated on this fact |
| `admin_member_limit_requests(p_status='pending')` | the pending queue + group name + requester | ≤100 rows, two joins | one call for the whole list; the partial index `member_limit_requests_queue_idx (status, created_at)` serves the filter and the order |
| `admin_member_limit_requests(p_group, p_exclude)` | one group's earlier requests | one group's rows, two joins | loaded only when a card is opened, through the new `member_limit_requests_group_idx (group_id, created_at desc)`; the exclusion is the server's, so the client never filters |
| `review_member_limit_request(...)` | the request (locked), the group name, then writes | 1 row read, 1 update, 1 audit insert, ≤2 notification inserts | one call per decision; the audit row is appended, never read back on this path |
| `warn_member(...)` | the caller's admin row + the target's membership | ≤2 indexed rows, then 1+1 inserts | no read of `warnings` at all, so no index there |
| `send_group_announcement(...)` | the day's announcements for the group, then the member list | one indexed count + ≤50 member rows, then ≤51 inserts | the cap is a single indexed range read (`announcements_group_created_idx`), and the member list is the one the notification insert already needs |
| `group_admin_overview(group)` | the group row + four scalar counts + the group's latest request | 1 row (+3 counts +1 lateral) | one call for the whole screen; the lateral replaced three separate subqueries over the same table |
| `group_members_list(group)` | the roster | ≤50 rows, one join | one call for the tab; `authenticated` is the only role that can call it |
| `app_admin_actions` insert | — | 1 row per decision | **no index added**: nothing reads the trail by admin or date yet |

No polling anywhere, no Realtime subscription, and no new scheduled job: the
nightly job is still the single bounded group-event prune.

## 5. Verification (live, not assumed)

`supabase/tests/stage_d_app_admin_security.sql` — **50 checks, 0 failing** — proves,
in one transaction on the live project:

- no client role holds `UPDATE`/`INSERT` on `is_app_admin`, the trigger exists, a
  client bumping its own flag is refused with `is_app_admin_protected`, and an
  ordinary profile save still works;
- all six app-admin RPCs answer `forbidden` to a non-admin, while `my_app_admin`
  answers `false` for a non-admin and `true` for the owner;
- the direct table read of `member_limit_requests` returns nothing for the group
  admin, another group's admin, a member and the app admin; the group's own
  admins read their group's request; another group's admin and a plain member are
  refused;
- the panel's rules are the server's: a reasonless rejection and an out-of-range
  limit are refused;
- one approve + one reject leaves exactly two audit rows, with the right admin and
  target, and the trail survives a client delete and update;
- a warning with a body reaches exactly the warned member with the text verbatim
  and nobody else; empty, self, owner, non-member, cross-group and member-caller
  cases are each refused for the right reason; a second warning is allowed;
- an announcement reaches every current member (the banned one gets none), the
  second of the day is recorded, the third is refused with `announcement_limit`,
  and the refused one queues nothing;
- an app admin outside the group cannot read its reports, while the group's own
  admin still can.

Also verified live: `tests/stage_d_admin_settings.sql` re-run green (21 checks)
and `tests/phase_5_public_groups_reports_bans.sql` (escalation refused). The
`service_role` key appears nowhere in the repo or the build inputs.

`send-notifications` is **deployed with both new kinds** (version 10) — nothing is
left queued. The audit's own checks were all targeted (one row by primary key, one
count, one scoped select); no table was dumped.

## 6. Arabic

The strings added here are written in clear Modern Standard Arabic so every reader
understands them (the app's older copy keeps its established voice). The specific
fix: negation is «لا يمكنك…», never the colloquial «ما يمكنك…». The audience label
stays «رسالة لمشرفي المجموعة» per Decision A.
