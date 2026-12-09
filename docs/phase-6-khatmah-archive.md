# Step: Phase 6 (part 1) — the khatmah finishes, the archive, the restart

**Date:** 2026-12-09 · **Status:** backend complete, verified against the live
project · **PRD refs:** §6.5, §7.1, §7.2, §12.3.9, §14
**Migration:** `supabase/migrations/20261209200000_phase_6_khatmah_archive.sql`
**Suite:** `supabase/tests/phase_6_khatmah.sql`
**Deployed:** `send-notifications` v8

## What is now true

| Piece | Behaviour |
|---|---|
| `settle_khatmah()` | Runs at the end of every midnight finalize: ten pages before the end it queues **one** heads-up per khatmah; at 604 it closes the khatmah |
| `khatmahs` | The archive: group, khatmah number, the day, how many members, and a certificate payload |
| `restart_khatmah()` | Admin only, only once the khatmah has finished: page 1 again for the group and every member, khatmah number +1 |
| `group_khatmahs()` | Any member reads the archive (banned members excluded) |
| `groups.khatmah_number` | Which khatmah the group is on (starts at 1) |
| notification kinds | `khatmah_approaching`, `khatmah_finished` |
| retention | `notifications_log` keeps 60 days, purged once a day |

### The khatmah is the schedule

`current_group_page` walks to 604 and stops. The night it reaches 604 the
khatmah is closed — regardless of whether every member finished, which matches
how the wird itself works: the group's schedule advances by `pages_per_day`
every night, and each member's own pointer follows what they actually read. A
member who fell behind keeps receiving their own next pages (they finish their
own 604-page journey); the certificate records who completed.

Closing is idempotent: re-finalizing the same day (a late offline finish)
re-runs `settle_khatmah`, and the archive row and the notices are keyed so
nothing is duplicated.

### The heads-up

Ten pages or fewer → one `khatmah_approaching` per member **per khatmah**, not
per day. The first night the pointer enters that window it goes out once; the
following nights add nothing (same dedupe key). A jump of more than ten pages
in one night skips the heads-up and goes straight to the finish notice, which
is the right trade: the finish is the message that matters.

### Restarting

`restart_khatmah` refuses while the schedule is under 604 (`khatmah_not_finished`)
and for anyone but the admin (`not_admin`). When it runs it:

- sets `current_group_page = 0` and `khatmah_number = khatmah_number + 1`;
- resets every member's `personal_page_pointer` to 0;
- cancels any bid still open (it belonged to the old khatmah);
- deletes today's **pending** wird (it was from the old khatmah) and leaves a
  completed one as history, so nobody's day is judged against the wrong pages.

The new khatmah starts with the next 06:00 distribution from page 1 — which is
why restarting right after the midnight close is the natural moment.

The archive is kept: `group_khatmahs` still returns khatmah 1, its date and its
member list, so the certificate can be reopened at any time.

## The certificate — stored, not yet worded

The task says the certificate's content is decided with the product owner, so
the server stores **data**, not a design. Each archive row carries:

```json
{
  "group": "…", "khatmah": 1, "pages": 604,
  "finished_day": "…", "finished_at": "…", "member_count": 8,
  "members": [ { "name": "…", "completed": true }, … ]
}
```

The app renders it and shares it as an image, which keeps the server out of
image generation entirely (free plan). The wording — title, a verse or du'a,
Hijri date, whether every member is listed or only those who completed — is
open, and changing it needs no migration.

## Free-plan review

See `docs/free-plan-exit-plan.md`. Headline: the database is at **15.9 MB of
500 MB (3%)**, MAU 5 of 50,000, and the only table that grew without bound was
`notifications_log` — now capped at 60 days. Two schema changes came out of the
review: that retention rule and its day index.

## Verification

`supabase/tests/phase_6_khatmah.sql` — all checks pass: four pages left queues
one notice per member and archives nothing; the same day finalized twice does
not repeat it; reaching 604 archives the khatmah with the group name, number,
member count and a two-member certificate payload, and notifies everyone; a
member reads the archive while a stranger is refused; a non-admin cannot
restart; restart puts everything back on page 1 with khatmah 2 and keeps the
archive; restarting an unfinished khatmah is refused; the closing helper is not
callable by a client.

Regressions re-run green: `phase_1_core_mvp`, `phase_1_5_notifications`,
`phase_1_7_robustness`, `phase_4_points_bids_freeze`,
`phase_5_public_groups_reports_bans`.

One real mistake was caught this way: re-creating `finalize_group_day` from the
original file silently dropped the Phase 5 "do not advance an undistributed day"
guard. The `phase_1_7` suite failed exactly there, and the definition was fixed
to match the latest one.

## Files

- `supabase/migrations/20261209200000_phase_6_khatmah_archive.sql` (new)
- `supabase/tests/phase_6_khatmah.sql` (new)
- `supabase/functions/send-notifications/index.ts` (two new texts, v8)
- `docs/free-plan-exit-plan.md` (new)
- `supabase/README.md`, `PRD.md`, `tasks.md`

## Still open in Phase 6

- **The certificate wording/design** — waiting on the product owner.
- **A future benefit for points** — the owner's decision.
- **User feedback review** — there is not enough real usage to review yet.
- The optional ideas (share a page/ayah, audio, tafsir on long-press, family
  mode) stay uncommitted, as the task list says.