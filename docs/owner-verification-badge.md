# Verification badges

The app draws three owner-approved verification marks beside member names,
using the SVG files under `assets/verification_badges/` through
`flutter_svg` (gray/blue verbatim; gold flattened to flat `#D9A514`). They are a separate system from achievement badges.

| Tier | Meaning | Source | SVG |
|---|---|---|---|
| Gold | App owner and developer | Server-owned `profiles.is_verified_owner` (email seed + protected trigger) | `Twitter_Verified_Badge_Gold.svg` |
| Gray | Admin team | Manually assigned/removed by an app admin | `Twitter_Verified_Badge_Gray.svg` |
| Blue | Verification tier | Manually assigned/removed by an app admin | `Twitter_Verified_Badge.svg` |

Gold takes precedence if a manual flag is also stored on the owner account.
The provided SVGs are kept as delivered except the gold file, which the owner
asked to flatten like the gray/blue marks: its shadow path and gradients are
removed and the outer check-cut-out silhouette is filled with one flat gold
colour (`#D9A514`). The check remains a transparent cut-out in light and dark;
gray and blue are unchanged.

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
  (`forbidden` guard), accepts `none`/`gray`/`blue` (never `gold`), appends
  `verification_badge_set` with before/after values to `app_admin_actions`,
  and enqueues a `verification_badge` notification (inbox + phone push) when a
  member's badge is granted, changed or removed.
- `admin_users_list` also returns `is_verified_owner` and raw
  `verification_badge` for the dashboard controls.
- The older `verified_owner()` read stays in place for older installed builds.

## Client

- `VerificationBadge` (`lib/ui/widgets/design/verification_badge.dart`) reads
  the shared server map (`verificationBadgesProvider`) and renders the exact
  SVG glyph for the member; it is fail-soft (no provider scope or failed read
  hides it). `VerificationBadgeGlyph` draws the visual mark alone.
- Tapping a badge opens a compact explanation bottom sheet with a close (X)
  icon in the top corner (no bottom close button), the badge artwork and a
  short Twitter-style meaning. Wording: gold «مالك التطبيق ومطوّره»; gray
  «فريق الإدارة»; blue «شارة توثيق». The copy never mentions automatic/manual
  assignment.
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


## 2026-12-27 round 3

- Gold SVG flattened to flat `#D9A514` like gray/blue; copy/meaning updated as
  above; close button replaced by top-corner X; verification changes now send a
  `verification_badge` notification to the member (migration
  `20261227030000_round3_dense_ranking_and_badge_notice.sql`, sender render
  case added).
- The verification-badge explanation opens as a bottom sheet rising from below
  (`showKhatwaSheet`), with the same content, close X, artwork and wording; only
  the surface changed (owner feedback on the 1.3.5 beta).
- **2026-12-28:** the sheet order is badge glyph first, title below it, then
  meaning. The top-corner close X has vertical padding and `Clip.none` on its
  stack so it is never clipped at the bottom.
