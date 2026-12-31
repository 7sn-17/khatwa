# Mazayada sessions

A **mazayada** is extra Quran reading *after* the day's wird is finished. It is
one feature with two ways in, and both end in one row of `bids`:

- **the sheet** pledges pages up front — «زايد +N» on the wird card, the flow
  that has always been there;
- **the reader** measures what was really read. The member reaches the end of
  their wird, the completion card offers «مزايدة», they keep reading, and
  «إنهاء مزايدة» records the session.

There is **no third mode**: every page beyond the wird through this flow is a
mazayada, and every mazayada is a row of `bids` — the same pointer, the same
points, the same boards, the same notices.

## The reader's flow

1. The member opens their wird («اقرأ الآن»), so the reader is handed the
   assignment and its group.
2. `WirdReading` (`lib/features/mushaf/application/wird_reading.dart`) collects
   the pages that have been read in order, starting with the opening page when
   the reader opens at the wird's first page (plus a device-local resume hint).
3. When the member reaches **any page beyond** the wird's last page while the
   wird is still open, the completion card is raised (once per opening). Landing
   on the last page is **not** the trigger: they are still reading it, and the
   card over it rushes them (owner, 2026-12-13). The rule lives in one place —
   `WirdReading.completionDue` — so while they sit on the last page the ordinary
   «أنهيت وردي» button in the overlay is the way to finish, and the card belongs
   to the page past the end. If the run was not read in full, the same card uses
   the «وصلت إلى ما بعد ورد اليوم» wording instead of «أتممت وردك اليومي»; the two
   actions are unchanged. The old jump toast was removed (2026-12-19) because it
   replaced this card and also fired on the first normal page turn. It
   carries the owner's exact words, the pages done, and exactly two actions:
   - **«إنهاء الورد»** — the wird is finished through the ancient flow
     (`onFinishWird`), and the reader closes;
   - **«مزايدة»** — the wird is finished **first** (the very same provider write
     اليوم makes, so the two screens can never disagree about the day), and then
     a session opens. The reader stays exactly where it is.
4. Leaving the reader (back/close), pausing the app or a killed app closes the
   open session immediately; a killed app's persisted session is recovered and
   closed on next launch. Only a page whose 25s completed is counted, and the
   same page can never be counted twice.
5. Pages count only after **25 continuous seconds** on screen (one cancellable
   Timer per page; leaving cancels and returning restarts). The page behind the
   completion card never counts while it is open; «إنهاء الورد» leaves it
   uncounted, while «مزايدة» starts its 25 seconds from that press. While a
   session is open, a bar sits at the bottom with «مزايدة جارية», the pages
   read, and **«إنهاء مزايدة»**. The pager is inset by the bar's height, so
   the page is never covered, and the bar does **not** hide with the chrome — the
   owner's rule is that the button stays visible for the whole session.
5. «إنهاء مزايدة» records the session and returns the member to the screen they
   came from. Nothing else is asked of them.

The card is not dismissible: an outside tap and a back press both leave the
question open, because a third way out would answer nothing.

## The record

One row per session (`bids`, Phase 4, reworked 2026-12-13):

| column | what it means for a session |
|---|---|
| `bid_start_page` / `bid_end_page` | the window that was counted |
| `extra_pages` | the pages counted (the pages really shown, filtered) |
| `status` | `active` (pledged, not read yet) or `completed` (a fact) |
| `started_at` | when the session began (client time, clamped to the Damascus day) |
| `completed_at` | when it was recorded |
| `idempotency_key` | set only on a measured session: what makes a retry the same session |

A day can hold **several** rows: the `unique (assignment_id)` rule is gone, and a
completed session is never rewritten — a new one opens instead. That is the same
guarantee the old single-row rule kept (nothing that counted can be rewritten),
without forbidding a second session.

## Integrity, by construction

- **Nothing is counted twice.** A session may only count pages *above the
  member's own pointer* (`personal_page_pointer`), which every completed session
  advances. A page already counted — or the wird's own — can never be counted
  again, however the member reads, re-reads, or jumps.
- **A pledge follows the reading.** If the member pledged pages from the sheet
  and then read in the reader, the measured session shrinks the open pledge past
  what was read; a pledge the reading has overtaken is finished by it. The pages
  live in exactly one record.
- **A retry is the same session.** The measured record is made with an
  idempotency key (exactly like `complete_wird`), so a double tap, a dropped
  answer or an offline sync can never make a second one.
