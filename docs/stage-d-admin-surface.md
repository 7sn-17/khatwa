# Stage D — the admin surface, the app admin, and what was removed

This step closes the admin slice: every Admin Settings tab is the server's, the
app admin has an in-app panel for member-limit requests, and two features that
had been built ahead of the UI were **deleted** because they cost the free plan
without earning their place.

## What was removed (and why it is a cost reduction)

**The whole Support feature.** Two tables (`support_tickets`, `support_replies`),
eight functions (`create_support_ticket`, `my_support_tickets`, `support_ticket`,
`mark_support_read`, `my_unread_support_count`, `admin_support_tickets`,
`admin_reply_support_ticket`, `prune_support`), its three indexes, its RLS and
grants, its prune, the Admin Settings tab, two repository/model files, five
providers, a red badge and 25 l10n keys — all gone. It was a second in-app inbox
with a second unread count; the product decision is that a support conversation
continues on WhatsApp/Telegram, off the app.

**Report escalation.** `escalated` is out of the `reports.status` check,
`reports_escalated_idx` is dropped, `review_report` no longer accepts it (and no
longer lets an app admin from outside the group touch a report), the
`report_escalated` notification branch is gone, and the app-admin queue
`admin_reports` is dropped. A report now lives entirely inside its group:
`report_member` → `group_reports` → `review_report`.

**The stale wird send-time copy** (`adminTghyrWqtArsalAlwrd`, `adminSar`) is out
of both l10n catalogues — the control was removed earlier, and these were the
leftovers.

The migration `20261210260000_stage_d_revert_and_limit_review.sql` carries the
drops for a database that already had them (the tombstones), and the earlier
migration files were corrected so a fresh install never creates them. The
nightly job is back to its single bounded statement
(`prune_group_events(180, 5000)`); `prune_nightly` is gone.

**The only thing that now reaches the app admin from a group is a member-limit
request.** Nothing else — no tickets, no reports, no announcements.

## What the app admin's panel does

`lib/ui/screens/app_admin/` — `admin_dashboard_screen.dart` (the shell and the
revealed menu), `admin_sections.dart` (the five sections, the cards and the
sheets) and `admin_widgets.dart` (the shared field, toggle, stepper, badges and
quiet states) — plus `data/models/admin_dashboard.dart`,
`data/repositories/app_admin_repository.dart` and
`logic/providers/app_admin_provider.dart`.

The entry point is one row on the profile screen, drawn only when
`myAppAdminProvider` (the `my_app_admin` RPC) returns `true` — a **server** fact,
never local state. When the read fails, no row is drawn, and a non-admin is
refused by every RPC inside the dashboard whatever the screen shows.

```
☰  الإحصائيات                    (the panel slides aside to reveal:)
     ├ الإحصائيات        hero khatmahs, users/groups pair, wide pages card + updated_at
     ├ المجموعات         search + list/grid, one card per group
     ├ المستخدمون        search + list/grid; newest account first; actions expand on tap
     ├ طلبات زيادة الأعضاء  filter: الكل / قيد الانتظار / تم البتّ
     └ إرسال إشعار       one channel, one audience, one preview
```

For each **pending** request the sheet shows the group, its member count against
the current cap, who asked, why, and the server's «how long ago». The app admin
either types the **final** number to grant (a stepper whose floor is above the
current cap, so it can never land under the member count) with a preview of the
announcement the group's admins will read, or writes the **mandatory** rejection
reason (`reason_required` is enforced by the server too) with its own preview.
Both paths freeze the outcome on the request and queue the announcement to
`group_admin_ids` — never to the members, who simply see the limit.

`review_member_limit_request(request, status, final_limit, message)` is the only
write. Approving sets `groups.max_members` to the chosen number in the same
transaction, so the very next `join_group_core` compares against it — there is no
cache anywhere in the path.

## Who is told, and who is not

Both outcomes notify **the group's admins only**, resolved by one helper,
`group_admin_ids(group)`, used by both paths. Members are deliberately never
notified: they do not know a request was made, and simply see the limit (raised
or unchanged). Two notification kinds carry it, rendered by `send-notifications`:

| Type | Body |
|---|---|
| `member_limit_approved` | the app admin's note, or «تمت زيادة حد أعضاء المجموعة» |
| `member_limit_request_rejected` | the rejection reason, verbatim |

The granted number and the note (or the refusal reason) are frozen on the request
(`approved_limit`, `message`) and read back by the group admin through
`my_member_limit_request(group)` and `group_admin_overview(group)` — the Limits
tab shows «قيد المراجعة», «تمت الموافقة» with the granted number, or «تم الرفض»
with the reason, and after a refusal the admin can ask again.

