# Verification badges

The app draws three owner-approved verification marks beside member names,
using the exact SVG files under `assets/verification_badges/` verbatim through
`flutter_svg`. They are a separate system from achievement badges.

| Tier | Meaning | Source | SVG |
|---|---|---|---|
| Gold | App owner and developer | Server-owned `profiles.is_verified_owner` (email seed + protected trigger) | `Twitter_Verified_Badge_Gold.svg` |
| Gray | Admin / moderator | Manually assigned/removed by an app admin | `Twitter_Verified_Badge_Gray.svg` |
| Blue | Trusted user / supporter | Manually assigned/removed by an app admin | `Twitter_Verified_Badge.svg` |

Gold takes precedence if a manual flag is also stored on the owner account.
The only edit allowed to the provided SVGs is in the gold file: the
`#D18800` shadow path (`path6`, under the check cut-out) was deleted so the
check is a clean transparent cut-out showing the background through it in
light and dark. Shapes, gradients, colours and proportions are otherwise
unchanged.

## Server

Migration: `20261227020000_verification_badges.sql`; test:
`supabase/tests/verification_badges.sql`.

- `profiles.is_verified_owner` remains the existing owner-only boolean
  (`20261226110000_verified_owner_badge.sql`) protected by trigger.
- `profiles.verification_badge` is `none` / `gray` / `blue` (default `none`),
  protected by `protect_verification_badge` so no client can write it.
- `verified_badges()` is the one authenticated badge map read
  (`user_id`, effective `badge`); the server resolves gold precedence and
  returns only ids and tiers.
- `admin_set_verification_badge(p_user, p_badge)` is app-admin-only
  (`forbidden` guard), accepts `none`/`gray`/`blue` (never `gold`), and appends
  `verification_badge_set` with before/after values to `app_admin_actions`.
- `admin_users_list` also returns `is_verified_owner` and raw
  `verification_badge` for the dashboard controls.
- The older `verified_owner()` read stays in place for older installed builds.

## Client

- `VerificationBadge` (`lib/ui/widgets/design/verification_badge.dart`) reads
  the shared server map (`verificationBadgesProvider`) and renders the exact
  SVG glyph for the member; it is fail-soft (no provider scope or failed read
  hides it). `VerificationBadgeGlyph` draws the visual mark alone.
- Tapping a badge opens a short bottom note naming the tier and explaining its
  meaning briefly.
- The mark sits beside the member's name in the profile header and Today top
  bar, member profiles, ranking podium/list/my-rank and tied-podium sheet,
  group roster/bidders/ranking/settings, Today pending list, app-admin
  users/groups and verification controls, reports/penalties and suggestion
  author rows.
- The app-admin dashboard «المستخدمون» expanded row has gray and blue toggle
  controls (assign selected, tap again to clear); the owner row shows the gold
  badge and is not manually toggleable. Saving updates the row in place and
  invalidates the shared badge map.
- Alignment is checked with long names, RTL, light/dark and large text scales.

The old `VerifiedOwnerBadge` / `SilverSeal` hand-drawn glyph is removed.
