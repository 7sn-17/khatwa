# Step: Phase 5b — joining by moderator approval, and the notification fixes

**Date:** 2026-12-09 · **Status:** backend complete, verified against the live
project · **PRD refs:** §6.2, §6.3, §6.4, §12.1, §12.5, §14.13, §15.5, §16.13,
§16.16
**Migrations:** `20261209190000_phase_5b_join_approval.sql`,
`20261209193000_phase_5b_wird_batch_watermark.sql`
**Suites:** `supabase/tests/phase_5b_join_approval.sql` (+ the six earlier ones)
**Deployed:** `send-notifications` v6

## 1. Joining now has a moderator step

A group has one setting, `groups.join_policy`:

| value | what it means |
|---|---|
| `open` | **public.** It shows in the list and anyone joins immediately. |
| `approval` | **private (the default).** The invite code opens a *request*; the member joins only when the moderator approves. |
| `code` | **private, instant.** The code joins at once, with no approval. |

The owner confirmed these three as the group types (2026-12-09): public; private
with a code that needs the moderator; private with a code that does not.

`type` (private/public) is still the PRD's field; a constraint keeps it in step
(`join_policy = 'open'` ⇔ `type = 'public'`), so nothing that reads
`type = 'public'` changed. The moderator switches with **one** RPC,
`set_join_policy(group, policy)`, which replaces `set_group_type` — the old name
could not express three modes and would have silently turned "private" into
"approval" or "instant" depending on history.

### The flow

```
requester                     database                        moderator
---------                     --------                        ---------
join_group_by_code(code)  ->  join_policy = approval?
                              yes: insert join_requests
                                   (one live request per person)
                                   queue 'join_requested'  ->   sees it in
                                                                group_join_requests
                              no:  join_group_core()  <-       approve_join_request(id)
                                                                reject_join_request(id)
my_join_requests()        <-  their own waiting list
cancel_join_request(id)   ->  withdraw
```

Approval is not a special kind of membership: `approve_join_request` calls the
same `join_group_core` as the code and public paths, so an approved member gets
today's wird, their own pointer, the streak row and the `member_joined`
announcement exactly like someone who joined directly (§6.4). `join_group_core`
had to change for this: it now takes **who is being added**, because the person
calling the RPC is the moderator, not the joiner.

Limits are checked twice on purpose: the code path refuses an account ban or an
existing group ban immediately (so nobody waits for a request that could never be
accepted), and the approval path re-checks everything (ban, blocked, 10 members,
five groups) because those can change while the request waits. If the approval
fails, the whole call rolls back and the request stays pending — the moderator
sees a real error instead of a phantom approval.

Asking twice is a no-op: a partial unique index
(`(group_id, user_id) where status = 'pending'`) allows one live request, and the
moderator is notified only when a new row is actually created.

## 2. The notification that repeated — cause and fix

The owner received the 06:00 wird, then the same reminder at about 15:40 with
"(تأخّر إرسال التنبيه)" attached, then once more half an hour later. Two separate
problems produced that:

**a) I caused the repetition.** Running the older verification suite
`phase_1_5_notifications.sql` against the live project made it delete *today's*
`wird` rows for **every** group (an unscoped
`delete from notifications_log where type = 'wird' and day = today`) and then
re-run the dispatcher, which re-sent the batch to everyone. The two runs of that
suite at 15:40 and 16:05 Damascus are the two extra notifications. The suite now
scopes every delete to its own group — it can no longer touch real data.

**b) The design allowed it.** The dispatcher decided whether the day's wird had
gone out by asking "does any `wird` row exist for today?" — a global question. So
any missing row (a delete, a prune, a bug) made the next run believe the day was
un-sent and broadcast it again. It now records the day it ran in
`job_state(job = 'wird_notifications')`, so a missing row can never cause a
second broadcast. That is a real robustness fix, not just a test fix.

**c) The text.** The `(تأخّر إرسال التنبيه)` suffix is gone. The person using the
app never reads the server's scheduling details. PRD §16.16 asked for "an
explanation of the delay"; the owner's decision overrides that and the PRD note
was updated.

## 3. The notification wording

The owner's call: the app talks to people the way people talk, so the
colloquial texts stay. They were restored exactly as they were — the **only**
text change is the one asked for:

- the `(تأخّر إرسال التنبيه)` note is gone from the wird reminder. The user
  never reads the server's scheduling details, even though PRD §16.16 had
  asked for "an explanation of the delay"; the owner's decision overrides it
  and the PRD was updated.

The three texts that had no previous version (join requests) were written in
the same warm voice rather than a formal one:

| type | text |
|---|---|
| `join_requested` | «{name} بدّه ينضم إلى «{group}»» — «طلب {name} ينضم للمجموعة، والقرار إلك.» |
| `join_approved` | «أهلاً بك في «{group}»» — «وافق المدير على انضمامك، وِرد اليوم بانتظارك.» |
| `join_rejected` | «ما تمّت الموافقة على انضمامك» — ««{group}» ما وافقت على طلبك هالمرة.» |

## 4. What the client calls

```
join_group_by_code(code) -> {ok, error}          -- error: invalid_code,
                                                    too_many_attempts, banned,
                                                    account_blocked,
                                                    group_full, too_many_groups
                         -> {ok:true, pending:true}   -- waiting for approval
                         -> {ok:true, pending:false}  -- in
join_public_group(group) -> groups                -- 'open' groups only
set_join_policy(group, 'open'|'approval'|'code') -> groups
group_join_requests(group)  -> (id, user_id, display_name, avatar_url, requested_at)
approve_join_request(id)    -> groups
reject_join_request(id)     -> join_requests
cancel_join_request(id)     -> join_requests      -- requester or moderator
my_join_requests()          -> (id, group_id, group_name, pages_per_day,
                                admin_name, requested_at)
```

Errors are stable strings; the app maps them to Arabic at the wiring step.

## 5. Verification

`supabase/tests/phase_5b_join_approval.sql` — all checks pass: a code opens a
request instead of adding a member; asking twice leaves one request and one
notice; only the moderator sees the queue; approving adds the member with today's
wird (pages 1–2) and tells both sides; a decided request cannot be approved
again; refusing and withdrawing work; switching to `open` makes it joinable
without a code; `code` still joins instantly; an unknown mode is refused; and new
groups default to approval (private) / open (public).

All six earlier suites were re-run green. Two things had to be brought up to date
for the honest reasons: the pre-5b suites pin their fixtures to the instant-code
policy (they test that path, and approval is now the default), and the wird-queue
simulation clears the new batch marker instead of deleting real rows.

## 6. Files

- `supabase/migrations/20261209190000_phase_5b_join_approval.sql` (new)
- `supabase/migrations/20261209193000_phase_5b_wird_batch_watermark.sql` (new)
- `supabase/tests/phase_5b_join_approval.sql` (new)
- `supabase/functions/send-notifications/index.ts` (wording rewrite + 3 texts, v6)
- `supabase/README.md`, `PRD.md`, `tasks.md`
- brought up to date: the six older suites

## 7. Left for the wiring step

- The screens still read sample data, so the "waiting for approval" state and the
  moderator's request list are not visible in the app yet. The moderator UI needs
  a row that appears only while `group_join_requests` is non-empty.
- IP-ban enforcement in an Edge Function (the table and `is_ip_blocked` exist).
- The app needs three labels in the moderator switch — public, private with
  approval, private without approval — and the join screen must show the
  "waiting for the moderator" state.