The `send-notifications` function **is deployed** with both kinds (version 9), so
these notifications are delivered, not merely queued — there is no blocker.

## What each call costs

| Call | When | Cost |
|---|---|---|
| `group_admin_overview(group)` | the tab opens | one row (the latest request read once, via a lateral join) |
| `group_members_list(group)` | Members | ≤50 rows, one join |
| `group_join_requests(group)` | Members | ≤50 rows + two indexed counts each |
| `group_reports(group, status)` | Supervision | ≤100 rows, two joins |
| `update_group(...)` | save | one update, only the fields passed |
| `request_member_limit(...)` | the request sheet | one insert (one pending per group) |
| `admin_member_limit_requests(status, group, exclude)` | the pending badge (once per dashboard open) and the requests section | ≤100 rows, two joins, oldest first, carrying the group's **cached** member count so a card never counts |
| `admin_stats_get()` | the statistics section | **one row** of `admin_stats`; no scan of the reading history |
| `admin_groups_list(search, limit, offset)` | the groups section, once per search/page | ≤50 rows, one join, reading `groups.member_count` instead of a count per row |
| `admin_users_list(search, limit, offset)` | the users section, once per search/page | ≤50 rows, ordered by account creation (`profiles.created_at`) descending, with the group counts and page totals for that page only |
| `admin_group_members(group)` | only when a group is opened | one group's roster, ≤50 rows |
| `admin_set_group_limit(group, limit)` | a limit override | one update + one audit row, returning the settled numbers so the card updates **in place** |

The two member lists carry the person's **photo** as well as their name:
`group_join_requests` already returned `avatar_url`, and `group_reports` now
returns `reporter_avatar_url` / `reported_avatar_url`, so a request or a report
shows the same face the roster does. A row that drops the URL is the reason the
admin screen once showed initials where every other screen showed the photo.
| `admin_delete_group(group)` | a delete | one audit row + one notification per member + one detach of that group's ledger rows |
| `admin_ban_phone_ip` / `admin_unban_phone_ip` | one ban, one lift | the account row, its addresses, its memberships, the audit row |
| `admin_broadcast(channel, title, body)` | one send | **one** `insert … select` for the whole audience |
| `my_popup_notifications()` | once per **app entry** | ≤5 unread rows, indexed; never on navigation |
| `review_member_limit_request(...)` | one decision | one update + one insert into `app_admin_actions` + one notification per group admin |
| `my_app_admin()` | the profile screen's row | one boolean |

No Realtime, no polling, and no timer anywhere. The dashboard reads the pending
count when it opens, a section reads its own data the first time it is shown and
keeps it for the session, and the groups list/grid toggle plus the request
filters cost **nothing** — they filter what is already loaded. «المستخدمون» has the same list/grid toggle as groups: list rows expand actions on tap; grid cards show avatar, name, email and the two counts and open the profile
only; tapping a row smoothly reveals its four actions underneath (view profile,
warning, phone/IP ban, account deletion) and tapping again — or opening another
row — collapses it, so only one row is expanded at a time. Search still runs on
the server's newest-first list. A decision invalidates its own reads, which is
what drops the answered card.

**Indexes:** three were dropped with Support (`support_tickets_owner_idx`,
`support_replies_ticket_idx`, `support_tickets_status_idx`) and none was added.
The existing `member_limit_requests_queue_idx (status, created_at)` serves the
app-admin queue, and the overview reads the group's latest request through one
lateral join instead of the three separate subqueries it used before — a smaller
bill, on a table that holds at most one pending request per group.

