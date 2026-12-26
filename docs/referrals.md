# Referrals — one code per member, one link per account

Owner's feature, 2026-12-13. The growth loop: a member shares a code, a friend
signs up, both are paid, and the app-wide ranking has a board that says who
brought readers in.

## The two codes

| Code | Where | Shape | Who decides |
|---|---|---|---|
| A member's invitation code | `profiles.referral_code` | **4** characters, uppercase, alphabet `ABCDEFGHJKMNPQRSTUVWXYZ23456789` (no `O/0`, `I/1/L`) | `generate_referral_code()`, assigned by a trigger on `profiles`, with the column's `CHECK` as the rule |
| A group's invite code | `groups.invite_code` | **4** characters, uppercase letters/digits | `generate_invite_code()`, the one generator `create_group` / `regenerate_invite_code` call |

Both are normalised on **both** sides: `CodeTextInputFormatter` uppercases,
strips spaces and non-alphanumerics as the member types or pastes, and the server
does `upper(btrim(...))` before it validates. `abc1`, `ABC1` and ` abc1 ` are one
code, and a code's shape is never a client's decision — the column's `CHECK` and
the generator are the rule.

## One referral, ever

```
referrals (
  invitee_id uuid primary key,        -- a second link is impossible
  inviter_id uuid references profiles on delete set null,
  code_used text, status pending|confirmed, confirmed_at, day, created_at,
  check (inviter_id is null or inviter_id <> invitee_id)
)
```

* **Once**: the primary key *is* the invitee. A retry, a race or a second code
  all fail with `already_referred` — enforced by the table, not by a flag the RPC
  remembers to check.
* **No self-referral**: the RPC answers `own_code`, and the CHECK makes it
  unwritable even by a future caller.
* **A deleted inviter breaks nothing**: the FK nulls the column instead of
  cascading, so the invitee keeps the link, their points and their history. The
  counter sync is a quiet no-op for a member who is no longer there, which is the
  path an account deletion takes.

### The flag the app reads (`profiles.has_redeemed_invite`, 2026-12-13)

The app has to know whether a member has already redeemed, to draw the Settings
gift as a checkmark rather than a form the server will only refuse. That fact
lives on the profile: `has_redeemed_invite`, set by `enter_referral_code` in the
**same transaction** as the link, monotonic, and reported by
`my_referral_stats()`.

It is a convenience and a **second witness**, never the guard. The RPC asks the
flag *and* `exists (select 1 from referrals where invitee_id = me)` before it
writes anything, and the primary key is the third lock — so a flag that was ever
wrong could not pay a member twice. A `before update of has_redeemed_invite`
trigger (`protect_redeemed_invite_flag`, SECURITY INVOKER, the `is_app_admin`
pattern) refuses a client that tries to clear it, on top of the table's own
grants.

