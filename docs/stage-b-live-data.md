# Stage B — the live-data pass (2026-12-11)

The design was already built natively; this pass replaced the last of the data
behind it. **Every screen now reads a real provider or RPC, and the demo layer is
deleted.** This note records what changed, the two security findings it turned up,
the cost of the new reads, and what is honestly still open.

## The demo layer is gone

`lib/ui/placeholder/placeholder_data.dart` and `lib/logic/demo/demo_state.dart`
are deleted, and nothing in `lib/` or `test/` references either path or any symbol
they defined. `placeholder_data.dart` had four importers when the pass began
(`app_router`, `statistics`, `mushaf`, and `khatwa_widgets` through its
`ui_models` re-export); each was rewired before the file went:

| Importer | Replaced by |
|---|---|
| `app_router` (the Today tab's red dot) | `groupsTodayProvider` — the `my_groups_today` call the Today card already makes |
| `statistics` (the whole screen) | `my_totals`, `my_freeze`, `my_stats`, the current group's day view |
| `mushaf` (bookmarks, last-read, «ورد اليوم») | a device-local `SharedPreferences` store + `currentGroupProvider`/`todayWirdProvider` |
| `khatwa_widgets` (`UiRankingEntry` via the re-export) | a direct `ui_models.dart` import |

AGENTS.md now states the rule instead of describing a migration: the demo layer is
gone and must not be reintroduced.

## What was wired

- **Today** — the designed bid surfaces are live (the gate and the
  `FeatureFlags.bidding` field are gone) and honour the shown group's real
  `bidding_on` switch; the tab's red dot reads `groupsTodayProvider`; the busted
  «مزايدو اليوم» / badge work stays on the Group screen, where the design puts it.
- **Group screen** — the header stats and the khatmah ring read the *watched*
  group row (not the snapshot passed in); `group_day_view` gained `finished_at`
  (the assignment's `completed_at` in the Damascus zone as `HH24:MI`), so
  «أنهى HH:MM» is a server fact; `UiMember.isAdmin` is mapped, so «مشرف» shows on
  any admin; the fake local «حظر» is gone (owner's decision — the design's mute
  has no backend, recorded under *Future ideas*).
- **Mushaf** — bookmarks and the last-read page are the device's own persisted
  state (a bookmark and a reading position are device convenience, not server
  data; the mushaf is fully local); a first-ever open shows page 1 rather than
  inventing a mid-Quran position; «ورد اليوم» opens today's assigned page.
- **Statistics** — real on every number: `my_totals` (pages, lifetime points,
  khatmah progress), `my_freeze`, the signed-in member's own `personalStreak`
  from the current group's day view, and one `my_stats(180)` read for the bars,
  the 28-day heatmap and consistency. It gained a real loading state, an honest
  all-zero state («لا توجد بيانات بعد») and one clean retry sentence. The
  `statistics` FeatureFlag field is deleted.
- **Profile** — sign-out and delete-account call the real controller methods with
  a dead row and a spinner until the server answers; the fake «التنبيهات» switch
  is removed (it returns in Stage C, wired to the real local-notification
  scheduling).
- **Create Group / Admin Settings** — `groups` gained `icon_name`, `cover` and
  `picture_url`, and `update_group` accepts all three (null = leave unchanged), so
  the chosen look survives a restart; the picker, the mapper and the admin screen
  share one cover palette; the picture upload is real; the success popup shows the
  server's invite code; delete-group, leave and transfer are real (the Supervision
  sheet hands off to the Members tab's single transfer path).
- **Ranking / encouragement** — the pushed Ranking screen passes the real roster
  (`uiRoster`), so a row's streak and bid badge are the server's facts, not a
  synthetic `0`; «شجّعه» reads the server's per-recipient daily count
  (`group_day_view.nudges_today`) and never offers encouragement to someone who
  finished.

## Two security findings, both closed

1. **The function surface leaked to `anon`.** PostgreSQL gives every new function
   EXECUTE to PUBLIC, and four batches had forgotten the `revoke`:
   `update_group`, `my_groups_today`, `my_week_summary` and the three `assert_*`
   trigger guards were callable by `anon`. Migration
   `*_stage_b1_function_grants.sql` closes them and makes the convention real —
   `alter default privileges in schema public revoke execute on functions from
   public, anon` — the way Phase 1.8 already does for tables. A migrated function
   now starts closed and must be granted to `authenticated` on purpose.
2. **`group_day_view` had to become a gate.** The encouragement state needs the
   *recipient's* nudge rows, which a member's RLS hides, so the function became
   `SECURITY DEFINER` — and took over the boundary RLS used to give it:
   `is_group_member(p_group)` in its `where` clause, `search_path` pinned to `''`,
   grants re-issued. A non-member (and a privileged caller with no JWT identity)
   sees zero rows.

`anon` can now execute nothing in `public`, and every app-admin RPC still starts
with the `forbidden` guard.

## What the new reads cost

| Call | When | Rows touched | Calls per action |
|---|---|---|---|
| `my_stats(180)` | the Statistics screen opens | ≤ 366 of the caller's own ledger/assignment rows | 1 |
| `group_day_view` (+`finished_at`, +`nudges_today`) | a group/Today open (already read) | one row per member + one indexed nudge count per row | 1 (unchanged) |
| `my_join_requests` | the Groups tab opens | the caller's own pending requests | 1 |

No polling, no global Realtime, no new scheduled job, and nothing added to the
Realtime publication. `group_day_view` costs the same call it did before; the two
new columns ride a row that was already travelling.

## Verification

Live, against the project, all green together (**366 checks, 0 failing**). The
repo holds 25 suites; the 23 below are the ones a plain `execute_sql` run covers
(the other two need a scratch/restore database of their own): `stage_b1_group_day_view` 11, `stage_b1_my_stats` 12,
`stage_b1_group_identity` 11, `stage_b2_bids` 19, `stage_b2_my_totals` 5,
`stage_b_group_streak` 10, `stage_b_public_groups` 15,
`stage_b_group_feature_switches` 8, `stage_b_group_log` 13,
`stage_d_admin_settings` 21, `stage_d_admin_lists_time` 8,
`stage_d_app_admin_security` 50, `stage_c_notifications` 16,
`phase_1_5_notifications` 36, `phase_1_8_trust_surface` 13,
`phase_4_points_bids_freeze` 20, `phase_5_public_groups_reports_bans` 24,
`phase_5b_join_approval` 17, `phase_5b_join_request_limits` 11,
`phase_6_khatmah` 10, `phase_6b_backlog` 10, `phase_1_7_robustness` 20,
`stage_b4_khatmah_heads_up` 6.

The database was left clean: 2 real accounts, 1 app admin, 0 groups, 0 test
accounts, 0 audit rows. Every suite deletes what it creates, and two suites
learned to: the append-only decision trail is written by both the security suite
and the admin-settings suite, so each now removes its own decisions, scoped by
its own group, and neither can touch a real one.

## Also in this pass

- **B.3 closed** — `my_join_requests` / `cancel_join_request` are wrapped and
  exposed through `myJoinRequestsProvider`; the Groups tab shows a
  «بانتظار الموافقة» pill from the server row and offers «إلغاء الطلب» from a
  small waiting sheet (dead button + spinner until the answer). No new screen was
  invented, because the design has none; `admin_ban_user` / `admin_ban_ip` stay
  deliberately unwrapped since the app-admin panel shows only member-limit
  requests, so a wrapper would be dead code.
- **B.4 backlog labels** — the Today card labels the range «متأخرات» /
  «وِرد اليوم» / «متقدّم» from the server's own `due_start_page` /
  `due_end_page` and the group's live page. No migration was needed:
  `my_today_assignment` is `setof daily_assignments`, so Phase 6b's two columns
  already travelled; only the app had to read them.

- **B.4 finished (2026-12-11)** — the khatmah archive list UI with the admin
  restart (the card read only when opened, so a group-screen open still costs
  nothing extra, and every number on it now describes the group rather than the
  signed-in member); the certificate (payload decoded, drawn natively, exported as
  a real PNG at a texture-safe ratio, shared and saved); the completion
  celebration (the design's confetti overlay, shown once per round from the
  server's own "round complete" state); and a live proof of the ten-pages-left
  heads-up (`stage_b4_khatmah_heads_up.sql`, 6 checks).

## Still open (honest)
- **A group picture cannot be cleared** — `update_group`'s null means "leave
  unchanged", so `picture_url` has no clear sentinel; the pickers are hidden while
  a picture is set rather than offering a button that does nothing.
- **Login's on-device check** — under 10 seconds and the three refusal sentences
  need a real device.
