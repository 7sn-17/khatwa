# Reports & penalties — design of record (2026-12-15)

Status: **design agreed, not yet built.** The release is on hold; nothing here
is shipped.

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
therefore undone by the next recompute.** The reset is a persisted marker:

```sql
alter table public.group_members
  add column points_reset_at timestamptz,
  add column points_reset_by uuid references public.profiles(id),
  add column points_reset_reason text,
  add column pages_reset_at timestamptz,
  add column pages_reset_by uuid references public.profiles(id),
  add column pages_reset_reason text;
```

* every recompute path ignores events at or before the marker (a row created
  after the reset counts; the old ones never come back);
* `personal_page_pointer` and today's progress are reset for pages;
* midnight-safe by construction: the marker is a timestamp, not a day, so a
  reset at 23:59 and a recompute at 00:00 agree on what "before" means.

## Anonymity (app admin only)

A report's **reporter** is hidden from the target and from the **group
admin**; only an app admin sees it. The existing `group_reports` returns the
reporter, so this is a deliberate change to that RPC's output, not a new rule
applied to a clean slate.

## Still to build

Schema (`category`, `resolution`, `penalties`), the report/penalty RPCs and
their enforcement (mute blocks nudge, ban blocks acting/joining), the admin
reports/penalties UI, the member sheet actions, and the SQL suites named in the
mission. Each is a separate change on the held branch.
