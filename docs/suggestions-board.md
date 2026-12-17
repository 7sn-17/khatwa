# «رأيك مسموع» — the suggestions board

A public, in-app board where any signed-in member proposes an idea, everyone
votes by liking, and the app admin moves a suggestion through
«قيد التنفيذ» → «تم تنفيذها» — or deletes it, with an undo.

The feature was specified in full by the product owner; this note records what
was built, the invariants that must not be reopened, and where each piece lives.

## No sender, no clock

- `suggestions` has **no** `author_id`, `user_id`, `created_by`, `sender_id` or
  `is_anonymous` column. No read returns a name, a photo or a date, so there is
  nothing to hide and no mask to forget.
- There is therefore **no «اقتراحك» badge** and **no member-side delete**: the
  app genuinely does not know whose suggestion it is. Only the app admin deletes.
- Likes **do** know their member — one row per member per suggestion (the
  composite primary key is the rule) — because a vote is not an authorship.
- No card shows a time of any kind: no «قبل يومين», no creation time, no
  completion time. `created_at` / `completed_at` exist for ordering only
  (`suggestions_active_likes_idx`, `suggestions_done_idx`) and are never in the
  returned shape.
- The anti-abuse counter stores no identity either: `suggestion_sends` is keyed by
  `md5(member || Damascus day)` and pruned on every create, so yesterday's key can
  never be matched to today's and no row names a person.

## Server

`supabase/migrations/*_batch_7_suggestions.sql`, proven live by
`supabase/tests/batch_7_suggestions.sql` (29 checks).

| Object | What it does |
| --- | --- |
| `suggestions` | title (8..60 trimmed), body (≤300), one of four categories, one of three states, a like **counter** (moved by a trigger, never by the app), `completed_at` for ordering, soft delete (`deleted_at`, `deleted_by`) |
| `suggestion_likes` | `(suggestion_id, user_id)` primary key: one like per member |
| `suggestion_sends` | the daily creation counter, under a daily hash |
| `list_suggestions(sort, scope, limit, offset)` | one page in the one public shape; `active` = everything not implemented, `done` = implemented; `likes` orders by count then newest, `newest` by creation |
| `get_suggestion_stats()` | active / in progress / implemented |
| `create_suggestion(title, body, category)` | validates and stores **no sender**; at most ten a day |
| `set_suggestion_like(id, liked)` | write the caller's like **as the state they mean**; idempotent both ways (saying «I like this» twice is one like), returning the settled public row. The app calls this. |
| `toggle_suggestion_like(id)` | add or remove, returning the settled row — kept for the builds already in the wild |
| `admin_set_suggestion_status(id, status)` | app admin only; sets/clears `completed_at` |
| `admin_delete_suggestion(id)` / `admin_restore_suggestion(id)` | app admin only; soft delete + undo, each appended to the insert-only `app_admin_actions` |

Both tables are **revoked** from `anon`/`authenticated` with RLS on, so every
call goes through an RPC and the server — not a hidden button — is what refuses
a member who is not the app admin. All seven admin/read RPCs open with their
guard.

## App layers

- `lib/data/models/suggestion.dart` — the whole display model (id, title, body,
  category, status, `likesCount`, `likedByMe`) with `copyWith`; plus the
  `SuggestionCategory`, `SuggestionStatus` and `SuggestionSort` enums and their
  wire values.
- `lib/data/models/suggestion_stats.dart`, `lib/data/repositories/suggestions_repository.dart`
  — one RPC per method, mapping the server's names to `SuggestionError`.
