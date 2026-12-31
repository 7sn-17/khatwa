# One-group system (2026-12-28)

A member belongs to **exactly one active group** at any time (or none before
the first join). Pages read, points, streak, completed khatmas and the personal
reading pointer are the member's own: leaving, joining, being migrated or a
group being deleted never deletes, resets or reduces them.

## Server

Migrations: `20261228010000_one_group_schema.sql`,
`20261228020000_one_group_functions.sql`,
`20261228030000_transfer_advance_bids.sql`,
`20261228040000_pointer_live_and_backlog_points.sql`. Tests:
`one_group_system.sql`, `one_group_migration.sql`, `device_test_fixes.sql`
plus the refreshed harness.

- **Personal progress:** `user_progress` (`page_pointer`, `personal_streak`,
  `last_completed_day`, `cycle_id`) is mirrored from the single membership by
  trigger and survives membership deletion. `global_totals` reads the personal
  streak; `points_ledger`, `daily_assignments`, `bids`, `khatmahs` and
  `khatmah_members` detach instead of cascading when a group is deleted.
- **Reading cycles:** `page_reads` is keyed by `(user_id, day, page, cycle_id)`;
  `page_credits(user_id, cycle_id, page)` guarantees one credit per page per
  cycle. A transfer or bidder exception never re-credits pages already credited
  in the current cycle; `restart_khatmah` issues a fresh `cycle_id`, so the new
  khatmah's pages count as genuinely new reading (604 + 5 = 609).
- **Membership gate:** `create_group`, `join_public_group`, `join_group_by_code`
  and `approve_join_request` run through `join_group_core` /
  `leave_group_internal` with a per-user advisory lock and one transaction:
  - joining/creating while in another group leaves the old group atomically
    (admin transfers to the oldest remaining member and is notified; a sole
    member's group is deleted);
  - joining a target whose every member/bid is behind the caller's personal
    pointer is refused with `ahead_of_group:<user>:<group>` (distinct refusal
    popup in the app); an active/completed bid reaching the caller's page is
    the bidder exception;
  - a unique partial index `group_members_one_active_per_user_idx` on
    `(user_id) where not is_banned` backs the rule for non-banned memberships;
  - `group_preview_by_code` resolves the target name without joining so the
    confirmation popup can name it.
- **Backlog / current page:** joining a group ahead of the pointer creates the
  full contiguous assignment from the pointer to the group's current wird end
  (no cap). Backlog/late pages count in the pages ranking and earn **1 point per two
  backlog pages per day**; due points use only today's due portion (or the
  member's own next pages when ahead). `daily_assignments.current_page` (with `start_page` mirrored for
  compatibility) follows the reader's current page **both ways**: every settled
  page turn records live immediately with its `shown_at`, the newest shown page
  wins (offline older events cannot resurrect an older number), and turning
  backward moves the displayed start back. The personal pointer
  (`user_progress.page_pointer` / `group_members.personal_page_pointer`) is the
  furthest legitimately reached page and never regresses on sync, migration or
  group edits. Next day's assignment (batch, lazy Today, join, admin refresh)
  starts from the last stopped page — a prior pending/missed/frozen row's
  `current_page`, else its `start_page - 1`; a completed day keeps the trusted
  pointer — via `member_progress_base`, so an opened page that advanced the
  pointer cannot wipe the backlog (`20261229090000_reader_backlog_carry.sql`,
  one-time repair included); `record_reading_page` claims `page_credits` before inserting
  `page_reads`, so no page is double-counted in a cycle across re-reads,
  re-syncs, transfers or bidder exceptions. «أنهيت وردي» still credits the whole
  assignment without requiring in-app reading, and reading past the wird end
  advances the pointer with bidding rules unchanged.
- **Bidder exception display:** when the joiner's pointer is ahead of the new
  group's current page, `transfer_advances` records the already-read pages and
  `group_bids` returns them as completed bidding (`is_transfer = true`) for the
  bidders card/badges; the member's own bid controls ignore transfer rows and
  no points or page credits are created (`20261228030000_transfer_advance_bids.sql`).