> This slice was hardened afterwards: the flag is now trigger-protected, every
> app-admin RPC opens with the `forbidden` guard, decisions are audited, the
> group's own admins read the group's request (not only the caller's row), and
> the panel gained the per-card history. The current bill, the two new tables
> and the two member messages are in
> [`stage-d-app-admin-hardening.md`](stage-d-app-admin-hardening.md).

## Verification (live, not assumed)

- `adminLimit`/`reject` end-to-end on the live project — **21 checks, 0 failing**:
  a full 10/10 group refuses a join; the request without a reason is refused; the
  queue is refused to a non-app-admin; the app admin sees group, requester, count,
  reason and server time; approving a chosen number sanitises the note, moves the
  cap immediately, and queues exactly one notification per group admin and **none**
  to members; the same join then succeeds and the group reads 11/15; the group
  fills to the new ceiling and refuses again; an over-long note is refused; a
  rejection without a reason is refused; a rejection with a reason notifies the
  admins only, with the reason verbatim, and leaves the cap; the group admin reads
  the refusal; and a new request is accepted afterwards.
- The escalation revert — **9 checks, 0 failing**: no support table or function
  remains, the app-admin queue and the escalation index are gone, `escalated` is
  not an accepted status, a filed report reaches its group admin, escalating is
  refused, an app admin from outside the group cannot review it, and the group
  admin can still dismiss it.
- The cap reads — **4 checks, 0 failing**: a public group at its cap reads
  «ممتلئة», raising the cap un-fulls it on the next read, `unban_member` is
  refused at the cap and allowed once it is raised. This closed a real bug:
  `is_full` (and `unban_member`) still compared against a literal `10`.
- `tests/stage_d_admin_settings.sql` was extended with the rejection path and
  re-run green (21 checks).
- The dashboard and its cost guards — `tests/stage_d2_admin_dashboard.sql`,
  **29 checks, 0 failing**: `admin_stats` is one row and its counters move with a
  profile and a group; `groups.member_count` follows a join; the recompute writes
  one ledger row per finisher and, run twice, does **not** re-create the unchanged
  row (the identity is the same — the proof that it is incremental); the
  leaderboard answers from the rollup with the same numbers; a signed-in
  non-admin is refused the statistics, the broadcast and the delete; the admin
  reads one stats row, searches the group list, reads a roster, is refused a cap
  below the member count and sets a legal one (with a trail row); the phone+IP
  ban covers the account and its address together and lifts both; a broadcast
  writes one row per user; an in-app announcement pops once and is gone once it
  is marked read; and deleting a group notifies its members while keeping the
  pages they read.

## Group roles: an owner, admins, and members (2026-12-11)

The admin surface used to assume one privileged member: `groups.admin_id` named
them and `group_members.role = 'admin'` mirrored it, so «تعيين مشرف» was a
*transfer*. Roles are now `owner | admin | member` (`group_members.role`),
exactly one owner per group, and `groups.admin_id` is kept equal to the owner
row by triggers. The server rules — promote/demote/hand over/delete are the
owner's alone, an admin removes plain members and never another admin or the
owner, and the owner is never removed — are in `supabase/README.md`
(«Stage D — group roles»), with the live proof in
`supabase/tests/stage_d_group_roles.sql` (26 checks).

In the app:

- the **Members** tab (group screen) shows a gold «المالك» pill for the owner
  and «مشرف» for an admin, on the member rows, the ranking rows, and the member
  sheet — which now states the member's real role instead of always «عضو»;
- the **Admin Settings → Members** tab offers the owner a crown (promote a plain
  member, or demote an admin, with a confirm each) and lets them remove an admin;
  an admin sees the crown nowhere and only gets «إزالة» on plain members;
- **Supervision → transfer** is shown to the owner only, and its copy says
  «ملكية» rather than «إشراف»: the caller becomes an admin and the picked member
  becomes the owner;
- the caller's own gate comes from the roster's `role`, never from
  `groups.admin_id` — that field names the owner, and a group can have several
  admins now.

Refusals keep their own sentences (`not_owner`, `cannot_remove_admin`,
`cannot_remove_owner`, `target_already_admin`, `target_not_admin`,
`cannot_demote_owner`, `cannot_transfer_to_self`), so a backstop reads honestly
instead of falling into «حدث خطأ».

Device checks (two signed-in accounts, one group):

1. The owner promotes a member: the pill changes to «مشرف» on every screen.
2. The owner demotes them: back to a plain member, no pill.
3. An admin opens Admin Settings → Members: no crown anywhere, «إزالة» on plain
   members only, no transfer item in Supervision.
4. The owner tries to remove an admin: it works (the confirm says who leaves).
5. The owner hands the group over: the picked member becomes «المالك» and the
   caller becomes «مشرف» — on both devices, after a pull-to-refresh.
6. The owner leaves: the oldest member becomes the owner, and the group is never
   left without one.
## The app-admin dashboard (2026-12-11)

The owner's approved design turned the one-card panel into a five-section
dashboard with a *revealed* menu. How it behaves, in the app's own terms:

- **Entry.** One row in Settings below the profile block — «لوحة تحكم المشرف» —
  drawn only when the server says the caller is the app admin. A normal user sees
  no row and no empty space.
- **Shell.** One screen, five sections, switched from a menu that sits **behind**
  the content: the panel slides aside (340 ms, ease-out), scales to 0.94, gains
  24 dp corners and a soft shadow, and the menu items fade in with a ~30 ms
  stagger. The three-lines button morphs into a close. Dragging the panel follows
  the finger and settles to the nearest state; tapping the shifted panel closes
  it. With reduced-motion on it simply appears and disappears, and no animation
  ever delays the action behind it.
- **Sections.** A crossfade with a slight rise (200 ms). Each section keeps its
  scroll, search, filter and (where offered) list/grid choice for the session,
  and one that has never been opened is never built — so it never loads
  anything.
- **Lists.** Search waits for a 350 ms pause before it asks the server (never one
  query per keystroke), the groups' list/grid toggle reloads nothing and animates
  into its new arrangement, and further pages append as the admin scrolls. The
  users list is newest-activity-first and compact: tapping a row expands its
  actions one row at a time (smooth height/rotation, reduce-motion aware), with
  the same confirmations as before. Loading is a small spinner inside the content
  area; empty and failed states are one quiet line, the failure with «إعادة
  المحاولة». No skeletons, no invented numbers.
- **Confirmations** are the app's centred popup (`showKhatwaConfirm`), danger ones
  included; toasts are the app's top toast. Colour is never the only signal:
  «محظور», «عامة»/«خاصة», «تمت الموافقة»/«تم الرفض» and the fill bar all carry
  their word or their numbers.

**Announcements.** A member-limit decision and an in-app broadcast arrive as the
*same* in-app announcement: a centred popup, once, on the member's next entry —
`my_popup_notifications` for the read and `mark_notifications_read` for the
dismissal, so "shown once" is simply "read". `AnnouncementGate` sits inside
`UpdateGate` in `app.dart` and waits for any other window to clear, so two never
stack. A push broadcast is the other channel: it is queued for the dispatcher and
lands as a normal phone notification.

**One deliberate deviation from the letter of the design.** «فتح المجموعة» opens a
read-only group view — identity, its wird and khatmah progress, and the roster
with its roles — rather than the member-facing group screen. The app admin is not
a member of the group, and making the member screen work for them would mean
letting them read every group's reports and daily history. The dashboard opens
exactly what moderation needs and nothing more.

## Device checks for the dashboard

Two signed-in accounts (the app admin's, and a normal one) and one group:

1. The row is absent for the normal account — not greyed out, absent — and present
   for the app admin.
2. The menu reveals behind the panel; dragging and tapping both settle it; the icon
   morphs; light and dark both read correctly.
3. Statistics: the four real numbers show in the new hierarchy — «الختمات
   المكتملة» hero first, users/groups pair, full-width pages card, and the
   «آخر تحديث» footer — and the pending row appears only when a request is
   waiting and opens the requests section. Light/dark and a large system font
   both read without clipping.
4. Search waits for a typing pause; the groups list/grid toggle reloads nothing
   and keeps the scroll position; the users list is newest-account-first with compact
   rows, tap reveals the four actions smoothly under only that row, tapping
   again collapses, and search still works on the sorted list.
5. A group's limit can be raised with the stepper (never below its member count)
   and the card's «الأعضاء N من M» updates with no reload; deleting a group asks by
   name and tells its members, and the pages they read stay in their totals.
6. «حظر الهاتف وIP» asks by name, the card swaps to «إلغاء الحظر», and the banned
   account can no longer register a device — the app says so in one sentence.
7. A request: the preview matches what the group's admins receive; approving moves
   the cap at once; rejecting is refused with an empty reason; a decided request
   cannot be decided again.
8. Broadcast: the preview follows the chosen channel; in-app pops once on the next
   entry and never again; push arrives as a system notification.


## 2026-12-27 — manual verification badges

The «المستخدمون» expanded row adds gray (admin/moderator) and blue
(trusted/supporter) verification toggles for non-owner members. Tapping a
selected badge clears it (`none`); the owner row shows gold and is not toggled.
Writes call `admin_set_verification_badge`, update the row in place, and
invalidate the shared server badge map. See `docs/owner-verification-badge.md`.

## 2026-12-29 — badge settings and automatic leader blue

The menu gains a seventh section, «شارات التوثيق». It lists the gold, gray and
blue verification badges with their live server names/descriptions and an edit
sheet for each (name max 60, description max 240), plus a switch that enables
or disables the automatic blue badge for the all-time points leader
(`khatwa_leader`). Saving updates the server-owned `verification_badge_config`
row through `admin_update_verification_badge_config` (audited as
`verification_badge_config_updated`), invalidates the live config and shared
badge map, and keeps the new row in place while the refresh runs. The badge
explanation sheet reads the same live copy on open, so edits reach every member
without an app update; multiple badges (gold/gray plus blue) render side by
side. See `docs/owner-verification-badge.md`.
