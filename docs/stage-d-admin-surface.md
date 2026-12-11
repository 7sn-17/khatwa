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

## What the app admin panel does

`lib/ui/screens/app_admin/app_admin_screen.dart`, plus
`data/models/admin_limit_request.dart`, `data/repositories/app_admin_repository.dart`
and `logic/providers/app_admin_provider.dart`.

The entry point is a row on the profile screen drawn only when
`myAppAdminProvider` (the `my_app_admin` RPC) returns `true` — a **server** fact,
never local state. When the read fails, no row is drawn.

For each pending request the card shows the group, who asked, the group's current
cap, the number requested, the written reason, and the server's «how long ago».
The app admin then:

- types the **final** number to grant (a stepper, 2–50 — it may differ from what
  was asked) and optionally one note («رسالة لمشرفي المجموعة»), then approves;
  the button is dead and reads «جارٍ الإرسال…» until the server answers, and a
  refusal is one clean sentence in place;
- or rejects, which opens a sheet whose **reason field is required** (the server
  enforces it too, `reason_required`) and whose submit waits the same way.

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
| `admin_member_limit_requests(status, group, exclude)` | the app-admin panel, and once per opened card | ≤100 rows, two joins, oldest first; the per-card history is one group's rows through `member_limit_requests_group_idx` |
| `review_member_limit_request(...)` | one decision | one update + one insert into `app_admin_actions` + one notification per group admin |
| `my_app_admin()` | the profile screen's row | one boolean |

No Realtime, no polling, no list refetch after a flip: the panel invalidates its
single queue read after a decision, which is what drops the answered card.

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