`tests/stage_e_invite_redeem.sql` is the live proof: a valid code pays +5/+5 and
sets the flag (only the invitee's), a second code is refused with nothing more
paid, a self-redeem and an unknown code are refused, and the flag is un-writable
from a client.

## The payment

`enter_referral_code(code)` links, pays **both** sides `referral_points()` (5),
and tells both — in one transaction, so a failure leaves nothing behind.

The credit is a `points_ledger` row of its own `source` (`referral`) on the
Damascus day, **recomputed from the referrals table** rather than incremented:
the row is always `5 × (that day's invitations involving this member)`, so a
replay, a retry or a repair lands on the same number instead of paying again. It
is also its own part of the day (`referral_points`), so the points breakdown card
still adds up to the day's total, and it reaches the lifetime total and the
periodic board through the day's global row — one write, no second ledger.

Refusals keep their own names so the app answers each with one clean sentence:
`invalid_code`, `own_code`, `already_referred`. A code entered with **no
connection** is not refused: it is kept on the device
(`PendingReferralStore`) and applied by the pending pump when a surface that can
afford the request is next opened.

## The reader gate

`status` starts `pending` and becomes `confirmed` on the invitee's **first
finished wird** (a trigger on `completions`), and only confirmed referrals move
`global_totals.invitations`. That is the anti-abuse answer: the board counts
readers, not codes, so a farm of empty Google accounts moves nothing.

## The two counters, and five boards

`global_totals` gained `streak` (the member's best current personal streak
across their groups) and `invitations` (confirmed referrals), each with its own
index and each moved live by a trigger on the event that changes it — a
`group_members.personal_streak` write for the streak, a referral insert/update
for the invitations. `refresh_global_totals()` reconciles all five counters
nightly, so a trigger that was ever missed is repaired within a day.

`get_global_leaderboard` and `my_global_rank` accept `streak` and `invitations`
beside `total_points`, `khatmahs` and `periodic_points`, and every branch returns
both numbers on every row. **All five boards are an indexed read** — no scan, no
per-row subquery — and the app never sorts: it asks for a board and draws it.

## The surfaces

* **First run**: after the two permission prompts, once, «هل لديك كود دعوة؟» with
  «تأكيد» and «تخطي». A skip is a real answer and is never asked again; a valid
  code ends in the celebration; a refused one states one sentence in place and
  keeps what was typed. The first-run copy **does not** show the
  «ليس معك كود؟ اعرض كودك وشاركه» link: showing a new member their own code
  belongs in Settings, not in the prompt asking for a friend's code.
* **The redeem modal** (`RedeemInviteDialog`, `showRedeemInviteDialog`) is the
  **one** redeem surface: the first-run question and the Settings gift both open
  it, so the field, the refusals, the success state and the server call cannot
  differ. It is a `KhatwaDialogCard` like every other window — the theme's card,
  ink and muted tones, emerald for the medallion, the link and the primary
  button — so it follows day and night (the first version had a fixed dark-green
  ground, which the owner rejected: it was the only screen ignoring the
  appearance setting). An auto-uppercasing field, a «تفعيل» that dies and spins
  while the server thinks, and a celebration inside the modal (the gift becomes a
  check, the points are named). One tap sends one request — the button is dead
  while in flight and the server is idempotent behind it.
* **Settings** (owner, 2026-12-13): a quiet **gift** in the header, beside the
  «حسابك ونشاطك» subtitle — the same card-coloured circle as the control opposite
  it, with only the glyph in gold, because a gold-filled chip competed with the
  screen's title. It opens the modal; once a code has been redeemed it is a
  **checkmark** for ever, and tapping it says «لقد قمت بتفعيل كود دعوة مسبقاً»
  instead of opening a field that cannot work.
* **«كودك» is the modal's second face** (owner, 2026-12-13): in the Settings
  gift, a link under the field turns the window into the member's **own** code —
  big and tappable to copy, with «نسخ الكود» and «مشاركة الدعوة» (the one ready
  message) — and a link under it returns to entering a friend's. The first-run
  prompt passes `showOwnCode: false`, so that route into the own-code face is
  hidden there. The large invitation card is gone; its two jobs are the gift and
  «مشاركة التطبيق».
* **The ranking's «؟»** sits in the screen's header beside the filter and
  explains **all five boards** (`RankingHelpDialog`) — invitations included —
  because the question belongs to the screen, not to one board.
* **The share message** is `AppConstants.referralShareAr` — the **one** copy in
  the app, used by «مشاركة التطبيق» and by the invitation alike (owner,
  2026-12-13). It is fixed Arabic, off the l10n pipeline (it lands in WhatsApp,
  and the reader's language has nothing to do with the sharer's), and the share
  control waits for the code before it opens the sheet: a broken invitation is
  the one outcome that is never allowed. It lists the app's key features (daily
  group wird, mushaf with tafsir and listening, adhkar and duas, prayer times
  and reminders, ranking/badges/statistics) and links the website
  (`https://7sn-17.github.io`) rather than an APK. `AppConstants.shareInviteAr`
  is the matching group invitation: group name, daily-wird line, group code and
  the same website link.

## Redeem is idempotent, and a reader counts at once (2026-12-15)

Two corrections found by the live audit:

* **A replay of the same code is the same success.** The RPC used to answer
  `already_referred` on any second call, so a lost response could tell a member
  who had really redeemed that they had not. `enter_referral_code` now returns
  the prior success (same inviter, same `points`) when the stored `code_used`
  matches; a *different* code is still refused.
* **An invitee who already reads is confirmed immediately.** Confirmation was
  only ever stamped by a `completions` insert *after* the link, so a member who
  was already reading stayed `pending` for ever and the «الدعوات» board never
  counted them — which is why a real invitation could leave the board empty. The
  link is now inserted as `confirmed` when the invitee has any completion, and
  existing pending rows were backfilled.
* The offline pump (`pendingReferralProvider`) had **no consumer**; the
  connectivity watch now drives it whenever the probe answers online, so a code
  entered offline lands as the modal promises.
