# Reports & penalties — design of record (2026-12-15)

Status: **the reset server half is built and verified live.** The report/penalty
schema, its RPCs and every UI surface are still to come. The release is on
hold; nothing here is shipped.

## Who may reset points or pages (owner's decision)

| Actor | Scope |
| --- | --- |
| **App admin** (`profiles.is_app_admin`) | Any user, any group, or globally. Always allowed. |
| **Group admin** (`is_group_admin(p_group)`) | Only members of **that** group (`p_group` required), never across groups. |
| Regular member | Never. |

## The RPCs

```
admin_reset_user_points(p_group uuid, p_user uuid, p_scope text, p_reason text)
admin_reset_user_pages (p_group uuid, p_user uuid, p_scope text, p_reason text)
```

* `SECURITY DEFINER`, `search_path = ''`; first line refuses anyone who is
  neither an app admin nor an admin of `p_group` (`forbidden`, 42501).
* `p_scope` is `'group'` or `'global'`. Group admins may not pass `'global'`.
* `p_reason` is required (≥ 5 chars), sanitised and stored verbatim.
* Every call appends one `app_admin_actions` row: actor, target, scope, reason,
  timestamp, and the numbers before/after.
* Idempotent: a second call with the same marker state changes nothing but still
  records that it was asked.

## Why a marker, not a delete

`recompute_day_points(group, day)` rebuilds the daily ledger rows from the
completions and assignments that still exist, and `credit_referral_points`
rebuilds the referral row from the `referrals` row. **Deleting ledger rows is
therefore undone by the next recompute.** The reset is two things:

**1. A persisted marker** — `public.member_resets`, one row per member per kind
(`points` / `pages`) per scope (`group_id is null` = global), carrying
`reset_at`, `reset_day`, `reset_by` and `reason`.

**2. A guard** — BEFORE INSERT triggers on `points_ledger` and
`leaderboard_days` call `points_reset_at(group, user)` and return `NULL` for any
row whose event is at or before the marker. The event is a finished wird's own
`finished_at`, or — for a group-less row such as an invitation bonus — the
Damascus midnight of its day.

The long bodies of the recompute functions are deliberately **not** touched:
*the table is the rule*. That is what makes it hold for every writer, including
one added next year.

* the marker is written in the same statement-sized breath as the delete, so
  "before the reset" means exactly the same thing to both;
* `points_reset_at` takes the **greatest** of the member's global marker and the
  one for that group, so a group-scoped reset never touches the invitation
  bonus (`group_id is null` never matches `r.group_id = p_group`);
* `reset_at` is a timestamp and every comparison is done in Asia/Damascus — a
  reset at 23:59 and a recompute at 00:00 agree on what "before" means;
* `admin_reset_user_pages` moves `personal_page_pointer` to the group's
  `current_group_page`, which is the documented rule
  `least(greatest(pointer, group_page) + pages_per_day, 604)` — the next wird
  starts at the group's own page, with no backlog owed and no pages skipped
  ahead. It records a `pages` marker as the decision's own trail; the pointer is
  the effect. Neither reset rewrites the member's past days, so history stays
  honest.

## Who may see a report (owner, 2026-12-15)

| Actor | Sees |
| --- | --- |
| **App admin** | Every report, in every group, **with** the reporter's identity. |
| **Group admin** | Reports **of their own group only**, **with** the reporter's identity. |
| Regular member | Nothing — a report never leaves its group (RPC + RLS). |

The reporter's identity is therefore visible to the group's own admins (that is
who acts on the report) and to app admins. It is never shown to the **target**.
`group_reports` already returns the reporter to the group's admins, so no change
to that behaviour is needed — the earlier draft of this note said otherwise and
was wrong.

## Built and verified

Migration `20261215030000_member_resets_and_admin_reset_rpcs.sql`;
`supabase/tests/batch_8_member_resets.sql` (18 checks, all green live) covers
the permission matrix, the scoping (a group reset leaves the other group and the
invitation bonus alone), the recompute guard, idempotency, midnight-safety, the
pages pointer, the audit trail and the marker table's grants.

## Still to build

The **enforcement wiring beyond mute** (a suspended member's reach), and every UI
surface: the admin reports/penalties screen, the resolved report card, the member
sheet's actions, and the unified member sheet that carries them.

## Built since

Migration `20261215050000_reports_penalties.sql` —
`supabase/tests/batch_8_reports_penalties.sql` (27 checks, all green live)
covers the permission matrix (regular member refused; a group admin's reach ends
at plain members of their own group; an app admin reaches everywhere), the
reporter's identity being returned to the group's own admins, the required
reason, a mute that answers `is_muted`, refuses the muted member's own nudge and
does not follow them into another group, a points deduction that goes through
the reset RPCs, a streak reset, a group ban and its lift, the `penalty` notice to
the target, the audit trail on apply and lift, the report's settlement recording
who and how, and that no client role can read `penalties`.
`20261215060000_nudge_respects_mute.sql` wires the mute into `nudge_member`, so
the decision actually stops the member acting.