- **Every page is paid, with no daily cap (owner, 2026-12-31).** The day's
  points are the day's sessions **summed**, at 1 point a page with no cap;
  counted pages are also uncapped. Splitting the reading into five sessions pays
  exactly what reading it in one pays, and reading more is worth more. Only the
  wird's own pages carry a cap — 20 (see `docs/points-economy.md`).
- **Notices follow real changes.** A first bid announces its pages; raising an
  open bid announces only the added amount («فلان زايد فوق مزايدته بصفحتين»);
  a new session after a completed one announces as an addition; decreasing or
  cancelling sends no notice. Retries/replays/offline sync never duplicate one.
- **The sheet is state-aware and guarded.** Never bid: pages/range + confirm.
  Active: current bid range, increase/decrease preview (old → new), read now,
  cancel, and «أنهيت مزايدتي» when the wird is finished. Completed: summary +
  new session. Every mutation disables all buttons immediately, shows a spinner
  on the pressed button, reports refusals in Arabic inline and keeps state on
  failure; success refreshes the card immediately. Offline actions queue and
  overlay optimistically.
- **A day owns its sessions.** The device drops an open session that began
  before midnight (Damascus), and the server refuses a session that is not
  today's. Nothing spans two days.
- **The wird comes first.** `record_mazayada_session` refuses
  (`finish_wird_first`) until the assignment is completed — which is why the card
  writes the wird's own completion *before* it opens the session.
- **Undo takes it back.** `undo_wird` cancels a measured session (its reading
  belonged to a wird that no longer counts), returns a *commitment* to `active`
  so it can be finished again, and rolls the pointer back. The day is recomputed
  either way.

## The client state

- `MazayadaSessionStore` (`lib/logic/services/`) holds the **open** session (at
  most one: the assignment, when it began, and the pages seen — a set, so a page
  read twice is one page) and a **queue** of sessions that ended without the
  server answering.
- `mazayadaSessionControllerProvider(assignmentId)` is the one state the reader
  and اليوم share: one session, whichever surface started it.
- `pendingMazayada` pushes the queue (best effort) from the surfaces that can
  afford the request — the reader, and Today after a pull-to-refresh — and the
  shared ordered offline queue (`docs/offline-mode.md`) sends wird finish first,
  then the measured session. Until it does, the member is told the truth
  («سُجّلت مزايدتك على جهازك وستُزامن…»).

## Surfaces

- **The reader** — the card, the session bar, and the only place a session is
  started or ended by reading.
- **اليوم / a group's الورد tab** — the card's states come from the day's
  numbers: `bidPages` (every session, open or confirmed) against `bidAwarded`
  (the confirmed part), so «مزايد ولم يُنهِ» cannot be hidden by a session that
  already counted. «أنهيت مزايدتي» confirms **every** open session in one call
  (`complete_mazayada`), and «اقرأ الآن» resumes an open session where it left
  off.
- **The bidder badges and the day view** — one row per bidder per day, summed
  (`group_bids`), with `counted_pages` for the part that scored.
- **The boards and the ledger** — unchanged: `recompute_day_points` now sums the
  day's sessions per assignment instead of reading a single row.

## Verification

- `supabase/tests/mazayada_sessions.sql` — 20 live checks: sessions side by side,
  an idempotent replay, the pointer floor, the cap across sessions, the pledge
  follow, `finish_wird_first`, the start-time clamp, and undo.
- `test/features/mushaf/wird_reading_test.dart` — the completion rule (a jump is
  not reading; reading back and forth counts once; a wird read across two
  openings completes).
- `test/logic/mazayada_session_test.dart` — the session set, the day it belongs
  to, and the offline queue.
- `test/ui/mushaf_done_card_test.dart` — the owner's words, exactly two actions,
  and that a tap outside or a back press cannot dismiss the card.
- The device pass: reading a wird to its end and seeing the card, taking both
  answers, and ending a session that shows up on اليوم and in the group.

## A mazayada counts the next page only (2026-12-15)

A session used to be one device-wide open slot, and it added whichever page the
reader showed. Both were wrong:

* the open session is now stored **per assignment** (`mazayada_open_session:<id>`),
  so starting one in another group cannot replace it;
* `sawPage` accepts only the page **after** the highest one already read, so a
  jump adds nothing;
* the session starts at the page actually on screen, never at a phantom
  `_wirdEndPage + 1` the member never saw.

Server-side reading-log validation (contiguity, dwell, per-sitting bounds) is the
next step; see `docs/mushaf-reader.md`.
