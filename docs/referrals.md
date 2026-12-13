# Referrals — one code per member, one link per account

Owner's feature, 2026-12-13. The growth loop: a member shares a code, a friend
signs up, both are paid, and the app-wide ranking has a board that says who
brought readers in.

## The two codes

| Code | Where | Shape | Who decides |
|---|---|---|---|
| A member's invitation code | `profiles.referral_code` | **6** characters, uppercase, alphabet `ABCDEFGHJKMNPQRSTUVWXYZ23456789` (no `O/0`, `I/1/L`) | `generate_referral_code()`, assigned by a trigger on `profiles` |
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
  keeps what was typed.
* **The Profile hub** (`ReferralCard`): the code in large copyable letters,
  «أصدقاء انضموا: N», «نسخ الكود» and «مشاركة الدعوة».
* **The leaderboard's «؟»**: how invitations work, what they pay, and the same
  card — so a member never leaves the board to find their code. One widget for
  both, so the two can never disagree.
* **The share message** is fixed Arabic, off the l10n pipeline (it lands in
  WhatsApp, and the reader's language has nothing to do with the sharer's). The
  share button stays dead until the code has really arrived: a broken invitation
  is the one outcome that is never allowed.
