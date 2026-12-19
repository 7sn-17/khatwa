# F) Reading-log validation — audit and plan

Status: **DONE — applied to production 2026-12-15, 13/13 green.** The
plan below is kept as the record of what was agreed and exactly what ran. The
rollback lives in `supabase/rollbacks/20261215080000_assignment_start_pointer_down.sql`
and is hand-run only.

> **Note (governance).** This plan was written while a *database-approval* gate
> existed. That gate is **removed**: a routine migration is now ordinary
> engineering work under the safeguards in `AGENTS.md` → *Database engineering
> authority*. The step below that asked for "explicit approval" is kept only as
> the historical record of how this migration shipped.

Read from source (no queries): `supabase/migrations/…` (the schema of record) and
the reader's own logic.

---

## 1. The two defects, with root causes

### Defect A — the undo pointer bug: a member is made to re-read yesterday's page

`undo_wird` deletes the completion; a trigger on that delete rolls the pointer
back:

```sql
-- on_completion_deleted()  (20261213000000_mazayada_sessions.sql:404)
update public.group_members
  set personal_page_pointer = a.start_page - 1
  where group_id = a.group_id and user_id = a.user_id
    and personal_page_pointer >= a.end_page;
```

**Root cause: the rollback is a formula, not a memory.** `personal_page_pointer`
is one scalar and there is nothing that records what it was *before* this wird
was issued, so "the way back" is implemented as "rewind to before the wird". Two
consequences, both reported:

1. **It discards every page read beyond the wird.** The guard only checks
   `pointer >= end_page`, so a pointer sitting at 100 (a bid, a mazayada session,
   or a day already read ahead) is rewound to `start_page - 1`. Nothing warns
   that those pages were lost.
2. **It can undo an earlier day's legitimate progress.** `complete_wird` accepts
   a completion dated **yesterday** (the offline queue; `20261212130000:59-65`),
   and `on_completion_created` then raises the pointer to that day's `end_page`.
   Undo today, and the pointer lands at *today's* `start_page - 1` — which is at
   or below yesterday's end. The next wird is therefore issued from a page the
   member has **already read**: *"it makes me re-read yesterday's page."*

The `greatest()` on the way up is right; the way down has no floor that means
anything.

### Defect B — the premature completion card (and the pages it credits twice)

`WirdReading` refuses a **jump** (correct) but **seeds** a run from the account's
saved reading position:

```dart
// lib/features/mushaf/application/wird_reading.dart:124
static Iterable<int> _seed(List<int> pages, int openedAt) {
  … if (openedAt < first || openedAt > last) return const <int>[];
  return [for (final page in pages) if (page >= first && page <= openedAt) page];
}
```

**Root cause: the seed treats "the saved position is inside the wird" as proof
the wird was read up to it** — the exact inference the class itself rejects for
jumps. The saved position is *account-wide and freely movable* (a surah, juz or
search jump moves it inside the wird), so:

- jump to page 18 of a 16–20 wird → the session opens at 18 → **16, 17, 18 are
  seeded as read** → read 19–20, turn past → `completionDue` is true → the
  congratulation card appears and `complete_wird` is credited, though 16–17 were
  never read. That is both the **premature popup** and the **double counting**:
  pages credited as read in a session that did not read them.
- Nothing on the client remembers the run's real high-water mark between
  sessions, so a *genuine* resume and a *jump* are indistinguishable at open
  time — the seed guesses.

**Not a defect (checked, to avoid "fixing" what works):**

- `complete_wird` is idempotent (`on conflict (assignment_id) do nothing`, and an
  early return when already completed), so the card and the button cannot score
  the day twice.
- `record_mazayada_session` filters to `p > greatest(a.end_page, pointer)`,
  deduplicated and clamped to 1–604, so a mazayada page cannot overlap the wird
  or repeat within one session.
- The reader also refuses to raise the card when the day is already completed
  server-side (`mushaf_reader_screen.dart:610`).

---

## 2. What I will validate (the checks, before any fix is written)

A new `supabase/tests/batch_9_reading_and_undo.sql`, role-switched like the
existing suites, asserting:

