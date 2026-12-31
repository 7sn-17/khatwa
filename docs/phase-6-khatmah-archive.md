# Step: Phase 6 (part 1) — the khatmah finishes, the archive, the restart

**Date:** 2026-12-09 · **Status:** backend complete, verified against the live
project · **PRD refs:** §6.5, §7.1, §7.2, §12.3.9, §14
**Migrations:** `20261209200000_phase_6_khatmah_archive.sql`,
`20261209201000_phase_6_certificate_payload.sql`
**Suite:** `supabase/tests/phase_6_khatmah.sql`
**Deployed:** `send-notifications` v8

## What is now true

| Piece | Behaviour |
|---|---|
| `settle_khatmah()` | Runs at the end of every midnight finalize: ten pages before the end it queues **one** heads-up per khatmah; at 604 it closes the khatmah |
| `khatmahs` | The archive: group, khatmah number, the date range, who read it, and a certificate payload |
| `restart_khatmah()` | Admin only, only once the khatmah has finished: page 1 again for the group and every member, khatmah number +1, a fresh personal reading cycle (`cycle_id`) so new pages count as new reading, and today's page-1 assignment when none exists |
| `group_khatmahs()` | Any member reads the archive (banned members excluded) |
| `groups.khatmah_number` | Which khatmah the group is on (starts at 1) |
| notification kinds | `khatmah_approaching`, `khatmah_finished` |
| retention | `notifications_log` keeps **seven days** since 2026-12-31 (ten from 2026-12-13; 60 when this phase shipped), pruned in bounded batches with every dispatch |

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

## The certificate — decided, and drafted by the app

**Owner's decision (2026-12-09):** the full certificate, drawn by the app,
professionally and pleasantly — title, group name, khatmah number, the date
range in Hijri and Gregorian, a du'a line, and every member's name with the
pages they read. It must be shareable as an image and savable.

None of that drawing is backend work. The server stores **facts**, and the app
renders them (a design-phase job): it draws the certificate widget, turns it
into a PNG and hands it to the system share sheet, and saving is the same PNG
into the gallery/files. No server image generation — free plan, and it works
offline.

**The capture must prove itself (2026-12-12).** `toImage` reads the layer that
already exists, so it never runs on a frame that is still being painted: the
export waits for `endOfFrame` (and up to three frames when a sheet is still
arriving). Its answer is then **verified** — the decoded size must match the
requested one, and the PNG must carry its signature and its final `IEND` chunk —
because a GPU whose texture limit is smaller than the requested size hands back a
clamped or partly empty image instead of failing, which is how a certificate
could be shared with missing text or elements. When the check fails the ratio
steps down (`1 → 0.75 → 0.55 → 0.4` of the safe ratio) and the image is captured
again, so a weak device gets a smaller complete image rather than a corrupt one;
only a capture that never verifies is reported as a failure. The artwork itself
is untouched: same widget, same colours, same layout.

So the payload now carries everything such a certificate needs:

```json
{
  "group": "…", "khatmah": 2, "pages": 604, "pages_per_day": 2,
  "started_day": "2026-09-01", "finished_day": "2027-06-20",
  "finished_at": "…", "member_count": 8,
  "members": [ { "name": "…", "pages_read": 604, "completed": true }, … ]
}
```

Two things were added for this: **when the khatmah started** (`started_day`, so
there is a real date range — Postgres has no Hijri calendar, so the app does
that conversion) and **how much each person read** (`pages_read`, summed from
the points ledger inside the khatmah's window).

The member list also changed source: it is no longer the roster at the closing
moment but everyone who had a wird during the khatmah. Someone who read for
months and then left keeps their place on the certificate — they earned it —
and `member_count` counts the same people as the list, so the numbers never
disagree.

Changing the wording later needs no migration: it is one jsonb column, and the
app owns the design.

## Free-plan review

See `docs/free-plan-exit-plan.md`. Headline: the database is at **15.9 MB of
500 MB (3%)**, MAU 5 of 50,000, and the only table that grew without bound was
`notifications_log` — capped at seven days since 2026-12-31 (ten from
2026-12-13; 60 when this phase shipped; see
`20261231140000_group_notifications_announcements.sql`). Two schema changes came
out of the review: that retention rule and its day index.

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
- `supabase/migrations/20261209201000_phase_6_certificate_payload.sql` (new)
- `supabase/tests/phase_6_khatmah.sql` (new)
- `supabase/functions/send-notifications/index.ts` (two new texts, v8)
- `docs/free-plan-exit-plan.md` (new)
- `supabase/README.md`, `PRD.md`, `tasks.md`

## Still open in Phase 6

- **Drawing the certificate** — the app's, in the design phase (the data is
  ready).
- **User feedback review** — there is not enough real usage to review yet.
- The optional ideas (share a page/ayah, audio, tafsir on long-press, family
  mode) stay uncommitted, as the task list says.