# Verification badges

The app draws three owner-approved verification marks beside member names,
using the SVG files under `assets/verification_badges/` through
`flutter_svg` (gray/blue verbatim; gold flattened to flat `#D9A514`). They are a separate system from achievement badges.

| Tier | Meaning | Source | SVG |
|---|---|---|---|
| Gold | App owner and developer | Server-owned `profiles.is_verified_owner` (email seed + protected trigger) | `Twitter_Verified_Badge_Gold.svg` |
| Gray | Admin team | Manually assigned/removed by an app admin | `Twitter_Verified_Badge_Gray.svg` |
| Blue | Verification tier / all-time leader | Manually assigned/removed by an app admin, plus automatic `khatwa_leader` grant when enabled | `Twitter_Verified_Badge.svg` |

A member can carry more than one badge at once: the owner can show gold and
blue together, an admin can show gray and blue together, and a manual blue is
never duplicated with the automatic one. Gold still hides a manual flag on the
owner account, as before.
The provided SVGs are kept as delivered except the gold file, which the owner
asked to flatten like the gray/blue marks: its shadow path and gradients are
removed and the outer check-cut-out silhouette is filled with one flat gold
colour (`#D9A514`). The check remains a transparent cut-out in light and dark;
gray and blue are unchanged.

## Server

Migrations: `20261227020000_verification_badges.sql`,
`20261229130000_verification_badge_config_auto_blue.sql`; tests:
`supabase/tests/verification_badges.sql`,
`supabase/tests/verification_badge_config.sql`.

- `profiles.is_verified_owner` remains the existing owner-only boolean
  (`20261226110000_verified_owner_badge.sql`) protected by trigger.
- `profiles.verification_badge` is `none` / `gray` / `blue` (default `none`),
  and `profiles.verification_badge_auto` is the additive automatic blue flag.
  Both are protected by `protect_verification_badge` so no client can write
  them.
- `verified_badges()` is the one authenticated badge read (`user_id`,
  effective `badge`). It returns every effective mark per member: `gold` for
  the owner, the manual `gray`/`blue`, and `blue` for the automatic leader
  flag. Rows are ordered so older builds that keep one value per member still
  retain the owner/manual tier when automatic blue is also present.
- `verification_badge_config` is a single server-owned row with
  `auto_blue_enabled` (default `true`) and the editable `*_name` /
  `*_description` copy for gold, gray and blue. `get_verification_badge_config()`
  is the authenticated read.
- `admin_update_verification_badge_config(p_badge, p_name, p_description,
  p_auto_blue_enabled)` is app-admin-only (`forbidden` guard), validates each
  tier's copy (`title_required` / `title_too_long` / `body_required` /
  `body_too_long`, max 60 name / 240 description), audits
  `verification_badge_config_updated` with before/after values, and syncs the
  automatic leader blue.
- `sync_leader_verification_badge()` sets `verification_badge_auto` on exactly
  the members holding `khatwa_leader` when enabled, and clears every auto flag
  when disabled (manual flags are untouched). `evaluate_leader_badge()` and a
  statement trigger on `badge_leaders` keep it in sync on every leader change
  or tie.
- `admin_set_verification_badge(p_user, p_badge)` is unchanged: app-admin-only
  (`forbidden` guard), accepts `none`/`gray`/`blue` (never `gold`), appends
  `verification_badge_set` with before/after values to `app_admin_actions`,
  and enqueues a `verification_badge` notification (inbox + phone push) when a
  member's manual badge is granted, changed or removed.
- `admin_users_list` still returns `is_verified_owner` and raw
  `verification_badge` for the dashboard controls; the displayed marks use the
  shared live badge map.
- The older `verified_owner()` read stays in place for older installed builds.

## Client

- `VerificationBadge` (`lib/ui/widgets/design/verification_badge.dart`) reads
  the shared server map (`verificationBadgesProvider`) and renders every
  effective badge glyph for the member in tier order; it is fail-soft (no
  provider scope or failed read hides it). `VerificationBadgeGlyph` draws the
  visual mark alone.
- Tapping a badge opens a compact explanation bottom sheet with a close (X)
  icon in the top corner (no bottom close button), the badge artwork and a
  short Twitter-style meaning. The sheet reads the live
  `get_verification_badge_config()` copy when it opens and falls back to the
  localized copy if the read fails, so an app-admin name/description edit
  reaches every member everywhere without an app update. The copy never
  mentions automatic/manual assignment.
- The mark sits beside the member's name in the profile header and Today top
  bar, member profiles, ranking podium/list/my-rank and tied-podium sheet,
  group roster/bidders/ranking/settings, Today pending list, app-admin
  users/groups and verification controls, reports/penalties and suggestion
  author rows.
- The app-admin dashboard «المستخدمون» expanded row has gray and blue toggle
  controls (assign selected, tap again to clear); the owner row shows the gold
  badge and is not manually toggleable. Saving updates the row in place and
  invalidates the shared badge map. Admin list rows render every effective
  badge from the shared map.
- The app-admin dashboard has a «شارات التوثيق» section to edit each tier's
  name and description and to switch automatic leader blue on or off. Each edit
  opens a compact sheet that keeps the admin's text on refusal and shows a
  spinner in the save button while the server answers.
- Alignment is checked with long names, RTL, light/dark and large text scales;
  multi-badge rows and the live server copy are covered by
  `test/ui/verification_badge_test.dart` and
  `test/ui/admin_badges_section_test.dart`.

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
- **2026-12-29:** verification badges can stack on one member; blue is
  granted automatically to the all-time points leader (`khatwa_leader`) and
  moves on leader change, with an app-admin switch to disable the grant. The
  «شارات التوثيق» dashboard section edits all three tiers' name/description
  server-side; the badge sheet reads that live copy.

## 2026-12-30 — optional descriptions and sheet flicker

- Badge descriptions are optional: the edit sheet may save an empty
  description, `admin_update_verification_badge_config` stores an empty string
  (audited), and the admin card shows «لا يوجد وصف». `verificationBadgeDetail`
  falls back to the built-in localized copy only when there is no server config
  at all; an explicitly cleared description stays hidden.
- The badge explanation sheet never flashes the old/localized copy while the
  live server config is loading; it shows the badge glyph with a small spinner
  until the current provider value resolves, then renders the saved copy.
