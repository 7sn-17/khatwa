# Verified owner badge

The app owner's account (`hasantaha5689@gmail.com`) carries a standalone
bevelled silver check mark beside the display name everywhere a member name is
drawn. The mark is drawn directly (a metallic check on no circle, ribbon or
logo) and is slightly larger than the previous circular seal.

## Server

- `profiles.is_verified_owner` is a server-owned boolean, protected by a
  trigger like `is_app_admin`: no client role can set or clear it.
- `handle_new_user()` sets it for the owner's Google email, and the migration
  marks the existing owner profile.
- `verified_owner()` is the one authenticated read: it returns only the
  verified member's id, name and avatar URL so the client never hardcodes an
  id or email.
- Migration: `20261226110000_verified_owner_badge.sql`; test:
  `supabase/tests/verified_owner_badge.sql`.

## Client

- `VerifiedOwnerBadge` (`lib/ui/widgets/design/verified_owner_badge.dart`)
  watches `verifiedOwnerIdProvider` once and renders the silver `SilverSeal`
  only when its `userId` matches the server's owner id. It is fail-soft: no
  provider scope or a failed read simply hides the badge. `SilverSeal` is a
  custom-painted metallic check mark (`_SilverCheckPainter`), not an icon-font
  glyph, so no host font subset can drop it.
- Tapping the mark opens the bottom owner note (`showVerifiedOwnerNote`) with
  three distinct lines: title «المالك الموثّق», subtitle «صاحب تطبيق «خطوة»
  ومطوّره», and a short description that the silver mark distinguishes the
  official account from other accounts.
- The badge sits beside the owner's name in the profile header and Today top
  bar, member profiles, ranking podium/list/my-rank card, group roster,
  bidders and group ranking, the Today pending list, app-admin users/groups,
  group-settings member rows, reports/penalties, and the admin suggestion
  author row.