- **Streaks:** `recompute_user_streak` computes the personal streak across the
  member's whole assignment history, so leaving/joining does not reset it.
- **Khatmah restart:** resets the group/pointers and starts a fresh cycle; if
  today has no assignment, it hands out page 1 today like the first khatmah.
- **Migration:** `migrate_to_one_group()` keeps each multi-group user in the
  last group where they finished a wird (else the oldest active group they
  joined), removes other memberships with admin transfer/sole deletion, sends
  one `group_migrated` notice, updates kept pointers to the preserved personal
  progress, returns a JSON report and is idempotent.

## App

- **Dialogs:** `showLeaveCurrentGroupConfirm` (concise centred popup: title,
  one auto-leave line, «صفحاتك ونقاطك وسلسلتك سوف تبقى معك.», تأكيد/إلغاء) and
  `showAheadBlockedDialog` (danger medallion, reason with both page numbers,
  single «حسناً» button). Their buttons match the Edit Name dialog design:
  soft `TextButton` cancel, emerald/danger `ElevatedButton` confirm, radius 16,
  minHeight 48, 15/w700, maxLines 2. Public join, join-by-code, and creating a
  group while in one all use the confirmation; a user with no group joins
  directly.
- **Groups screen:** original title row with the plus (create) and hash (join
  by code) icons restored; search bar directly under the title with a compact
  12px gap to the first section (same with or without a group); then
  «مجموعتي» (name, members, wird progress, tap opens the group; absent with no
  heading when the user has no group), then «مجموعات يمكنك الانضمام إليها»
  (public cards), then a polished green bottom card with a centered group icon
  and the clear line «إن كنت تبحث عن مجموعة ولم تجدها، اضغط على الرمز وأدخل
  الكود، أو أنشئ مجموعة.» above two side-by-side buttons for «إنشاء مجموعة
  خاصة» and «الانضمام برمز». The group progress percentage is
  labelled «14% من الختمة» (same label on the statistics group row; existing
  group-screen/admin labels stay).
- **Ranking:** any podium tie of two or more (rank 1, 2 or 3, any
  classification/period) opens the tied-user sheet; rows open profiles.
- **Adhkar card:** `AdhkarTodayCard` vertical padding reduced to 12 top/bottom
  (18 for the in-progress progress line) while the 18 sides are unchanged.
- **Today card:** no group-selector pill; shorter card with a resized
  decorative arc; surah name shown in gold beside the page count (like the
  group screen card). The backlog range starts at `start_page` before live
  reading (20, never 19) and follows the server's `current_page` (34 ← 89 after
  reaching 34; backward navigation moves it back) while the remaining count
  excludes the leading current page.
- **Verification badge sheet:** badge glyph first, title below, then meaning;
  top-corner X has room and `Clip.none` so it is never clipped.
- **About:** six feature cards (the original four + adhkar + prayer times) in
  the same tile design.

## Delivery

The trial is a **test build only** (`test_build=true`): no GitHub Release, no
OTA patch, no mirrors, no new assets/native/pubspec changes. The real launch
is an OTA patch on the current official release.

Production migration report (2026-12-28, `nauuumdjpdqnqgcdtwkb`):
`users_migrated=13`, `groups_involved=8`, `memberships_removed=20`,
`groups_deleted=1`, `admin_transfers=0`, `manual_review=[]`; page reads,
assignments and ledger rows preserved; 13 `group_migrated` notices delivered;
`send-notifications` v29 deployed (`verify_jwt: false`).
`20261228040000_pointer_live_and_backlog_points` was also applied: it added and
backfilled `current_page/current_page_at`, reconciled pointers to the furthest
stored page (mismatch 0, progress rows 93), replaced `record_reading_page` with
the `p_seen_at`/credit-first version and applied due-only backlog scoring.