- `lib/logic/providers/suggestions_provider.dart` — `suggestionStatsProvider`
  and the `SuggestionsBoard` notifier: both lists, paging in batches of 30, the
  optimistic like (settled by the server's row, rolled back on refusal), the
  local re-sort the screen triggers after ~520 ms, the state move between lists,
  and delete/restore with the remembered position.
- `lib/ui/screens/suggestions/` — the screen and its parts
  (`suggestions_hero.dart`, `suggestion_card.dart`, `admin_mode_panel.dart`,
  `admin_suggestion_controls.dart`, `done_suggestions_section.dart`,
  `send_suggestion_sheet.dart`, `suggestion_copy.dart`).
- `lib/ui/widgets/design/khatwa_megaphone.dart` — the one approved mark
  (Hugeicons **Megaphone 02**, stroke rounded), used by the Today bar, the send
  sheet and the empty state.

## Screen

1. Header: circular back, «رأيك مسموع», «اقترح، وصوّت على ما يعجبك، وتابع ما يُنفَّذ».
2. The hero: «خطوة تكبر بأفكاركم» and the three **server** counts.
3. Admin mode — rendered only for `my_app_admin`; turning it off resets its work
   list to «الكل».
4. «الترتيب»: «الأكثر إعجاباً» (default) or «الأحدث».
5. The active cards. Rank circle + category at the top («الأكثر طلباً» for first
   place in like order only), title, body, and the like alone at the bottom
   between two hairlines.
6. «تم تنفيذها», closed by default; inside: no rank, no crown.
7. The floating «أرسل اقتراحك», centred, 18dp above the safe area.

Motion: a 250 ms fade + 6dp rise on entry, a 380 ms elastic rise for the floating
button, a 0.6→1.35→1 heart pulse on a like (skipped under reduce-motion), the
6.5 s calm gold bar for «قيد التنفيذ» (still under reduce-motion), a 300 ms
chevron on the implemented section, and a 1.6 s gold ring on a fresh post.
`MediaQuery.disableAnimationsOf` is honoured throughout.

The like re-sort waits ~520 ms so the card does not jump out from under the
finger; the scroll position is preserved, because the cards are keyed by id.

## Admin

- The panel and the per-card tools are **not built** for anyone else: not
  hidden, not disabled — absent from the tree.
- A state change moves the card between the two lists and is announced with a
  top toast carrying «تراجع»; the undo restores the previous state.
- Delete asks first in the centred confirmation, naming the title only (there is
  no author to name), then removes the card and offers «تراجع», which restores
  the row with its state and its likes in its old place.
- Every admin write is one RPC; two writes on the same card cannot race (the
  card's controls are dead while its write is in flight).

## Accessibility

- The megaphone has its own label; the like announces pressed/unpressed plus the
  count; the implemented bar announces expanded/collapsed; sort and state
  options announce the selected one; the rank is read as the position in like
  order.
- State never depends on colour alone: «قيد التنفيذ» and «تم تنفيذها» are words
  with icons.

## The send button (owner's report, 2026-12-15)

«إرسال الاقتراح» did nothing for everyone, the owner included. The server was
never the cause: `create_suggestion` keeps the same `(text, text, text) → jsonb`
contract it has had since batch 7, its grants are intact, and there is no second
overload to make PostgREST's resolution ambiguous — so an older client is **not**
the problem, and no update is required to send a suggestion.

The sheet gated its own button on the title being **eight characters**, and the
gate was silent: below eight, `onTap` was `null`, so a tap produced nothing —
no spinner, no sentence, no server round trip. Arabic titles are compact
(«وضع ليلي» is seven characters), so the member's reasonable short title simply
read as a broken button.

The rule itself is the server's and stays. What changed is that the button now
**answers every tap**: the title is checked locally first and a refusal is
written in place («اكتب عنواناً أوضح: ثمانية أحرف على الأقل.»), right above the
kept draft; the hint beside the button names the minimum before it is reached;
and the button is dead only while its own request is in flight, which is the one
state where a second post would be a real bug. `test/ui/send_suggestion_sheet_test.dart`
drives the real sheet through its real route and holds all of it down.

## The badge on the megaphone (owner, 2026-12-15)

The board had no way of telling anyone it was alive: a suggestion posted by
someone else, an answer from the app admin, or an idea moving to «قيد التنفيذ»
all happened where the member was not looking. The megaphone now carries the
**same numbered badge as the bell** — one widget (`BadgeCount`) for both, so the
two can never drift into different shapes or corners — because it is the same
kind of news.

What the number counts, and why it is cheap:

- `suggestions.status_changed_at` (a new column, moved by a `BEFORE UPDATE OF
  status` trigger) is when a suggestion last **moved**. The count reads the
  greatest of a suggestion's three moments — created, moved, answered — so one
  suggestion is one unit however many times it changes, and an edit that is not
  a move raises nothing.
- `profiles.suggestions_seen_at` is when the member last **opened the board**.
  It is written by `mark_suggestions_seen()` alone: no INSERT/UPDATE grant names
  the column, so a client cannot move it (reading one's own value is allowed and
  harmless — it is that member's own timestamp, and RLS scopes the row).
- `suggestions_unseen_count()` is **one integer**: no author, no rows. A
  member's own post is not news to them, and a deleted suggestion is gone.

The board answers the badge by being opened (`SuggestionsScreen.initState` calls
`markSeen()` and invalidates the count, fail-soft: a board that opened is a
board that opened). A change made in the same instant as the look is not news —
the count is strictly `>`, which is also what makes the rule testable inside one
transaction.

`supabase/tests/batch_15_suggestions_badge.sql` proves the ten rules (own post
excluded, move counts, reply counts, one unit per suggestion, deleted gone, the
mark settles it, and the two guards).

## Where it is checked

`test/logic/suggestions_board_test.dart` (both lists, optimistic like, rollback,
tie order, list moves, delete/undo, insertion point),
`test/ui/suggestion_card_test.dart` (what a card draws and what it never draws:
no author, no date, no admin tools unless handed in) and
`test/ui/send_suggestion_sheet_test.dart` (the button's own contract: a short
title refused in place with the draft kept, a ready draft posted exactly once,
one post from a double tap, and the sheet closing only on the server's answer).
The server rules are held by `supabase/tests/batch_7_suggestions.sql`.
## The enter-on-open rule, and the two guards

- `batch_15` also asserts that a client **cannot write** `suggestions_seen_at`
  (a permission error, not a silent no-op) and that `authenticated` with no
  claims at all is refused `not_authenticated` by the count.
- Reading one's own `suggestions_seen_at` is allowed: `profiles` carries a
  table-level SELECT grant, RLS scopes the row to its owner, and the value is
  that member's own timestamp. Only the write is the server's.