**A. Undo and the pointer**
1. Complete today's wird → pointer is the wird's `end_page`.
2. Undo → pointer is **exactly** the value it had when the wird was issued.
3. Board a bid, read it, then undo today's wird → the pointer does **not** jump
   below the pre-wird value (no lost reading), and the bid is cancelled.
4. Complete **yesterday's** wird from the offline queue, then complete and undo
   **today's** → the pointer still reflects yesterday's legitimate pages (the
   "re-read yesterday" regression).
5. Undo after midnight is refused (`undo_after_midnight`) — unchanged.
6. A second undo (no completion left) changes nothing.
7. A reset (`admin_reset_user_pages`) then undo → the pointer is not resurrected
   below the reset marker.

**B. No double counting**
8. A mazayada page **inside** the wird's range is refused (`nothing_new`).
9. The same page in two sessions inside one day is counted once.
10. `recompute_day_points` after an undo equals the ledger sum with no wird row
    for that day (no residual, no double).
11. A completion replayed with the same idempotency key inserts one row.

**C. Client (`WirdReading`) — pure unit tests, no DB**
12. A jump into the middle of the wird seeds nothing and `isComplete` stays
    false; reaching a page beyond the portion still raises the card with the
    «وصلت إلى ما بعد ورد اليوم» copy.
13. A jump to the wird's **last** page does not complete it; going past it asks
    the question without celebrating.
14. A genuine resume (the run's own persisted mark) continues and completes.
15. Re-opening after the card is shown does not re-raise it for the same day.

---

## 3. What the fix will look like

### Client (ships as a normal app change, no DB)

1. **Seed from the run, never from the position.** `WirdReading` gets its seed
   from a small persisted record keyed by `(group, date)`: the run's own
   high-water page, written only when a page is really shown as the next one.
   The account reading position stops being evidence of anything.
2. **`completionDue` additionally requires that this session advanced the run**
   — at least one page `saw`-ed beyond the seed. A resume may continue a run; it
   may not, by itself, complete one.
3. A jump inside the wird is not credited. Reaching any page beyond the
   portion raises the restored completion card («إنهاء الورد» / «مزايدة»); the
   old jump toast was removed on 2026-12-19 because it had replaced the card.

### Server (one migration, **written only after your approval**)

1. `daily_assignments` gains `start_pointer integer` — **the pointer the wird was
   issued from**, written by the day's wird creation (and backfilled for
   existing rows as `start_page - 1`, which is exactly today's formula and so
   changes no historical meaning).
2. `on_completion_deleted` restores `personal_page_pointer = a.start_pointer`
   instead of `a.start_page - 1`. That is the pointer's real memory: it can never
   drop below what the member had, and it can never leave a page of the wird
   unread.
3. The extra reading the undo cancels (the bid/mazayada measured against that
   assignment) is already cancelled in the same transaction, so its pointer
   effect leaving with it is consistent, not a loss.
4. Idempotent and midnight-safe: no new clock, no new job, one column and one
   changed `UPDATE`.

**Effect on existing clients:** none. `start_pointer` is server-side; build-11
clients keep calling the same RPCs with the same shapes. No client signature
changes, so no version bump and no OTA coupling.

### What I will *not* touch

- `recompute_day_points`, the ledger, the points economy (No-Action Register).
- The completion card's *timing* rule (turn past the end after a complete run) —
  it is correct; only the seed that fakes "complete" is wrong.
- The mushaf reader's promise/download behaviour.

---

## 4. Rollout

1. This plan approved by you.
2. Client fix + unit tests + the SQL suite **written**; suite verified on a
   branch/scratch database first.
3. *(Superseded — the database-approval gate no longer exists; the migration is
   applied.)* Was: **Explicit approval** before the migration ran against
   production.
4. CI green; device checklist (below).

## 5. Device checklist for F (after implementation)

1. Read a wird across two openings (close at page 7, resume at 8) → completes
   once, card appears only after turning past the end.
2. Search-jump into the middle of the wird → **no** card, gentle notice, nothing
   credited.
3. Complete, then undo → the next wird starts at the same page it started at
   today; no page is re-read and none is skipped.
4. Complete yesterday's offline, complete today, undo today → yesterday stays
   counted.
5. A mazayada can never credit a wird page.